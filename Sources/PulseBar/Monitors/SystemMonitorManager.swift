import AppKit
import Combine
import Foundation

@MainActor
final class SystemMonitorManager: ObservableObject {
    private(set) var snapshot = MetricsSnapshot()
    private(set) var history = MetricHistory()

    /// Direct lightweight callback for the menu bar view (avoids waking SwiftUI when popover is closed).
    var onStatusBarUpdate: ((MetricsSnapshot) -> Void)?

    private struct SamplingProfile: Sendable {
        var isPopoverOpen: Bool = false
        var activeTab: DashboardTab = .overview
        var showNetwork: Bool = true
        var showCPU: Bool = true
        var showTemperature: Bool = true
        var showMemory: Bool = true
        var showDisk: Bool = true

        var needsCPU: Bool { isPopoverOpen || showCPU }
        var needsTemperature: Bool { isPopoverOpen || showTemperature }
        var needsMemory: Bool { isPopoverOpen || showMemory }
        var needsDisk: Bool { isPopoverOpen || showDisk }
        var needsNetwork: Bool { isPopoverOpen || showNetwork }
        var tempMode: TemperatureMonitor.DetailMode {
            (isPopoverOpen && activeTab == .sensors) ? .allSensors : .cpuOnly
        }
    }

    private final class ProfileBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: SamplingProfile

        init(_ initial: SamplingProfile) {
            self.value = initial
        }

        func get() -> SamplingProfile {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func set(_ next: SamplingProfile) {
            lock.lock()
            value = next
            lock.unlock()
        }
    }

    private let settings: AppSettings
    private let sampleQueue = DispatchQueue(label: "com.pulsebar.monitor.queue", qos: .utility)

    private let cpuMonitor = CPUMonitor()
    private let memoryMonitor = MemoryMonitor()
    private let diskMonitor = DiskMonitor()
    private let networkMonitor = NetworkMonitor()
    private let temperatureMonitor = TemperatureMonitor()

    private let profileBox: ProfileBox
    private var isPopoverOpen = false
    private var activeTab: DashboardTab = .overview

    private var timer: DispatchSourceTimer?
    private var cancellables: Set<AnyCancellable> = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var isPausedForSleep = false

    init(settings: AppSettings) {
        self.settings = settings
        self.profileBox = ProfileBox(
            SamplingProfile(
                isPopoverOpen: false,
                activeTab: .overview,
                showNetwork: settings.showNetwork,
                showCPU: settings.showCPU,
                showTemperature: settings.showTemperature,
                showMemory: settings.showMemory,
                showDisk: settings.showDisk
            )
        )
        observeSettings()
        observeWorkspacePowerEvents()
    }

