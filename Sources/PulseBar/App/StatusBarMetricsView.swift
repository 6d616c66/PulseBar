import AppKit

// MARK: - Precision Anti-Jitter Two-Line Menu Bar View

final class StatusBarMetricsView: NSView {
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

    private struct RenderStyle: Equatable {
        let isDark: Bool
        let fontDesign: MenuBarFontDesign
        let numberSize: Double
        let numberWeight: MenuBarFontWeight
        let labelSize: Double
        let labelWeight: MenuBarFontWeight
        let labelOpacity: Double
        let unitSize: Double
        let unitWeight: MenuBarFontWeight
        let columnGap: Double
        let customNumberColorHex: String?
        let customLabelColorHex: String?
        let customUploadColorHex: String?
        let customDownloadColorHex: String?
        let customWarningColorHex: String?
        let customCriticalColorHex: String?
    }

    private var columns: [Column] = []
    private var isPopoverActive = false
    private var lastSnapshot: MetricsSnapshot?
    private weak var lastSettings: AppSettings?
    private var renderStyle: RenderStyle?

    private var numberFont = MenuBarFontFactory.nsFont(
        size: CGFloat(MenuBarAppearanceDefaults.numberFontSize),
        weight: MenuBarAppearanceDefaults.numberFontWeight,
        design: MenuBarAppearanceDefaults.fontDesign,
        monospacedDigits: true
    )
    private var unitFont = MenuBarFontFactory.nsFont(
        size: CGFloat(MenuBarAppearanceDefaults.unitFontSize),
        weight: MenuBarAppearanceDefaults.unitFontWeight,
        design: MenuBarAppearanceDefaults.fontDesign,
        monospacedDigits: false
    )
    private var labelFont = MenuBarFontFactory.nsFont(
        size: CGFloat(MenuBarAppearanceDefaults.labelFontSize),
        weight: MenuBarAppearanceDefaults.labelFontWeight,
        design: MenuBarAppearanceDefaults.fontDesign,
        monospacedDigits: false
    )

