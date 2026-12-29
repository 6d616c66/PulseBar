import SwiftUI

/// Cached static radial tick dial rasterized once via drawingGroup.
private struct DialTicksBackground: View, Equatable {
    let size: CGFloat

    var body: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let outerR = min(canvasSize.width, canvasSize.height) / 2 - 1.5
            let tickCount = 44
            for i in 0..<tickCount {
                let angle = (Double(i) / Double(tickCount)) * 2.0 * .pi - .pi / 2.0
                let isMajor = i % 11 == 0
                let len: CGFloat = isMajor ? 5.5 : 3.8
                let innerR = outerR - len

                let p1 = CGPoint(x: center.x + cos(angle) * innerR, y: center.y + sin(angle) * innerR)
                let p2 = CGPoint(x: center.x + cos(angle) * outerR, y: center.y + sin(angle) * outerR)

                var path = Path()
                path.move(to: p1)
                path.addLine(to: p2)

                let alpha: Double = isMajor ? 0.24 : 0.13
                context.stroke(path, with: .color(Color.primary.opacity(alpha)), lineWidth: isMajor ? 1.0 : 0.7)
            }
        }
        .frame(width: size, height: size)
        .drawingGroup()
    }
}

/// Precision Swiss-instrument radial dial gauge with 44 cached hairline ticks and luminous clockwise gradient arc.
struct RingGaugeView: View {
    let progress: Double // 0...1
    let valueText: String
    let subtitle: String
    let arcColors: [Color]
    var size: CGFloat = 82
    var lineWidth: CGFloat = 6.5

    var body: some View {
        let clamped = min(max(progress, 0.02), 1.0)
        let glowColor = arcColors.first ?? PulsePalette.cpuCyan

        ZStack {
            DialTicksBackground(size: size)
                .equatable()

            // Subtle base track inside the ticks
            Circle()
                .inset(by: lineWidth / 2 + 1.5)
                .stroke(Color.primary.opacity(0.06), lineWidth: lineWidth)

            // Lightweight luminous aura underlay (zero offscreen Gaussian blur cost)
            Circle()
                .inset(by: lineWidth / 2 + 1.5)
                .trim(from: 0, to: clamped)
                .stroke(
                    glowColor.opacity(0.22),
                    style: StrokeStyle(lineWidth: lineWidth + 3.6, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.18), value: clamped)

            // Active luminous gradient arc starting cleanly at 12 o'clock
            Circle()
                .inset(by: lineWidth / 2 + 1.5)
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: arcColors + [arcColors.last ?? glowColor]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.18), value: clamped)

            VStack(spacing: 1) {
                Text(valueText)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Sculpted mini thermal spectrum indicator bar with crisp needle marker (used inside Thermal Core tile).
struct MiniThermalSpectrumStrip: View {
    let celsius: Double?

    var body: some View {
        let clamped = min(max(((celsius ?? 35.0) - 25.0) / 70.0, 0.04), 0.96)

        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.14))

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: PulsePalette.thermalSpectrumColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .opacity(0.92)
                    .mask(
                        HStack(spacing: 0) {
                            Capsule()
                                .frame(width: max(8, geo.size.width * min(clamped + 0.14, 1.0)))
                            Spacer(minLength: 0)
                        }
                    )

                // Crisp bright needle showing exact thermal position
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white)
                    .frame(width: 2.2, height: 9)
                    .shadow(color: Color.black.opacity(0.45), radius: 1.5)
                    .offset(x: max(0, min(geo.size.width - 2.2, geo.size.width * clamped - 1.1)))
                    .animation(.easeOut(duration: 0.3), value: clamped)
            }
            .frame(height: 5.5)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 9)
    }
}

/// Full thermal bar spanning 20°C–95°C for the Sensors tab with peak marker tick.
struct ThermalSpectrumBar: View {
    let averageCelsius: Double
    let maxCelsius: Double
    let label: String
    let sensorCount: Int
    let unit: TemperatureUnit
    var lang: ResolvedLanguage = .zh

    private let minTemp = 20.0
    private let maxTemp = 95.0