    deinit {
        timer?.cancel()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func start() {
        scheduleTimer(interval: settings.refreshInterval, isPopoverOpen: isPopoverOpen)
        triggerSampleNow(forceDiskCapacity: true, forceTemperature: true)
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func refreshDiskCapacityNow() {
        triggerSampleNow(forceDiskCapacity: true, forceTemperature: false)
    }

    func setPopoverVisibility(isOpen: Bool, tab: DashboardTab) {
        let wasOpen = isPopoverOpen
        let previousTab = activeTab
        isPopoverOpen = isOpen
        activeTab = tab
        syncSamplingProfile()

        if wasOpen != isOpen && !isPausedForSleep {
            scheduleTimer(interval: settings.refreshInterval, isPopoverOpen: isOpen)
        }

        if isOpen {
            // Immediately refresh detailed metrics when opening popover or switching to Sensors tab
            let enteringSensors = (tab == .sensors && previousTab != .sensors)
            if !wasOpen || enteringSensors {
                triggerSampleNow(forceDiskCapacity: !wasOpen, forceTemperature: enteringSensors || !wasOpen)
            }
        }
    }

    private func syncSamplingProfile() {
        profileBox.set(
            SamplingProfile(
                isPopoverOpen: isPopoverOpen,
                activeTab: activeTab,
                showNetwork: settings.showNetwork,
                showCPU: settings.showCPU,
                showTemperature: settings.showTemperature,
                showMemory: settings.showMemory,
                showDisk: settings.showDisk
            )
        )
    }

    private func observeSettings() {
        settings.$refreshInterval
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] newInterval in
                guard let self, !self.isPausedForSleep else { return }
                self.scheduleTimer(interval: newInterval, isPopoverOpen: self.isPopoverOpen)
            }
            .store(in: &cancellables)

        settings.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.syncSamplingProfile()
                }
            }
            .store(in: &cancellables)
    }

    private func observeWorkspacePowerEvents() {
        let nc = NSWorkspace.shared.notificationCenter

        let sleepHandler: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in
                self?.pauseForSleep()
            }
        }
        let wakeHandler: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in
                self?.resumeFromWake()
            }
        }

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: sleepHandler)
        )
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: sleepHandler)
        )
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: wakeHandler)
        )
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: wakeHandler)
        )
    }

    private func pauseForSleep() {
        isPausedForSleep = true
        timer?.cancel()
        timer = nil
    }

    private func resumeFromWake() {
        isPausedForSleep = false
        let cpu = cpuMonitor
        let disk = diskMonitor
        let net = networkMonitor
        sampleQueue.async {
            cpu.resetBaseline()
            disk.resetBaseline()
            net.resetBaseline()
        }
        scheduleTimer(interval: settings.refreshInterval, isPopoverOpen: isPopoverOpen)
        triggerSampleNow(forceDiskCapacity: true, forceTemperature: true)
    }

    private func scheduleTimer(interval: TimeInterval, isPopoverOpen: Bool) {
        timer?.cancel()

        let safeInterval = max(0.5, interval)
        // Larger leeway when popover is hidden enables macOS timer coalescing to save battery.
        let leeway: DispatchTimeInterval = isPopoverOpen ? .milliseconds(80) : .milliseconds(250)

        let newTimer = DispatchSource.makeTimerSource(queue: sampleQueue)
        newTimer.schedule(
            deadline: .now() + safeInterval,
            repeating: safeInterval,
            leeway: leeway
        )

        let cpu = cpuMonitor
        let memory = memoryMonitor
        let disk = diskMonitor
        let network = networkMonitor
        let temp = temperatureMonitor
        let box = profileBox

        newTimer.setEventHandler { [weak self] in
            let profile = box.get()
            let nextSnapshot = Self.collectSnapshot(
                cpu: cpu,
                memory: memory,
                disk: disk,
                network: network,
                temperature: temp,
                profile: profile,
                forceDiskCapacity: false,
                forceTemperature: false
            )
            Task { @MainActor [weak self] in
                self?.apply(nextSnapshot)
            }
        }

        timer = newTimer
        newTimer.resume()
    }

    private func triggerSampleNow(forceDiskCapacity: Bool, forceTemperature: Bool) {
        let cpu = cpuMonitor
        let memory = memoryMonitor
        let disk = diskMonitor
        let network = networkMonitor
        let temp = temperatureMonitor
        let box = profileBox

        sampleQueue.async { [weak self] in
            let profile = box.get()
            let nextSnapshot = Self.collectSnapshot(
                cpu: cpu,
                memory: memory,
                disk: disk,
                network: network,
                temperature: temp,
                profile: profile,
                forceDiskCapacity: forceDiskCapacity,
                forceTemperature: forceTemperature
            )
            Task { @MainActor [weak self] in
                self?.apply(nextSnapshot)
            }
        }
    }

    private func apply(_ next: MetricsSnapshot) {
        // Atomic single SwiftUI invalidation — and ONLY notify SwiftUI when popover is actually visible!
        if isPopoverOpen {
            objectWillChange.send()
        }
        snapshot = next
        history.append(next)
        onStatusBarUpdate?(next)
    }

    private nonisolated static func collectSnapshot(
        cpu: CPUMonitor,
        memory: MemoryMonitor,
        disk: DiskMonitor,
        network: NetworkMonitor,
        temperature: TemperatureMonitor,
        profile: SamplingProfile,
        forceDiskCapacity: Bool,
        forceTemperature: Bool
    ) -> MetricsSnapshot {
        let open = profile.isPopoverOpen

        let cpuSample = profile.needsCPU
            ? cpu.sample(includePerCore: open)
            : CPUMetrics()

        let tempSample = profile.needsTemperature
            ? temperature.sample(mode: profile.tempMode, force: forceTemperature)
            : TemperatureMetrics()

        let memSample = profile.needsMemory
            ? memory.sample(includeSwap: open)
            : MemoryMetrics()

        let diskSample = profile.needsDisk
            ? disk.sample(includeIO: open, forceCapacityRefresh: forceDiskCapacity)
            : DiskMetrics()

        let netSample = profile.needsNetwork
            ? network.sample(includeIPInfo: open)
            : NetworkMetrics()

        var loads = [Double](repeating: 0, count: 3)
        if open {
            _ = getloadavg(&loads, 3)
        }

        return MetricsSnapshot(
            timestamp: Date(),
            cpu: cpuSample,
            temperature: tempSample,
            memory: memSample,
            disk: diskSample,
            network: netSample,
            system: SystemInfoMetrics(
                uptime: open ? ProcessInfo.processInfo.systemUptime : 0,
                loadAverage1m: loads[0],
                loadAverage5m: loads[1],
                loadAverage15m: loads[2]
            )
        )
    }
}
