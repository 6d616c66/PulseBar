import AppKit
import Foundation

public enum PulseBarEntry {
    public static func run() {
        if CommandLine.arguments.contains("--probe-junk") {
            print(JunkCleanerManager.runReadOnlyProbe())
            exit(0)
        }

        // CLI diagnostic mode: `PulseBar --probe` prints one live delta sample of all 5 monitors and exits.
        if CommandLine.arguments.contains("--probe") {
            let cpu = CPUMonitor()
            let memory = MemoryMonitor()
            let disk = DiskMonitor()
            let network = NetworkMonitor()
            let temperature = TemperatureMonitor()

            // Wait 1 second so delta-based monitors (CPU, Network, Disk I/O) produce real rates
            Thread.sleep(forTimeInterval: 1.0)

            let cpuSample = cpu.sample()
            let memSample = memory.sample()
            let diskSample = disk.sample(forceCapacityRefresh: true)
            let netSample = network.sample()
            let tempSample = temperature.sample()

            print("=== PulseBar Live Sensor Probe ===")
            print(String(format: "CPU:         %.1f%% (User %.1f%%, System %.1f%%, %d cores)",
                         cpuSample.totalUsage, cpuSample.userUsage, cpuSample.systemUsage, cpuSample.coreCount))
            print(String(format: "Temperature: %@ (Peak: %@, Source: %@, Sensors: %d)",
                         MetricFormatter.temperature(tempSample.cpuCelsius, unit: .celsius),
                         MetricFormatter.temperature(tempSample.cpuMaxCelsius, unit: .celsius),
                         tempSample.source,
                         tempSample.sensors.count))
            for group in tempSample.groups {
                print(
                    "  - \(group.category.rawValue): avg \(String(format: "%.1f", group.averageCelsius))°C "
                    + "(max \(String(format: "%.1f", group.maxCelsius))°C, n=\(group.sensorCount))"
                )
            }
            print(String(format: "Memory:      %.1f%% (%@ / %@, App %@, Wired %@, Comp %@, Swap %@, Pressure: %@)",
                         memSample.usagePercent,
                         MetricFormatter.binaryBytes(memSample.usedBytes),
                         MetricFormatter.binaryBytes(memSample.totalBytes),
                         MetricFormatter.binaryBytes(memSample.appBytes),
                         MetricFormatter.binaryBytes(memSample.wiredBytes),
                         MetricFormatter.binaryBytes(memSample.compressedBytes),
                         MetricFormatter.binaryBytes(memSample.swapUsedBytes),
                         memSample.pressureLevel.rawValue))
            print(String(format: "Disk:        %.1f%% (%@ / %@, Avail %@, Read %@, Write %@)",
                         diskSample.usagePercent,
                         MetricFormatter.decimalBytes(diskSample.usedBytes),
                         MetricFormatter.decimalBytes(diskSample.totalBytes),
                         MetricFormatter.decimalBytes(diskSample.availableBytes),
                         MetricFormatter.detailedSpeed(diskSample.readBytesPerSec),
                         MetricFormatter.detailedSpeed(diskSample.writeBytesPerSec)))
            print(String(format: "Network:     ↑ %@  ↓ %@  (Primary: %@ %@, Active: %@)",
                         MetricFormatter.detailedSpeed(netSample.uploadBytesPerSec),
                         MetricFormatter.detailedSpeed(netSample.downloadBytesPerSec),
                         netSample.primaryInterface,
                         netSample.localIPAddress ?? "no-ip",
                         netSample.activeInterfaces.joined(separator: ", ")))
            exit(0)
        }

        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private lazy var monitorManager = SystemMonitorManager(settings: settings)
    private lazy var doctorManager = NetworkDoctorManager()
    private lazy var cleanerManager = JunkCleanerManager()
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent duplicate instances
        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if running.count > 1 {
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        cleanerManager.onCleanupCompleted = { [weak self] in
            self?.monitorManager.refreshDiskCapacityNow()
        }
        statusBarController = StatusBarController(
            monitor: monitorManager,
            doctor: doctorManager,
            cleaner: cleanerManager,
            settings: settings
        )
        monitorManager.start()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if doctorManager.isRunning {
            let alert = NSAlert()
            alert.messageText = doctorManager.isPrivilegedTask ? "网络修复 / 还原正在进行中" : "网络检测正在进行中"
            alert.informativeText = doctorManager.isPrivilegedTask
                ? "现在退出可能使系统网络配置停在中间状态，建议等待几秒完成后再退出。确定仍要退出吗？"
                : "退出将中止当前网络检测并清理子进程，确定要退出吗？"
            alert.addButton(withTitle: "继续等待")
            alert.addButton(withTitle: "仍然退出")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertSecondButtonReturn {
                doctorManager.abortActiveTask()
                return .terminateNow
            }
            return .terminateCancel
        }

        if cleanerManager.phase == .cleaning {
            let alert = NSAlert()
            alert.messageText = "垃圾清理正在进行中"
            alert.informativeText = "现在退出会中断剩余缓存清理，建议等待几秒完成后再退出。确定仍要退出吗？"
            alert.addButton(withTitle: "继续等待")
            alert.addButton(withTitle: "仍然退出")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertSecondButtonReturn {
                cleanerManager.cancelActiveTask()
                return .terminateNow
            }
            return .terminateCancel
        }

        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        doctorManager.abortActiveTask()
        cleanerManager.cancelActiveTask()
        monitorManager.stop()
    }
}