    var body: some View {
        let avgFrac = min(max((averageCelsius - minTemp) / (maxTemp - minTemp), 0.04), 1.0)
        let peakFrac = min(max((maxCelsius - minTemp) / (maxTemp - minTemp), 0.04), 1.0)
        let tint = PulsePalette.thermalColor(averageCelsius)

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(tint)
                        .frame(width: 6, height: 6)
                    Text(label)
                        .font(.system(size: 11, weight: .medium))
                    Text("×\(sensorCount)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                HStack(spacing: 6) {
                    if abs(maxCelsius - averageCelsius) >= 0.6 {
                        Text("\(L10n.t("峰", "Pk", lang: lang)) \(MetricFormatter.temperature(maxCelsius, unit: unit, compact: true))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(MetricFormatter.temperature(averageCelsius, unit: unit))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(tint)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: PulsePalette.thermalSpectrumColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .mask(
                            HStack(spacing: 0) {
                                Capsule()
                                    .frame(width: max(6, geo.size.width * avgFrac))
                                Spacer(minLength: 0)
                            }
                        )
                        .animation(.easeOut(duration: 0.3), value: avgFrac)

                    if peakFrac > avgFrac + 0.015 {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.white.opacity(0.9))
                            .frame(width: 2, height: 8)
                            .shadow(color: Color.black.opacity(0.35), radius: 1)
                            .offset(x: min(geo.size.width - 2, geo.size.width * peakFrac))
                    }
                }
            }
            .frame(height: 6)
        }
    }
}

/// Sculpted pill-cylinder per-core equalizer adapting cleanly from 4/8 cores (Apple Silicon) to 12/16+ threads (Intel).
struct CoreEqualizerView: View {
    let usages: [Double]