    private let rightAlignStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        return style
    }()

    private let sidePadding: CGFloat = 7
    private var columnGap: CGFloat = 9
    private let barWidth: CGFloat = 2.8
    private let barSpacing: CGFloat = 3.8

    override var isFlipped: Bool { true }

    /// Pass mouse events directly through to NSStatusBarButton.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let snapshot = lastSnapshot, let settings = lastSettings {
            _ = update(snapshot: snapshot, settings: settings, isPopoverActive: isPopoverActive)
        }
        needsDisplay = true
    }

    private var isDarkMenuBar: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private var primaryInk: NSColor {
        if let hex = renderStyle?.customNumberColorHex {
            return MenuBarColorHex.nsColor(from: hex, fallback: isDarkMenuBar ? .white : .black)
        }
        return isDarkMenuBar ? .white : .black
    }

    private var labelInk: NSColor {
        let opacity = CGFloat(renderStyle?.labelOpacity ?? MenuBarAppearanceDefaults.labelOpacity)
        if let hex = renderStyle?.customLabelColorHex {
            return MenuBarColorHex.nsColor(from: hex, fallback: primaryInk).withAlphaComponent(opacity)
        }
        return primaryInk.withAlphaComponent(opacity)
    }

    func setPopoverActive(_ active: Bool) {
        guard isPopoverActive != active else { return }
        isPopoverActive = active
        needsDisplay = true
    }

    @discardableResult
    func update(snapshot: MetricsSnapshot, settings: AppSettings, isPopoverActive: Bool) -> (width: CGFloat, needsRedraw: Bool) {
        self.lastSnapshot = snapshot
        self.lastSettings = settings
        let activeChanged = (self.isPopoverActive != isPopoverActive)
        self.isPopoverActive = isPopoverActive
        let dark = isDarkMenuBar

        let nextStyle = RenderStyle(
            isDark: dark,
            fontDesign: settings.menuBarFontDesign,
            numberSize: settings.menuBarNumberFontSize,
            numberWeight: settings.menuBarNumberFontWeight,
            labelSize: settings.menuBarLabelFontSize,
            labelWeight: settings.menuBarLabelFontWeight,
            labelOpacity: settings.menuBarLabelOpacity,
            unitSize: settings.menuBarUnitFontSize,
            unitWeight: settings.menuBarUnitFontWeight,
            columnGap: settings.menuBarColumnSpacing,
            customNumberColorHex: settings.useCustomNumberColor ? settings.customNumberColorHex : nil,
            customLabelColorHex: settings.useCustomLabelColor ? settings.customLabelColorHex : nil,
            customUploadColorHex: settings.useCustomUploadColor ? settings.customUploadColorHex : nil,
            customDownloadColorHex: settings.useCustomDownloadColor ? settings.customDownloadColorHex : nil,
            customWarningColorHex: settings.useCustomWarningColor ? settings.customWarningColorHex : nil,
            customCriticalColorHex: settings.useCustomCriticalColor ? settings.customCriticalColorHex : nil
        )

        let styleChanged = (self.renderStyle != nextStyle)
        if styleChanged {
            self.renderStyle = nextStyle
            self.columnGap = CGFloat(nextStyle.columnGap)
            self.numberFont = MenuBarFontFactory.nsFont(
                size: CGFloat(nextStyle.numberSize),
                weight: nextStyle.numberWeight,
                design: nextStyle.fontDesign,
                monospacedDigits: true
            )
            self.unitFont = MenuBarFontFactory.nsFont(
                size: CGFloat(nextStyle.unitSize),
                weight: nextStyle.unitWeight,
                design: nextStyle.fontDesign,
                monospacedDigits: false
            )
            self.labelFont = MenuBarFontFactory.nsFont(
                size: CGFloat(nextStyle.labelSize),
                weight: nextStyle.labelWeight,
                design: nextStyle.fontDesign,
                monospacedDigits: false
            )
        }

        let enhanced = settings.statusBarStyle == .enhanced
        let alerts = settings.useColorAlerts
        let speedUnit = settings.networkSpeedUnit
        var nextColumns: [Column] = []

        let numExtra = max(0.0, nextStyle.numberSize - 9.3)
        let lblExtra = max(0.0, nextStyle.labelSize - 7.4)
        let unitExtra = max(0.0, nextStyle.unitSize - 7.5)
        let weightExtra: Double = (nextStyle.numberWeight == .bold ? 2.5 : (nextStyle.numberWeight == .semibold ? 1.0 : 0.0))
        let monoExtra: Double = (nextStyle.fontDesign == .monospaced ? 4.0 : 0.0)

        let networkColWidth = ceil(CGFloat(48.0 + numExtra * 3.8 + unitExtra * 1.6 + weightExtra + monoExtra))
        let baseScalarWidth = ceil(
            CGFloat((settings.temperatureUnit == .fahrenheit ? 55.0 : 51.0)
                    + numExtra * 3.6
                    + lblExtra * 3.2
                    + unitExtra * 1.5
                    + weightExtra
                    + monoExtra)
        )

        // 1. Network Column (↑ / ↓)
        if settings.showNetwork {
            let upParts = MetricFormatter.compactSpeedParts(snapshot.network.uploadBytesPerSec, unit: speedUnit)
            let downParts = MetricFormatter.compactSpeedParts(snapshot.network.downloadBytesPerSec, unit: speedUnit)
            let upActive = snapshot.network.uploadBytesPerSec >= 1_024
            let downActive = snapshot.network.downloadBytesPerSec >= 1_024

            nextColumns.append(
                Column(
                    width: networkColWidth,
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
            let cpuColor = resolvedCPUColor(usage: cpuPct, alerts: alerts, style: nextStyle)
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
                    pairBottomColor: alerts ? resolvedDownloadColor(style: nextStyle) : primaryInk.withAlphaComponent(0.75)
                )
            )
        }

        if settings.showTemperature {
            let tempC = snapshot.temperature.cpuCelsius
            let (tempNum, tempUnit) = Self.temperatureParts(tempC, unit: settings.temperatureUnit)
            let (peakNum, peakUnit) = Self.temperatureParts(snapshot.temperature.cpuMaxCelsius, unit: settings.temperatureUnit)
            let tempColor = resolvedTempColor(celsius: tempC, alerts: alerts, style: nextStyle)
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
            let memColor = resolvedMemoryColor(level: snapshot.memory.pressureLevel, percent: memPct, alerts: alerts, style: nextStyle)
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
                    pairBottomColor: alerts ? Self.palettePurple(dark: dark) : primaryInk.withAlphaComponent(0.75)
                )
            )
        }

        if settings.showDisk {
            let diskPct = snapshot.disk.usagePercent
            let diskColor = resolvedDiskColor(percent: diskPct, alerts: alerts, style: nextStyle)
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

        if settings.showBattery && snapshot.battery.isPresent {
            let bat = snapshot.battery
            let batPct = Double(bat.chargePercent)
            let batColor = resolvedBatteryColor(battery: bat, alerts: alerts, style: nextStyle)
            let wattText: (String, String) = {
                let absW = abs(bat.powerWatts)
                if absW >= 0.4 {
                    let sign = bat.powerWatts >= 0 ? "+" : "-"
                    return (String(format: "%@%.0f", sign, absW), "W")
                }
                return bat.externalConnected ? ("AC", "") : ("0", "W")
            }()

            entries.append(
                ScalarEntry(
                    primary: RowItem(
                        lead: .text("BAT"),
                        number: "\(bat.chargePercent)",
                        unit: "%",
                        valueColor: alerts && (bat.chargePercent <= 20 || bat.isCharging) ? batColor : nil
                    ),
                    standaloneSecondary: RowItem(
                        lead: .text("PWR"),
                        number: wattText.0,
                        unit: wattText.1,
                        valueColor: alerts && bat.isCharging ? resolvedDownloadColor(style: nextStyle) : nil
                    ),
                    gaugeFraction: min(max(batPct / 100.0, 0), 1),
                    gaugeColor: batColor,
                    pairBottomColor: batColor
                )
            )
        }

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

        let contentChanged = activeChanged || styleChanged || (self.columns != nextColumns)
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
        let numSize = CGFloat(renderStyle?.numberSize ?? MenuBarAppearanceDefaults.numberFontSize)
        let lineStep: CGFloat = min(max(floor(numSize + 1.0), 9.5), 11.0)
        let topY = floor((totalHeight - lineStep * 2.0) / 2.0)
        let bottomY = topY + lineStep

        var cursorX = sidePadding
        let dividerColor = primaryInk.withAlphaComponent(0.28)

        for (index, column) in columns.enumerated() {
            if index > 0 {
                let dividerX = cursorX - columnGap / 2
                dividerColor.setFill()
                NSRect(x: dividerX, y: topY + 3.0, width: 0.85, height: 14).fill()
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
        primaryInk.withAlphaComponent(0.26).setFill()
        trackPath.fill()

        let fillHeight = max(barWidth + 1.0, height * CGFloat(min(max(spec.fraction, 0), 1)))
        let fillRect = NSRect(x: x, y: y + (height - fillHeight), width: barWidth, height: fillHeight)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barWidth / 2, yRadius: barWidth / 2)

        if let gradient = NSGradient(starting: spec.topColor, ending: spec.bottomColor) {
            NSGraphicsContext.saveGraphicsState()
            fillPath.addClip()
            gradient.draw(in: fillRect, angle: 90)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            spec.topColor.setFill()
            fillPath.fill()
        }
    }

    private func drawRow(_ row: RowItem, x: CGFloat, y: CGFloat, width: CGFloat) {
        let ink = primaryInk
        let primaryColor = row.valueColor ?? ink
        let unitColor = row.valueColor?.withAlphaComponent(0.90) ?? ink.withAlphaComponent(0.88)

        switch row.lead {
        case .uploadArrow(let active, let tinted):
            let color: NSColor
            if tinted, let style = renderStyle {
                let base = resolvedUploadColor(style: style)
                color = active ? base : base.withAlphaComponent(0.72)
            } else {
                color = ink.withAlphaComponent(active ? 1.0 : 0.68)
            }
            drawMicroTriangle(up: true, x: x + 0.5, y: y + 2.5, color: color)

        case .downloadArrow(let active, let tinted):
            let color: NSColor
            if tinted, let style = renderStyle {
                let base = resolvedDownloadColor(style: style)
                color = active ? base : base.withAlphaComponent(0.72)
            } else {
                color = ink.withAlphaComponent(active ? 1.0 : 0.68)
            }
            drawMicroTriangle(up: false, x: x + 0.5, y: y + 2.5, color: color)

        case .text(let tag):
            let lblSize = CGFloat(renderStyle?.labelSize ?? MenuBarAppearanceDefaults.labelFontSize)
            let numSize = CGFloat(renderStyle?.numberSize ?? MenuBarAppearanceDefaults.numberFontSize)
            let verticalNudge = max(0, (numSize - lblSize) * 0.45)
            let tagAttr: [NSAttributedString.Key: Any] = [
                .font: labelFont,
                .foregroundColor: labelInk,
                .kern: 0.2
            ]
            (tag as NSString).draw(
                in: NSRect(x: x, y: y + verticalNudge, width: max(23, lblSize * 3.3), height: lblSize + 4),
                withAttributes: tagAttr
            )
        }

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
                        .baselineOffset: 0.35
                    ]
                )
            )
        }

        let numH = CGFloat(renderStyle?.numberSize ?? MenuBarAppearanceDefaults.numberFontSize) + 3.0
        combined.addAttribute(.paragraphStyle, value: rightAlignStyle, range: NSRange(location: 0, length: combined.length))
        combined.draw(in: NSRect(x: x, y: y - 0.6, width: width, height: numH))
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

    // MARK: - Appearance-Aware + User-Customizable Palette

    private func resolvedUploadColor(style: RenderStyle) -> NSColor {
        if let hex = style.customUploadColorHex {
            return MenuBarColorHex.nsColor(from: hex, fallback: Self.paletteCyan(dark: style.isDark))
        }
        return Self.paletteCyan(dark: style.isDark)
    }

    private func resolvedDownloadColor(style: RenderStyle) -> NSColor {
        if let hex = style.customDownloadColorHex {
            return MenuBarColorHex.nsColor(from: hex, fallback: Self.paletteGreen(dark: style.isDark))
        }
        return Self.paletteGreen(dark: style.isDark)
    }

    private func resolvedWarningColor(style: RenderStyle) -> NSColor {
        if let hex = style.customWarningColorHex {
            return MenuBarColorHex.nsColor(from: hex, fallback: Self.paletteAmber(dark: style.isDark))
        }
        return Self.paletteAmber(dark: style.isDark)
    }

    private func resolvedCriticalColor(style: RenderStyle) -> NSColor {
        if let hex = style.customCriticalColorHex {
            return MenuBarColorHex.nsColor(from: hex, fallback: Self.paletteRed(dark: style.isDark))
        }
        return Self.paletteRed(dark: style.isDark)
    }

    private static func paletteCyan(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 0.38, green: 0.90, blue: 1.00, alpha: 1.0)
            : NSColor(srgbRed: 0.01, green: 0.42, blue: 0.68, alpha: 1.0)
    }

    private static func paletteGreen(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 0.34, green: 0.94, blue: 0.58, alpha: 1.0)
            : NSColor(srgbRed: 0.02, green: 0.48, blue: 0.33, alpha: 1.0)
    }

    private static func paletteYellow(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.00, green: 0.90, blue: 0.40, alpha: 1.0)
            : NSColor(srgbRed: 0.63, green: 0.38, blue: 0.02, alpha: 1.0)
    }

    private static func paletteAmber(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.00, green: 0.82, blue: 0.28, alpha: 1.0)
            : NSColor(srgbRed: 0.72, green: 0.32, blue: 0.03, alpha: 1.0)
    }

    private static func paletteRed(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 1.00, green: 0.44, blue: 0.44, alpha: 1.0)
            : NSColor(srgbRed: 0.78, green: 0.11, blue: 0.12, alpha: 1.0)
    }

    private static func palettePurple(dark: Bool) -> NSColor {
        dark
            ? NSColor(srgbRed: 0.76, green: 0.68, blue: 1.00, alpha: 1.0)
            : NSColor(srgbRed: 0.43, green: 0.16, blue: 0.85, alpha: 1.0)
    }

    private func neutralBar(dark: Bool) -> NSColor {
        primaryInk.withAlphaComponent(0.88)
    }

    private func resolvedCPUColor(usage: Double, alerts: Bool, style: RenderStyle) -> NSColor {
        guard alerts else { return neutralBar(dark: style.isDark) }
        if usage >= 85 { return resolvedCriticalColor(style: style) }
        if usage >= 65 { return resolvedWarningColor(style: style) }
        return resolvedUploadColor(style: style)
    }

    private func resolvedTempColor(celsius: Double?, alerts: Bool, style: RenderStyle) -> NSColor {
        guard alerts, let c = celsius else { return neutralBar(dark: style.isDark) }
        if c >= 85 { return resolvedCriticalColor(style: style) }
        if c >= 72 { return resolvedWarningColor(style: style) }
        if c >= 58 { return Self.paletteYellow(dark: style.isDark) }
        return resolvedDownloadColor(style: style)
    }

    private func resolvedMemoryColor(level: MemoryPressureLevel, percent: Double, alerts: Bool, style: RenderStyle) -> NSColor {
        guard alerts else { return neutralBar(dark: style.isDark) }
        switch level {
        case .critical: return resolvedCriticalColor(style: style)
        case .warning: return resolvedWarningColor(style: style)
        case .normal: return percent >= 88 ? resolvedWarningColor(style: style) : Self.palettePurple(dark: style.isDark)
        }
    }

    private func resolvedDiskColor(percent: Double, alerts: Bool, style: RenderStyle) -> NSColor {
        guard alerts else { return neutralBar(dark: style.isDark) }
        if percent >= 92 { return resolvedCriticalColor(style: style) }
        if percent >= 85 { return resolvedWarningColor(style: style) }
        return Self.palettePurple(dark: style.isDark)
    }

    private func resolvedBatteryColor(battery: BatteryMetrics, alerts: Bool, style: RenderStyle) -> NSColor {
        guard alerts else { return neutralBar(dark: style.isDark) }
        if battery.chargePercent <= 15 { return resolvedCriticalColor(style: style) }
        if battery.chargePercent <= 25 { return resolvedWarningColor(style: style) }
        if battery.isCharging { return resolvedDownloadColor(style: style) }
        return resolvedUploadColor(style: style)
    }
}
