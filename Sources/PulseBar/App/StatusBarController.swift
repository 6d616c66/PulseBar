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
        settings: AppSettings
    ) {
        self.monitor = monitor
        self.doctor = doctor
        self.cleaner = cleaner
        self.settings = settings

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
        // Intentionally leave contentViewController nil while closed so SwiftUI / RenderBox
        // consumes 0% CPU and frees Metal IOSurface memory when the popover is hidden.
    }

    private func mountPopoverContentIfNeeded() {
        guard popover.contentViewController == nil else { return }
        let rootView = PopoverDashboardView(
            monitor: monitor,
            doctor: doctor,
            cleaner: cleaner,
            settings: settings,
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
        let cleanerBusy = Publishers.CombineLatest(cleaner.$phase, cleaner.$busySingleItemPath)
            .map { phase, singlePath -> Bool in
                phase == .scanning || phase == .cleaning || singlePath != nil
            }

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
        doctor.shouldPinPopover || cleaner.isBusy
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
        popover.performClose(nil)
        contentView.setPopoverActive(false)
        stopGlobalClickMonitor()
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
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "打开 PulseBar 仪表盘", action: #selector(menuOpenPopover), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let cleanerItem = NSMenuItem(title: "垃圾清理 · 一键扫描", action: #selector(menuOpenJunkCleaner), keyEquivalent: "")
        cleanerItem.target = self
        menu.addItem(cleanerItem)

        let doctorItem = NSMenuItem(title: "网络医生 · 一键体检", action: #selector(menuOpenNetworkDoctor), keyEquivalent: "")
        doctorItem.target = self
        menu.addItem(doctorItem)

        let actItem = NSMenuItem(title: "打开活动监视器", action: #selector(menuOpenActivityMonitor), keyEquivalent: "")
        actItem.target = self
        menu.addItem(actItem)

        menu.addItem(.separator())

        let styleMenu = NSMenu()
        for style in StatusBarStyle.allCases {
            let item = NSMenuItem(title: style.rawValue, action: #selector(menuSelectStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = settings.statusBarStyle == style ? .on : .off
            styleMenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: "顶部栏风格", action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let intervalMenu = NSMenu()
        for sec in AppSettings.availableIntervals {
            let item = NSMenuItem(title: "每 \(Int(sec)) 秒刷新", action: #selector(menuSelectInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sec
            item.state = abs(settings.refreshInterval - sec) < 0.01 ? .on : .off
            intervalMenu.addItem(item)
        }
        let intervalRoot = NSMenuItem(title: "刷新频率", action: nil, keyEquivalent: "")
        intervalRoot.submenu = intervalMenu
        menu.addItem(intervalRoot)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 PulseBar", action: #selector(menuQuit), keyEquivalent: "q")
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

// MARK: - Precision Anti-Jitter Two-Line Menu Bar View

private final class StatusBarMetricsView: NSView {
    private enum RowLead: Equatable {
        case text(String)
        case uploadArrow(active: Bool, tinted: Bool)
        case downloadArrow(active: Bool, tinted: Bool)
    }

    private struct RowItem: Equatable {
        let lead: RowLead
        let number: String
        let unit: String
        let valueColor: NSColor?
    }

    private struct MiniBarSpec: Equatable {
        let quantizedLevel: Int // 0...24 to skip imperceptible sub-pixel redraws
        let fraction: Double
        let topColor: NSColor
        let bottomColor: NSColor

        static func == (lhs: MiniBarSpec, rhs: MiniBarSpec) -> Bool {
            lhs.quantizedLevel == rhs.quantizedLevel
                && lhs.topColor == rhs.topColor
                && lhs.bottomColor == rhs.bottomColor
        }
    }

    private struct Column: Equatable {
        let width: CGFloat
        let miniBar: MiniBarSpec?
        let top: RowItem
        let bottom: RowItem
    }

    private var columns: [Column] = []
    private var isPopoverActive = false

    private let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 9.2, weight: .semibold)
    private let unitFont = NSFont.systemFont(ofSize: 7.4, weight: .medium)
    private let labelFont = NSFont.systemFont(ofSize: 7.2, weight: .bold)
    private let rightAlignStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        return style
    }()

    private let sidePadding: CGFloat = 7
    private let columnGap: CGFloat = 9
    private let barWidth: CGFloat = 2.6
    private let barSpacing: CGFloat = 3.6

    override var isFlipped: Bool { true }

    /// Pass mouse events directly through to NSStatusBarButton.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setPopoverActive(_ active: Bool) {
        guard isPopoverActive != active else { return }
        isPopoverActive = active
        needsDisplay = true
    }

    @discardableResult
    func update(snapshot: MetricsSnapshot, settings: AppSettings, isPopoverActive: Bool) -> (width: CGFloat, needsRedraw: Bool) {
        let activeChanged = (self.isPopoverActive != isPopoverActive)
        self.isPopoverActive = isPopoverActive
        let enhanced = settings.statusBarStyle == .enhanced
        let alerts = settings.useColorAlerts
        var nextColumns: [Column] = []

        // 1. Network Column (↑ / ↓)
        if settings.showNetwork {
            let upParts = MetricFormatter.compactSpeedParts(snapshot.network.uploadBytesPerSec)
            let downParts = MetricFormatter.compactSpeedParts(snapshot.network.downloadBytesPerSec)
            let upActive = snapshot.network.uploadBytesPerSec >= 1_024
            let downActive = snapshot.network.downloadBytesPerSec >= 1_024

            nextColumns.append(
                Column(
                    width: 47,
                    miniBar: nil,
                    top: RowItem(
                        lead: .uploadArrow(active: upActive, tinted: alerts),
                        number: upParts.number,
                        unit: upParts.unit,
                        valueColor: nil
                    ),
                    bottom: RowItem(
                        lead: .downloadArrow(active: downActive, tinted: alerts),
                        number: downParts.number,
                        unit: downParts.unit,
                        valueColor: nil
                    )
                )
            )
        }

        // 2. Scalar Metrics (paired two-line columns with optional dual-tone vertical load bar)
        struct ScalarEntry {
            let primary: RowItem
            let standaloneSecondary: RowItem
            let gaugeFraction: Double
            let gaugeColor: NSColor
            let pairBottomColor: NSColor
        }

        var entries: [ScalarEntry] = []

        if settings.showCPU {
            let cpuPct = snapshot.cpu.totalUsage
            let cpuColor = Self.cpuNSColor(usage: cpuPct, alerts: alerts)
            entries.append(
                ScalarEntry(
                    primary: RowItem(
                        lead: .text("CPU"),
                        number: Self.formattedIntPercent(cpuPct),
                        unit: "%",
                        valueColor: alerts && cpuPct >= 65 ? cpuColor : nil
                    ),
                    standaloneSecondary: RowItem(
                        lead: .text("SYS"),
                        number: Self.formattedIntPercent(snapshot.cpu.systemUsage),
                        unit: "%",
                        valueColor: nil
                    ),
                    gaugeFraction: min(max(cpuPct / 100.0, 0), 1),
                    gaugeColor: cpuColor,
                    pairBottomColor: alerts ? NSColor.systemGreen : NSColor.labelColor.withAlphaComponent(0.55)
                )
            )
        }

        if settings.showTemperature {
            let tempC = snapshot.temperature.cpuCelsius
            let (tempNum, tempUnit) = Self.temperatureParts(tempC, unit: settings.temperatureUnit)
            let (peakNum, peakUnit) = Self.temperatureParts(snapshot.temperature.cpuMaxCelsius, unit: settings.temperatureUnit)
            let tempColor = Self.tempNSColor(celsius: tempC, alerts: alerts)
            let tempFrac = min(max(((tempC ?? 30) - 25.0) / 75.0, 0), 1)
            entries.append(
                ScalarEntry(
                    primary: RowItem(
                        lead: .text("TMP"),
                        number: tempNum,
                        unit: tempUnit,
                        valueColor: alerts && (tempC ?? 0) >= 72 ? tempColor : nil
                    ),
                    standaloneSecondary: RowItem(
                        lead: .text("MAX"),
                        number: peakNum,
                        unit: peakUnit,
                        valueColor: alerts && (snapshot.temperature.cpuMaxCelsius ?? 0) >= 75 ? tempColor : nil
                    ),
                    gaugeFraction: tempFrac,
                    gaugeColor: tempColor,
                    pairBottomColor: tempColor
                )
            )
        }

        if settings.showMemory {
            let memPct = snapshot.memory.usagePercent
            let memColor = Self.memoryNSColor(level: snapshot.memory.pressureLevel, percent: memPct, alerts: alerts)
            let usedGB = Double(snapshot.memory.usedBytes) / 1_073_741_824.0
            entries.append(
                ScalarEntry(
                    primary: RowItem(
                        lead: .text("MEM"),
                        number: Self.formattedIntPercent(memPct),
                        unit: "%",
                        valueColor: alerts && (snapshot.memory.pressureLevel != .normal || memPct >= 88) ? memColor : nil
                    ),
                    standaloneSecondary: RowItem(
                        lead: .text("USE"),
                        number: String(format: "%.1f", usedGB),
                        unit: "G",
                        valueColor: nil
                    ),
                    gaugeFraction: min(max(memPct / 100.0, 0), 1),
                    gaugeColor: memColor,
                    pairBottomColor: alerts ? NSColor.systemPurple : NSColor.labelColor.withAlphaComponent(0.55)
                )
            )
        }

        if settings.showDisk {
            let diskPct = snapshot.disk.usagePercent
            let diskColor = Self.diskNSColor(percent: diskPct, alerts: alerts)
            let availGB = Double(snapshot.disk.availableBytes) / 1_000_000_000.0
            entries.append(
                ScalarEntry(
                    primary: RowItem(
                        lead: .text("SSD"),
                        number: Self.formattedIntPercent(diskPct),
                        unit: "%",
                        valueColor: alerts && diskPct >= 85 ? diskColor : nil
                    ),
                    standaloneSecondary: RowItem(
                        lead: .text("AVL"),
                        number: String(format: "%.0f", availGB),
                        unit: "G",
                        valueColor: nil
                    ),
                    gaugeFraction: min(max(diskPct / 100.0, 0), 1),
                    gaugeColor: diskColor,
                    pairBottomColor: diskColor
                )
            )
        }

        let baseScalarWidth: CGFloat = settings.temperatureUnit == .fahrenheit ? 54 : 50
        let barExtraWidth: CGFloat = enhanced ? (barWidth + barSpacing) : 0

        var idx = 0
        while idx < entries.count {
            let first = entries[idx]
            let qLevel = Int((first.gaugeFraction * 24.0).rounded())
            if idx + 1 < entries.count {
                let second = entries[idx + 1]
                let bar: MiniBarSpec? = enhanced
                    ? MiniBarSpec(
                        quantizedLevel: qLevel,
                        fraction: first.gaugeFraction,
                        topColor: first.gaugeColor,
                        bottomColor: second.gaugeColor
                    )
                    : nil
                nextColumns.append(
                    Column(
                        width: baseScalarWidth + barExtraWidth,
                        miniBar: bar,
                        top: first.primary,
                        bottom: second.primary
                    )
                )
                idx += 2
            } else {
                let bar: MiniBarSpec? = enhanced
                    ? MiniBarSpec(
                        quantizedLevel: qLevel,
                        fraction: first.gaugeFraction,
                        topColor: first.gaugeColor,
                        bottomColor: first.pairBottomColor
                    )
                    : nil
                nextColumns.append(
                    Column(
                        width: baseScalarWidth + barExtraWidth,
                        miniBar: bar,
                        top: first.primary,
                        bottom: first.standaloneSecondary
                    )
                )
                idx += 1
            }
        }

        let contentChanged = activeChanged || (self.columns != nextColumns)
        if contentChanged {
            self.columns = nextColumns
        }

        if nextColumns.isEmpty {
            return (28, contentChanged)
        }

        let totalCols = nextColumns.reduce(CGFloat(0)) { $0 + $1.width }
        let totalGaps = CGFloat(max(0, nextColumns.count - 1)) * columnGap
        return (ceil(sidePadding * 2 + totalCols + totalGaps), contentChanged)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Subtle glass capsule highlight while popover is open
        if isPopoverActive {
            let pillRect = bounds.insetBy(dx: 1.5, dy: 1.5)
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 5.5, yRadius: 5.5)
            NSColor.labelColor.withAlphaComponent(0.11).setFill()
            pillPath.fill()
            NSColor.labelColor.withAlphaComponent(0.16).setStroke()
            pillPath.lineWidth = 0.65
            pillPath.stroke()
        }

        if columns.isEmpty {
            drawFallbackSymbol()
            return
        }

        let totalHeight = bounds.height
        let topY = floor((totalHeight - 20) / 2)
        let bottomY = topY + 10

        var cursorX = sidePadding
        let dividerColor = NSColor.labelColor.withAlphaComponent(0.14)

        for (index, column) in columns.enumerated() {
            if index > 0 {
                let dividerX = cursorX - columnGap / 2
                dividerColor.setFill()
                NSRect(x: dividerX, y: topY + 3.5, width: 0.75, height: 13).fill()
            }

            var contentX = cursorX
            var contentWidth = column.width

            if let bar = column.miniBar {
                drawMiniBar(bar, x: cursorX, y: topY + 2, height: 16)
                let shift = barWidth + barSpacing
                contentX += shift
                contentWidth -= shift
            }

            drawRow(column.top, x: contentX, y: topY, width: contentWidth)
            drawRow(column.bottom, x: contentX, y: bottomY, width: contentWidth)

            cursorX += column.width + columnGap
        }
    }

    private func drawMiniBar(_ spec: MiniBarSpec, x: CGFloat, y: CGFloat, height: CGFloat) {
        let trackRect = NSRect(x: x, y: y, width: barWidth, height: height)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barWidth / 2, yRadius: barWidth / 2)
        NSColor.labelColor.withAlphaComponent(0.16).setFill()
        trackPath.fill()

        let fillHeight = max(barWidth + 0.8, height * CGFloat(min(max(spec.fraction, 0), 1)))
        let fillRect = NSRect(x: x, y: y + (height - fillHeight), width: barWidth, height: fillHeight)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barWidth / 2, yRadius: barWidth / 2)

        if let gradient = NSGradient(
            starting: spec.topColor.withAlphaComponent(0.95),
            ending: spec.bottomColor.withAlphaComponent(0.95)
        ) {
            NSGraphicsContext.saveGraphicsState()
            fillPath.addClip()
            gradient.draw(in: fillRect, angle: 90)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            spec.topColor.withAlphaComponent(0.92).setFill()
            fillPath.fill()
        }
    }

    private func drawRow(_ row: RowItem, x: CGFloat, y: CGFloat, width: CGFloat) {
        let primaryColor = row.valueColor ?? NSColor.labelColor
        let unitColor = row.valueColor?.withAlphaComponent(0.82) ?? NSColor.labelColor.withAlphaComponent(0.62)

        // Draw leading indicator (vector micro-triangle or uppercase tag)
        switch row.lead {
        case .uploadArrow(let active, let tinted):
            let color: NSColor
            if tinted {
                color = active ? NSColor.systemCyan : NSColor.systemCyan.withAlphaComponent(0.42)
            } else {
                color = NSColor.labelColor.withAlphaComponent(active ? 0.85 : 0.38)
            }
            drawMicroTriangle(up: true, x: x + 0.5, y: y + 2.4, color: color)

        case .downloadArrow(let active, let tinted):
            let color: NSColor
            if tinted {
                color = active ? NSColor.systemGreen : NSColor.systemGreen.withAlphaComponent(0.42)
            } else {
                color = NSColor.labelColor.withAlphaComponent(active ? 0.85 : 0.38)
            }
            drawMicroTriangle(up: false, x: x + 0.5, y: y + 2.4, color: color)

        case .text(let tag):
            let tagAttr: [NSAttributedString.Key: Any] = [
                .font: labelFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.54),
                .kern: 0.25
            ]
            (tag as NSString).draw(in: NSRect(x: x, y: y + 1.0, width: 22, height: 10), withAttributes: tagAttr)
        }

        // Right-aligned attributed value (bold number + subtly smaller muted unit)
        let combined = NSMutableAttributedString()
        combined.append(
            NSAttributedString(
                string: row.number,
                attributes: [
                    .font: numberFont,
                    .foregroundColor: primaryColor
                ]
            )
        )
        if !row.unit.isEmpty {
            combined.append(
                NSAttributedString(
                    string: row.unit,
                    attributes: [
                        .font: unitFont,
                        .foregroundColor: unitColor,
                        .baselineOffset: 0.4
                    ]
                )
            )
        }

        combined.addAttribute(.paragraphStyle, value: rightAlignStyle, range: NSRange(location: 0, length: combined.length))

        combined.draw(in: NSRect(x: x, y: y - 0.6, width: width, height: 11.5))
    }

    private func drawMicroTriangle(up: Bool, x: CGFloat, y: CGFloat, color: NSColor) {
        let w: CGFloat = 5.4
        let h: CGFloat = 4.6
        let path = NSBezierPath()
        if up {
            path.move(to: NSPoint(x: x + w / 2, y: y))
            path.line(to: NSPoint(x: x + w, y: y + h))
            path.line(to: NSPoint(x: x, y: y + h))
        } else {
            path.move(to: NSPoint(x: x, y: y))
            path.line(to: NSPoint(x: x + w, y: y))
            path.line(to: NSPoint(x: x + w / 2, y: y + h))
        }
        path.close()
        color.setFill()
        path.fill()
    }

    private func drawFallbackSymbol() {
        guard let image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "PulseBar") else {
            return
        }
        image.isTemplate = true
        let iconSize: CGFloat = 15
        let rect = NSRect(
            x: (bounds.width - iconSize) / 2,
            y: (bounds.height - iconSize) / 2,
            width: iconSize,
            height: iconSize
        )
        image.draw(in: rect)
    }

    private static func formattedIntPercent(_ value: Double) -> String {
        let clamped = min(max(Int(value.rounded()), 0), 100)
        return "\(clamped)"
    }

    private static func temperatureParts(_ celsius: Double?, unit: TemperatureUnit) -> (String, String) {
        guard let celsius else { return ("--", unit.rawValue) }
        switch unit {
        case .celsius:
            return ("\(Int(celsius.rounded()))", "°")
        case .fahrenheit:
            let f = celsius * 9.0 / 5.0 + 32.0
            return ("\(Int(f.rounded()))", "°F")
        }
    }

    private static func cpuNSColor(usage: Double, alerts: Bool) -> NSColor {
        guard alerts else { return NSColor.labelColor.withAlphaComponent(0.75) }
        if usage >= 85 { return .systemRed }
        if usage >= 65 { return .systemOrange }
        return .systemCyan
    }

    private static func tempNSColor(celsius: Double?, alerts: Bool) -> NSColor {
        guard alerts, let c = celsius else { return NSColor.labelColor.withAlphaComponent(0.75) }
        if c >= 85 { return .systemRed }
        if c >= 72 { return .systemOrange }
        if c >= 58 { return .systemYellow }
        return .systemGreen
    }

    private static func memoryNSColor(level: MemoryPressureLevel, percent: Double, alerts: Bool) -> NSColor {
        guard alerts else { return NSColor.labelColor.withAlphaComponent(0.75) }
        switch level {
        case .critical: return .systemRed
        case .warning: return .systemOrange
        case .normal: return percent >= 88 ? .systemOrange : .systemIndigo
        }
    }

    private static func diskNSColor(percent: Double, alerts: Bool) -> NSColor {
        guard alerts else { return NSColor.labelColor.withAlphaComponent(0.75) }
        if percent >= 92 { return .systemRed }
        if percent >= 85 { return .systemOrange }
        return .systemPurple
    }
}