    var body: some View {
        let dense = usages.count > 10
        HStack(spacing: dense ? 3 : 6) {
            ForEach(Array(usages.enumerated()), id: \.offset) { index, usage in
                let clamped = min(max(usage / 100.0, 0), 1)
                let colors: [Color] = usage >= 85
                    ? [PulsePalette.critical, PulsePalette.warning]
                    : (usage >= 65
                        ? [PulsePalette.warning, PulsePalette.warm]
                        : [PulsePalette.cpuCyan, PulsePalette.download])

                VStack(spacing: dense ? 3 : 4) {
                    GeometryReader { geo in
                        let barWidth = min(geo.size.width, dense ? 10.0 : 13.5)
                        let fillH = max(5, geo.size.height * CGFloat(clamped))
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(Color.primary.opacity(0.085))
                                .frame(width: barWidth)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: colors,
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: barWidth, height: fillH)
                                .animation(.easeOut(duration: 0.16), value: fillH)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(height: 28)

                    Text(dense ? "\(index + 1)" : "C\(index + 1)")
                        .font(.system(size: dense ? 7.5 : 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
            }
        }
    }
}

/// Live preview mockup of the macOS menu bar shown inside Settings.
struct LiveMenuBarPreview: View {
    let snapshot: MetricsSnapshot
    @ObservedObject var settings: AppSettings

    var body: some View {
        let lang = settings.resolvedLanguage
        let enhanced = settings.statusBarStyle == .enhanced
        let alerts = settings.useColorAlerts
        let up = MetricFormatter.compactSpeedParts(snapshot.network.uploadBytesPerSec, unit: settings.networkSpeedUnit)
        let down = MetricFormatter.compactSpeedParts(snapshot.network.downloadBytesPerSec, unit: settings.networkSpeedUnit)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.t("顶部菜单栏实时预览", "Live Menu Bar Preview", lang: lang))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                FrostedMetaBadge(text: settings.statusBarStyle.localized(lang))
            }

            HStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 9) {
                    if settings.showNetwork {
                        VStack(alignment: .trailing, spacing: 0.5) {
                            previewSpeedRow(isUp: true, parts: up, tinted: alerts)
                            previewSpeedRow(isUp: false, parts: down, tinted: alerts)
                        }
                        .frame(width: 48)
                    }

                    if settings.showCPU || settings.showTemperature {
                        if settings.showNetwork { previewDivider }
                        HStack(spacing: 3.5) {
                            if enhanced {
                                previewGradientMiniBar(
                                    fraction: snapshot.cpu.totalUsage / 100.0,
                                    topColor: alerts ? PulsePalette.cpuColor(snapshot.cpu.totalUsage) : .white.opacity(0.8),
                                    bottomColor: alerts ? PulsePalette.download : .white.opacity(0.55)
                                )
                            }
                            VStack(alignment: .trailing, spacing: 0.5) {
                                if settings.showCPU {
                                    previewScalarRow(
                                        tag: "CPU",
                                        value: "\(Int(snapshot.cpu.totalUsage.rounded()))",
                                        unit: "%",
                                        tint: alerts && snapshot.cpu.totalUsage >= 65 ? PulsePalette.cpuColor(snapshot.cpu.totalUsage) : nil
                                    )
                                }
                                if settings.showTemperature {
                                    let tempStr = MetricFormatter.temperature(snapshot.temperature.cpuCelsius, unit: settings.temperatureUnit, compact: true)
                                    previewScalarRow(
                                        tag: "TMP",
                                        value: tempStr.replacingOccurrences(of: "°C", with: "").replacingOccurrences(of: "°F", with: ""),
                                        unit: settings.temperatureUnit == .celsius ? "°" : "°F",
                                        tint: alerts && (snapshot.temperature.cpuCelsius ?? 0) >= 72 ? PulsePalette.thermalColor(snapshot.temperature.cpuCelsius) : nil
                                    )
                                }
                            }
                            .frame(width: 48)
                        }
                    }

                    if settings.showMemory || settings.showDisk {
                        if settings.showNetwork || settings.showCPU || settings.showTemperature { previewDivider }
                        HStack(spacing: 3.5) {
                            if enhanced {
                                previewGradientMiniBar(
                                    fraction: snapshot.memory.usagePercent / 100.0,
                                    topColor: alerts ? PulsePalette.pressureColor(snapshot.memory.pressureLevel) : .white.opacity(0.8),
                                    bottomColor: alerts ? PulsePalette.diskEnd : .white.opacity(0.55)
                                )
                            }
                            VStack(alignment: .trailing, spacing: 0.5) {
                                if settings.showMemory {
                                    previewScalarRow(
                                        tag: "MEM",
                                        value: "\(Int(snapshot.memory.usagePercent.rounded()))",
                                        unit: "%",
                                        tint: alerts && snapshot.memory.pressureLevel != .normal ? PulsePalette.pressureColor(snapshot.memory.pressureLevel) : nil
                                    )
                                }
                                if settings.showDisk {
                                    previewScalarRow(
                                        tag: "SSD",
                                        value: "\(Int(snapshot.disk.usagePercent.rounded()))",
                                        unit: "%",
                                        tint: alerts && snapshot.disk.usagePercent >= 85 ? PulsePalette.diskColor(snapshot.disk.usagePercent) : nil
                                    )
                                }
                            }
                            .frame(width: 48)
                        }
                    }

                    if settings.showBattery && snapshot.battery.isPresent {
                        if settings.showNetwork || settings.showCPU || settings.showTemperature || settings.showMemory || settings.showDisk {
                            previewDivider
                        }
                        HStack(spacing: 3.5) {
                            if enhanced {
                                previewGradientMiniBar(
                                    fraction: Double(snapshot.battery.chargePercent) / 100.0,
                                    topColor: alerts ? PulsePalette.download : .white.opacity(0.8),
                                    bottomColor: alerts ? PulsePalette.cpuCyan : .white.opacity(0.55)
                                )
                            }
                            VStack(alignment: .trailing, spacing: 0.5) {
                                previewScalarRow(
                                    tag: "BAT",
                                    value: "\(snapshot.battery.chargePercent)",
                                    unit: "%",
                                    tint: alerts && snapshot.battery.chargePercent <= 20 ? PulsePalette.critical : nil
                                )
                                let absW = abs(snapshot.battery.powerWatts)
                                let pwrVal = absW >= 0.4
                                    ? String(format: "%@%.0f", snapshot.battery.powerWatts >= 0 ? "+" : "-", absW)
                                    : (snapshot.battery.externalConnected ? "AC" : "0")
                                previewScalarRow(
                                    tag: "PWR",
                                    value: pwrVal,
                                    unit: absW >= 0.4 ? "W" : "",
                                    tint: alerts && snapshot.battery.isCharging ? PulsePalette.download : nil
                                )
                            }
                            .frame(width: 48)
                        }
                    }

                    if !settings.hasAnyVisibleModule {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                )
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.11, green: 0.14, blue: 0.21),
                        Color(red: 0.16, green: 0.19, blue: 0.27)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
            )
        }
    }

    private var previewNumberColor: Color {
        settings.useCustomNumberColor
            ? MenuBarColorHex.swiftUIColor(from: settings.customNumberColorHex, fallback: .white)
            : .white
    }

    private var previewLabelColor: Color {
        let base = settings.useCustomLabelColor
            ? MenuBarColorHex.swiftUIColor(from: settings.customLabelColorHex, fallback: previewNumberColor)
            : previewNumberColor
        return base.opacity(settings.menuBarLabelOpacity)
    }

    private var previewUploadColor: Color {
        settings.useCustomUploadColor
            ? MenuBarColorHex.swiftUIColor(from: settings.customUploadColorHex, fallback: PulsePalette.upload)
            : PulsePalette.upload
    }

    private var previewDownloadColor: Color {
        settings.useCustomDownloadColor
            ? MenuBarColorHex.swiftUIColor(from: settings.customDownloadColorHex, fallback: PulsePalette.download)
            : PulsePalette.download
    }

    private func previewAlertTint(isWarning: Bool, isCritical: Bool, fallback: Color) -> Color {
        if isCritical && settings.useCustomCriticalColor {
            return MenuBarColorHex.swiftUIColor(from: settings.customCriticalColorHex, fallback: fallback)
        }
        if isWarning && settings.useCustomWarningColor {
            return MenuBarColorHex.swiftUIColor(from: settings.customWarningColorHex, fallback: fallback)
        }
        return fallback
    }

    private var previewDivider: some View {
        Rectangle()
            .fill(previewNumberColor.opacity(0.28))
            .frame(width: 0.85, height: 14)
    }

    private func previewGradientMiniBar(fraction: Double, topColor: Color, bottomColor: Color) -> some View {
        let clamped = min(max(fraction, 0.14), 1.0)
        return ZStack(alignment: .bottom) {
            Capsule()
                .fill(previewNumberColor.opacity(0.26))
                .frame(width: 2.8, height: 16)
            Capsule()
                .fill(LinearGradient(colors: [topColor, bottomColor], startPoint: .top, endPoint: .bottom))
                .frame(width: 2.8, height: max(3.5, 16 * clamped))
        }
    }

    private func previewSpeedRow(isUp: Bool, parts: (number: String, unit: String), tinted: Bool) -> some View {
        let design = settings.menuBarFontDesign.swiftUIDesign
        return HStack(spacing: 2) {
            Text(isUp ? "▲" : "▼")
                .font(.system(size: 5.5))
                .foregroundStyle(tinted ? (isUp ? previewUploadColor : previewDownloadColor) : previewNumberColor.opacity(0.85))
            Spacer(minLength: 1)
            HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                Text(parts.number)
                    .font(.system(size: settings.menuBarNumberFontSize, weight: settings.menuBarNumberFontWeight.swiftUIWeight, design: design))
                    .monospacedDigit()
                    .foregroundStyle(previewNumberColor)
                Text(parts.unit)
                    .font(.system(size: settings.menuBarUnitFontSize, weight: settings.menuBarUnitFontWeight.swiftUIWeight, design: design))
                    .foregroundStyle(previewNumberColor.opacity(0.88))
            }
        }
    }

    private func previewScalarRow(tag: String, value: String, unit: String, tint: Color?) -> some View {
        let design = settings.menuBarFontDesign.swiftUIDesign
        let resolvedTint: Color = {
            guard let tint else { return previewNumberColor }
            if tint == PulsePalette.critical {
                return previewAlertTint(isWarning: false, isCritical: true, fallback: tint)
            }
            if tint == PulsePalette.warning {
                return previewAlertTint(isWarning: true, isCritical: false, fallback: tint)
            }
            return tint
        }()

        return HStack(spacing: 2) {
            Text(tag)
                .font(.system(size: settings.menuBarLabelFontSize, weight: settings.menuBarLabelFontWeight.swiftUIWeight, design: design))
                .foregroundStyle(previewLabelColor)
            Spacer(minLength: 1)
            HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                Text(value)
                    .font(.system(size: settings.menuBarNumberFontSize, weight: settings.menuBarNumberFontWeight.swiftUIWeight, design: design))
                    .monospacedDigit()
                    .foregroundStyle(resolvedTint)
                Text(unit)
                    .font(.system(size: settings.menuBarUnitFontSize, weight: settings.menuBarUnitFontWeight.swiftUIWeight, design: design))
                    .foregroundStyle(resolvedTint.opacity(0.88))
            }
        }
    }
}
