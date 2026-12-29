import AppKit
import Combine
import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case overview = "概览"
    case cleaner = "清理"
    case doctor = "网络诊断"
    case sensors = "传感器"
    case settings = "设置"

    var id: String { rawValue }

    func localized(_ lang: ResolvedLanguage) -> String {
        guard lang == .en else { return rawValue }
        switch self {
        case .overview: return "Overview"
        case .cleaner: return "Clean"
        case .doctor: return "Network"
        case .sensors: return "Sensors"
        case .settings: return "Settings"
        }
    }
}

@MainActor
final class PopoverNavigationState: ObservableObject {
    @Published var selectedTab: DashboardTab = .overview
}

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let monitor: SystemMonitorManager
    private let doctor: NetworkDoctorManager
    private let cleaner: JunkCleanerManager
    private let settings: AppSettings
    private let updateChecker: UpdateChecker
    private let navigation = PopoverNavigationState()

    private let statusItem: NSStatusItem
    private let contentView: StatusBarMetricsView
    private let popover: NSPopover
    private var globalClickMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    init(
        monitor: SystemMonitorManager,
        doctor: NetworkDoctorManager,
        cleaner: JunkCleanerManager,
        settings: AppSettings,
        updateChecker: UpdateChecker
    ) {
        self.monitor = monitor
        self.doctor = doctor
        self.cleaner = cleaner
        self.settings = settings
        self.updateChecker = updateChecker

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.contentView = StatusBarMetricsView(frame: NSRect(x: 0, y: 0, width: 196, height: 22))
        self.popover = NSPopover()

        super.init()

        setupStatusItem()
        setupPopover()
        bindUpdates()
        refreshStatusView()
    }

    deinit {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
        }
    }

    private func setupStatusItem() {
        guard let button = statusItem.button else { return }
        button.title = ""
        button.image = nil
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.addSubview(contentView)
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 444, height: 616)
        // Leave contentViewController nil while closed so SwiftUI / RenderBox
        // consumes 0% CPU and frees Metal IOSurface memory when hidden.
    }

    private func mountPopoverContentIfNeeded() {
        guard popover.contentViewController == nil else { return }
        let rootView = PopoverDashboardView(
            monitor: monitor,
            doctor: doctor,
            cleaner: cleaner,
            settings: settings,
            updateChecker: updateChecker,
            navigation: navigation,
            onQuit: { NSApp.terminate(nil) }
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        popover.contentViewController = hostingController
    }

    private func bindUpdates() {
        monitor.onStatusBarUpdate = { [weak self] _ in
            self?.refreshStatusView()
        }

        settings.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.refreshStatusView()
                }
            }
            .store(in: &cancellables)

        navigation.$selectedTab
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] tab in
                guard let self, self.popover.isShown else { return }
                self.monitor.setPopoverVisibility(isOpen: true, tab: tab)
            }
            .store(in: &cancellables)

        // Keep popover pinned while Network Doctor or Junk Cleaner is busy or showing a modal panel
        let doctorBusy = Publishers.CombineLatest(doctor.$isRunning, doctor.$isPresentingPanel)
            .map { running, panel -> Bool in running || panel }
        let cleanerCoreBusy = Publishers.CombineLatest(cleaner.$phase, cleaner.$busySingleItemPath)
            .map { phase, singlePath -> Bool in
                phase == .scanning || phase == .cleaning || singlePath != nil
            }
        let cleanerExtraBusy = Publishers.CombineLatest(cleaner.$isScanningDormant, cleaner.$isPresentingPanel)
            .map { scanning, panel -> Bool in scanning || panel }
        let cleanerBusy = Publishers.CombineLatest(cleanerCoreBusy, cleanerExtraBusy)
            .map { $0 || $1 }

        Publishers.CombineLatest(doctorBusy, cleanerBusy)
            .map { $0 || $1 }
            .removeDuplicates()
            .sink { [weak self] shouldPin in
                guard let self else { return }
                self.popover.behavior = shouldPin ? .applicationDefined : .transient
                if shouldPin {
                    self.stopGlobalClickMonitor()
                } else if self.popover.isShown {
                    self.startGlobalClickMonitor()
                }
            }
            .store(in: &cancellables)
    }

    private var shouldPinPopoverNow: Bool {
        doctor.shouldPinPopover || cleaner.shouldPinPopover
    }

    private func refreshStatusView() {
        let result = contentView.update(
            snapshot: monitor.snapshot,
            settings: settings,
            isPopoverActive: popover.isShown
        )
        let height = statusItem.button?.bounds.height ?? 22
        let clampedHeight = height > 0 ? height : 22

        let widthChanged = abs(statusItem.length - result.width) > 0.5
        if widthChanged {
            statusItem.length = result.width
            contentView.frame = NSRect(x: 0, y: 0, width: result.width, height: clampedHeight)
        } else if abs(contentView.frame.height - clampedHeight) > 0.5 {
            contentView.frame = NSRect(x: 0, y: 0, width: result.width, height: clampedHeight)
        }

        if result.needsRedraw || widthChanged {
            contentView.needsDisplay = true
        }
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(anchor: sender)
            return
        }

        if event.type == .rightMouseUp {
            closePopover()
            showContextMenu(from: sender)
        } else {
            togglePopover(anchor: sender)
        }
    }

    private func togglePopover(anchor: NSView) {
        if popover.isShown {
            closePopover()
        } else {
            mountPopoverContentIfNeeded()
            monitor.setPopoverVisibility(isOpen: true, tab: navigation.selectedTab)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            contentView.setPopoverActive(true)
            if !shouldPinPopoverNow {
                startGlobalClickMonitor()
            }
        }
    }

    private func closePopover() {
        if NSColorPanel.shared.isVisible {
            NSColorPanel.shared.orderOut(nil)
        }
        popover.performClose(nil)
        contentView.setPopoverActive(false)
        stopGlobalClickMonitor()
    }

    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        // Keep popover open while the user is interacting with the native macOS Color Panel
        if NSColorPanel.shared.isVisible {
            return false
        }
        return true
    }

    func popoverDidClose(_ notification: Notification) {
        contentView.setPopoverActive(false)
        stopGlobalClickMonitor()
        monitor.setPopoverVisibility(isOpen: false, tab: navigation.selectedTab)
        // Release SwiftUI hosting tree & Metal surfaces while popover is closed
        if !shouldPinPopoverNow {
            popover.contentViewController = nil
        }
    }

    private func startGlobalClickMonitor() {
        stopGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.closePopover()
            }
        }
    }

    private func stopGlobalClickMonitor() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private func showContextMenu(from anchor: NSView) {
        let lang = settings.resolvedLanguage
        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: L10n.t("打开 PulseBar 仪表盘", "Open PulseBar Dashboard", lang: lang),
            action: #selector(menuOpenPopover),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let cleanerItem = NSMenuItem(
            title: L10n.t("垃圾清理 · 一键扫描", "Junk Cleaner · Quick Scan", lang: lang),
            action: #selector(menuOpenJunkCleaner),
            keyEquivalent: ""
        )
        cleanerItem.target = self
        menu.addItem(cleanerItem)

        let doctorItem = NSMenuItem(
            title: L10n.t("网络诊断 · 一键体检", "Network Doctor · Diagnose", lang: lang),
            action: #selector(menuOpenNetworkDoctor),
            keyEquivalent: ""
        )
        doctorItem.target = self
        menu.addItem(doctorItem)

        let actItem = NSMenuItem(
            title: L10n.t("打开活动监视器", "Open Activity Monitor", lang: lang),
            action: #selector(menuOpenActivityMonitor),
            keyEquivalent: ""
        )
        actItem.target = self
        menu.addItem(actItem)

        menu.addItem(.separator())

        let styleMenu = NSMenu()
        for style in StatusBarStyle.allCases {
            let item = NSMenuItem(title: style.localized(lang), action: #selector(menuSelectStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = settings.statusBarStyle == style ? .on : .off
            styleMenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: L10n.t("顶部栏风格", "Menu Bar Style", lang: lang), action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let intervalMenu = NSMenu()
        for sec in AppSettings.availableIntervals {
            let title = lang == .en ? "Every \(Int(sec))s" : "每 \(Int(sec)) 秒刷新"
            let item = NSMenuItem(title: title, action: #selector(menuSelectInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sec
            item.state = abs(settings.refreshInterval - sec) < 0.01 ? .on : .off
            intervalMenu.addItem(item)
        }
        let intervalRoot = NSMenuItem(title: L10n.t("刷新频率", "Refresh Interval", lang: lang), action: nil, keyEquivalent: "")
        intervalRoot.submenu = intervalMenu
        menu.addItem(intervalRoot)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.t("退出 PulseBar", "Quit PulseBar", lang: lang),
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenPopover() {
        if let button = statusItem.button {
            togglePopover(anchor: button)
        }
    }

    @objc private func menuOpenJunkCleaner() {
        navigation.selectedTab = .cleaner
        if let button = statusItem.button, !popover.isShown {
            togglePopover(anchor: button)
        }
        if !cleaner.isBusy && cleaner.phase == .idle {
            cleaner.startScan()
        }
    }

    @objc private func menuOpenNetworkDoctor() {
        navigation.selectedTab = .doctor
        if let button = statusItem.button, !popover.isShown {
            togglePopover(anchor: button)
        }
        if !doctor.isRunning && doctor.overallState == .idle {
            doctor.startDiagnose()
        }
    }

    @objc private func menuOpenActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func menuSelectStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let style = StatusBarStyle(rawValue: raw) {
            settings.statusBarStyle = style
        }
    }

    @objc private func menuSelectInterval(_ sender: NSMenuItem) {
        if let sec = sender.representedObject as? TimeInterval {
            settings.refreshInterval = sec
        }
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
