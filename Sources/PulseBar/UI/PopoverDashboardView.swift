import AppKit
import Darwin
import SwiftUI

struct PopoverDashboardView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var doctor: NetworkDoctorManager
    @ObservedObject var cleaner: JunkCleanerManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var navigation: PopoverNavigationState
    let onQuit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var tabAnimation

    @State private var showRawSensors = false
    @State private var copiedIP = false

    private static let chipBrand: String = {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        if size > 0, sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 {
            var brand = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
            // Shorten verbose Intel CPU strings like "Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz"
            brand = brand
                .replacingOccurrences(of: "(R)", with: "")
                .replacingOccurrences(of: "(TM)", with: "")
                .replacingOccurrences(of: " CPU", with: "")
            if let atRange = brand.range(of: " @") {
                brand = String(brand[..<atRange.lowerBound])
            }
            while brand.contains("  ") {
                brand = brand.replacingOccurrences(of: "  ", with: " ")
            }
            brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
            if !brand.isEmpty { return brand }
        }
        return "Mac"
    }()

    var body: some View {
        ZStack {
            ambientBackground

            VStack(spacing: 0) {
                headerBar
                Divider().opacity(0.28)

                Group {
                    switch navigation.selectedTab {
                    case .overview:
                        overviewTab
                    case .cleaner:
                        JunkCleanerTabView(cleaner: cleaner, disk: monitor.snapshot.disk)
                    case .doctor:
                        NetworkDoctorTabView(doctor: doctor)
                    case .sensors:
                        sensorsTab
                    case .settings:
                        settingsTab
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.28)
                footerBar
            }
        }
        .frame(width: 444, height: 616)
    }

    // MARK: - Liquid Glass Ambient Backdrop

    private var ambientBackground: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)

            if colorScheme == .dark {
                Color(red: 0.08, green: 0.10, blue: 0.14).opacity(0.54)
            }

            RadialGradient(
                colors: [
                    PulsePalette.cpuCyan.opacity(colorScheme == .dark ? 0.075 : 0.045),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 12,
                endRadius: 230
            )
            RadialGradient(
                colors: [
                    PulsePalette.download.opacity(colorScheme == .dark ? 0.055 : 0.03),
                    Color.clear
                ],
                center: .bottomTrailing,
                startRadius: 12,
                endRadius: 220
            )
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 9) {
            appLogoView

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text("PulseBar")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    Circle()
                        .fill(PulsePalette.download)
                        .frame(width: 5.5, height: 5.5)
                        .shadow(color: PulsePalette.download.opacity(0.8), radius: 3.5)
                }
                Text("\(Self.chipBrand) · \(monitor.snapshot.cpu.coreCount) 核")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            tabSegmentedControl

            Button(action: onQuit) {
                Image(systemName: "power")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverIconButtonStyle())
            .help("退出 PulseBar")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private var tabSegmentedControl: some View {
        let isDark = colorScheme == .dark
        let trackFill = isDark ? Color.white.opacity(0.045) : Color.black.opacity(0.05)
        let trackStroke = isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.07)

        return HStack(spacing: 2) {
            ForEach(DashboardTab.allCases) { tab in
                tabPillButton(for: tab)
            }
        }
        .padding(2.5)
        .background(trackFill, in: Capsule())
        .overlay(Capsule().strokeBorder(trackStroke, lineWidth: 0.7))
    }

    private func tabPillButton(for tab: DashboardTab) -> some View {
        let isSelected = navigation.selectedTab == tab
        let isDark = colorScheme == .dark
        let thumbFill = isDark ? Color.white.opacity(0.15) : Color.white.opacity(0.95)
        let thumbStroke = isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.06)
        let thumbShadow = Color.black.opacity(isDark ? 0.28 : 0.08)

        let indicatorColor: Color? = {
            if tab == .doctor && (doctor.overallState == .fail || doctor.overallState == .warn || doctor.isRunning) {
                return doctor.isRunning
                    ? PulsePalette.cpuCyan
                    : (doctor.overallState == .fail ? PulsePalette.critical : PulsePalette.warning)
            }
            if tab == .cleaner && (cleaner.isBusy || (cleaner.phase == .scanned && cleaner.selectedBytes >= 100_000_000)) {
                return cleaner.isBusy ? PulsePalette.cpuCyan : PulsePalette.diskEnd
            }
            return nil
        }()

        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                navigation.selectedTab = tab
            }
        } label: {
            HStack(spacing: 3) {
                Text(tab.rawValue)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if let indicatorColor {
                    Circle()
                        .fill(indicatorColor)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? .primary : .secondary)
            .background {
                if isSelected {
                    Capsule()
                        .fill(thumbFill)
                        .overlay(Capsule().strokeBorder(thumbStroke, lineWidth: 0.6))
                        .shadow(color: thumbShadow, radius: 3, y: 1)
                        .matchedGeometryEffect(id: "activeTabPill", in: tabAnimation)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var appLogoView: some View {
        if Bundle.main.bundleURL.pathExtension == "app",
           let appIcon = NSApp.applicationIconImage {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 30, height: 30)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.09, green: 0.13, blue: 0.20), Color(red: 0.05, green: 0.07, blue: 0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [PulsePalette.upload, PulsePalette.download, PulsePalette.warning],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            .frame(width: 28, height: 28)
        }
    }

    // MARK: - Tab 1: Overview (Nano Banana 3 Bento Control Center)

    private var overviewTab: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                cpuThermalHeroCard
                HStack(alignment: .top, spacing: 10) {
                    memoryBentoCard
                    diskBentoCard
                }
                networkHeroCard
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
    }

    private var cpuThermalHeroCard: some View {
        let cpu = monitor.snapshot.cpu
        let temp = monitor.snapshot.temperature
        let cpuColor = PulsePalette.cpuColor(cpu.totalUsage)
        let tempColor = PulsePalette.thermalColor(temp.cpuCelsius)

        return GlassCard(padding: 13, accentTint: cpuColor) {
            HStack {
                Text("CPU 与核心温度")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                FrostedMetaBadge(text: "\(cpu.coreCount) 核心 · \(temp.source)")
            }

            HStack(alignment: .center, spacing: 12) {
                // 1. Precision Tick-Dial Radial Gauge
                RingGaugeView(
                    progress: cpu.totalUsage / 100.0,
                    valueText: "\(Int(cpu.totalUsage.rounded()))%",
                    subtitle: "CPU",
                    arcColors: PulsePalette.cpuArcColors(cpu.totalUsage),
                    size: 80,
                    lineWidth: 6.4
                )

                // 2. Oscilloscope Spline + User/System Recessed Capsule Pill
                VStack(spacing: 7) {
                    SparklineView(
                        values: monitor.history.cpu,
                        maxValue: 100,
                        lineColor: cpuColor,
                        fillOpacity: 0.24,
                        lineWidth: 1.75,
                        showGrid: true,
                        showVerticalGrid: true,
                        showBeacon: true
                    )
                    .frame(height: 54)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(PulsePalette.cpuCyan)
                            .frame(width: 5, height: 5)
                        Text("用户 \(Int(cpu.userUsage.rounded()))%")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("系统 \(Int(cpu.systemUsage.rounded()))%")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .frame(maxWidth: .infinity)
                    .background(
                        colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.045),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                lineWidth: 0.6
                            )
                    )
                }
                .frame(maxWidth: .infinity)

                // 3. Sculpted Warm-Glow Thermal Core Tile
                RecessedGlassWell(cornerRadius: 12, tint: PulsePalette.warning) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("核心温度")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        Text(MetricFormatter.temperature(temp.cpuCelsius, unit: settings.temperatureUnit))
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(
                                (temp.cpuCelsius ?? 0) >= 72 ? tempColor : .primary
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        if let peak = temp.cpuMaxCelsius {
                            Text("峰值 \(MetricFormatter.temperature(peak, unit: settings.temperatureUnit))")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        } else {
                            Text(temp.source)
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }

                        MiniThermalSpectrumStrip(celsius: temp.cpuCelsius)
                            .padding(.top, 2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .frame(width: 96, alignment: .leading)
                }
            }

            if !cpu.perCoreUsage.isEmpty {
                Divider().opacity(0.22)
                    .padding(.top, 2)
                CoreEqualizerView(usages: cpu.perCoreUsage)
            }
        }
    }

    private var memoryBentoCard: some View {
        let mem = monitor.snapshot.memory
        let total = max(Double(mem.totalBytes), 1)
        let appFrac = Double(mem.appBytes) / total
        let wiredFrac = Double(mem.wiredBytes) / total
        let compFrac = Double(mem.compressedBytes) / total
        let pressureColor = PulsePalette.pressureColor(mem.pressureLevel)

        return GlassCard(padding: 12, accentTint: PulsePalette.memApp) {
            HStack {
                Text("内存")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                StatusPill(text: mem.pressureLevel.rawValue, color: pressureColor)
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(Int(mem.usagePercent.rounded()))%")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("\(MetricFormatter.binaryBytes(mem.usedBytes)) / \(String(format: "%.0f GB", Double(mem.totalBytes) / 1_073_741_824.0))")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            // Segmented Rounded Composition Bar with Clean Gaps
            GeometryReader { geo in
                let gap: CGFloat = 2
                let usableW = max(geo.size.width - gap * 2, 1)
                HStack(spacing: gap) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(PulsePalette.memApp)
                        .frame(width: max(3, usableW * appFrac))
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(PulsePalette.memWired)
                        .frame(width: max(3, usableW * wiredFrac))
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(PulsePalette.memCompressed)
                        .frame(width: max(3, usableW * compFrac))
                    Spacer(minLength: 0)
                }
                .padding(1)
                .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .frame(height: 8.5)

            VStack(spacing: 4) {
                compactKeyValueRow(dot: PulsePalette.memApp, label: "App", value: MetricFormatter.binaryBytes(mem.appBytes))
                compactKeyValueRow(dot: PulsePalette.memWired, label: "联动", value: MetricFormatter.binaryBytes(mem.wiredBytes))
                compactKeyValueRow(dot: PulsePalette.memCompressed, label: "压缩", value: MetricFormatter.binaryBytes(mem.compressedBytes))
            }
            .padding(.top, 2)
        }
    }

    private var diskBentoCard: some View {
        let disk = monitor.snapshot.disk
        let pct = min(max(disk.usagePercent / 100.0, 0), 1)
        let accent = PulsePalette.diskColor(disk.usagePercent)

        return GlassCard(padding: 12, accentTint: accent) {
            HStack(spacing: 5) {
                Text("磁盘")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        navigation.selectedTab = .cleaner
                    }
                    if cleaner.phase == .idle && !cleaner.isBusy {
                        cleaner.startScan()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(PulsePalette.diskEnd)
                        Text("清理")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(PulsePalette.diskEnd)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                }
                .buttonStyle(SubtlePillButtonStyle())
                .help("一键扫描与清理系统及开发缓存")

                FrostedMetaBadge(text: "余 \(MetricFormatter.decimalBytes(disk.availableBytes))")
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(Int(disk.usagePercent.rounded()))%")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("\(MetricFormatter.decimalBytes(disk.usedBytes)) / \(MetricFormatter.decimalBytes(disk.totalBytes))")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: disk.usagePercent >= 85
                                    ? [accent.opacity(0.8), accent]
                                    : [PulsePalette.diskStart, PulsePalette.diskEnd],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, geo.size.width * pct))
                        .shadow(color: accent.opacity(0.32), radius: 3, x: 0, y: 0)
                }
            }
            .frame(height: 8.5)

            VStack(spacing: 4) {
                compactKeyValueRow(
                    dot: PulsePalette.diskEnd.opacity(disk.readBytesPerSec > 10_240 ? 1 : 0.45),
                    label: "读取",
                    value: MetricFormatter.detailedSpeed(disk.readBytesPerSec)
                )
                compactKeyValueRow(
                    dot: PulsePalette.warning.opacity(disk.writeBytesPerSec > 10_240 ? 1 : 0.45),
                    label: "写入",
                    value: MetricFormatter.detailedSpeed(disk.writeBytesPerSec)
                )
                compactKeyValueRow(
                    dot: Color.secondary.opacity(0.45),
                    label: "卷标",
                    value: disk.volumeName
                )
            }
            .padding(.top, 2)
        }
    }

    private var networkHeroCard: some View {
        let net = monitor.snapshot.network

        return GlassCard(padding: 13, accentTint: PulsePalette.download) {
            HStack(spacing: 6) {
                Text("实时网络")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        navigation.selectedTab = .doctor
                    }
                    if doctor.overallState == .idle && !doctor.isRunning {
                        doctor.startDiagnose()
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "stethoscope")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(PulsePalette.cpuCyan)
                        Text("网络体检")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(PulsePalette.cpuCyan)
                    }
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                }
                .buttonStyle(SubtlePillButtonStyle())
                .help("进入「网络医生」一键检测并修复网络、DNS、代理与根证书")

                Button {
                    if let ip = net.localIPAddress {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ip, forType: .string)
                        withAnimation(.easeOut(duration: 0.18)) { copiedIP = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            withAnimation(.easeOut(duration: 0.25)) { copiedIP = false }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if copiedIP {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(PulsePalette.download)
                        }
                        Text(
                            copiedIP
                                ? "已复制本机 IP"
                                : (net.localIPAddress.map { "\(net.primaryInterface) · \($0)" } ?? net.primaryInterface)
                        )
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(copiedIP ? PulsePalette.download : .secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                }
                .buttonStyle(SubtlePillButtonStyle())
                .help("点击复制本机 IP 地址")
            }

            HStack(spacing: 10) {
                networkSpeedTile(
                    title: "下载",
                    icon: "arrow.down",
                    color: PulsePalette.download,
                    speed: MetricFormatter.detailedSpeed(net.downloadBytesPerSec),
                    total: MetricFormatter.binaryBytes(net.sessionDownloadedBytes)
                )
                networkSpeedTile(
                    title: "上传",
                    icon: "arrow.up",
                    color: PulsePalette.upload,
                    speed: MetricFormatter.detailedSpeed(net.uploadBytesPerSec),
                    total: MetricFormatter.binaryBytes(net.sessionUploadedBytes)
                )
            }

            DualTelemetryChart(
                downloadValues: monitor.history.downloadSpeed,
                uploadValues: monitor.history.uploadSpeed
            )
            .frame(height: 58)
            .padding(.top, 2)
        }
    }

    private func networkSpeedTile(title: String, icon: String, color: Color, speed: String, total: String) -> some View {
        RecessedGlassWell(cornerRadius: 11) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(colorScheme == .dark ? 0.16 : 0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(color.opacity(0.32), lineWidth: 0.7)
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(color)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 2)
                        Text(total)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    Text(speed)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Tab 2: Sensors & Hardware Inspector

    private var sensorsTab: some View {
        let temp = monitor.snapshot.temperature
        let sys = monitor.snapshot.system

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                GlassCard(padding: 12, accentTint: PulsePalette.cpuBlue) {
                    HStack {
                        Text("硬件与运行状态")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        StatusPill(text: "\(temp.source) · \(temp.sensors.count) 路传感器", color: PulsePalette.cool, showDot: true)
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        infoTile(label: "已持续运行", value: MetricFormatter.uptimeString(sys.uptime))
                        infoTile(
                            label: "平均负载 (1/5/15m)",
                            value: String(format: "%.2f / %.2f / %.2f", sys.loadAverage1m, sys.loadAverage5m, sys.loadAverage15m)
                        )
                        infoTile(label: "物理内存 / Swap", value: "\(String(format: "%.0f GB", Double(monitor.snapshot.memory.totalBytes) / 1_073_741_824.0)) · \(MetricFormatter.binaryBytes(monitor.snapshot.memory.swapUsedBytes))")
                        infoTile(label: "活跃网卡", value: monitor.snapshot.network.activeInterfaces.prefix(4).joined(separator: ", "))
                    }
                }

                GlassCard(padding: 12, accentTint: PulsePalette.thermalColor(temp.cpuCelsius)) {
                    HStack {
                        Text("硬件温区光谱")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        FrostedMetaBadge(text: "20°C — 95°C")
                    }

                    if temp.groups.isEmpty {
                        Text("暂未读取到硬件温度传感器")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(temp.groups) { group in
                                ThermalSpectrumBar(
                                    averageCelsius: group.averageCelsius,
                                    maxCelsius: group.maxCelsius,
                                    label: group.category.rawValue,
                                    sensorCount: group.sensorCount,
                                    unit: settings.temperatureUnit
                                )
                            }
                        }
                    }
                }

                if !temp.sensors.isEmpty {
                    GlassCard(padding: 12) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showRawSensors.toggle()
                            }
                        } label: {
                            HStack {
                                Text("原始传感器明细（温度降序）")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Spacer()
                                Image(systemName: showRawSensors ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showRawSensors {
                            Divider().opacity(0.24)
                            VStack(spacing: 4.5) {
                                ForEach(temp.sensors.sorted { $0.celsius > $1.celsius }) { sensor in
                                    HStack {
                                        Text(sensor.name)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(MetricFormatter.temperature(sensor.celsius, unit: settings.temperatureUnit))
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(PulsePalette.thermalColor(sensor.celsius))
                                    }
                                    .padding(.vertical, 1)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
    }

    private func infoTile(label: String, value: String) -> some View {
        RecessedGlassWell(cornerRadius: 9) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(label)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                Text(value.isEmpty ? "—" : value)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Tab 3: Settings & Live Menu Bar Preview

    private var settingsTab: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                GlassCard(padding: 12) {
                    LiveMenuBarPreview(snapshot: monitor.snapshot, settings: settings)
                }

                GlassCard(padding: 12) {
                    Text("顶部栏显示风格")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Picker("", selection: $settings.statusBarStyle) {
                        ForEach(StatusBarStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)

                    Text(
                        settings.statusBarStyle == .enhanced
                            ? "仪表增强：配备双色渐变微缩负载条、矢量箭头与分级字重。"
                            : "纯净双行：仅保留等宽双行数字，极致节省顶部菜单栏空间。"
                    )
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                }

                GlassCard(padding: 12) {
                    Text("顶部栏常驻指标")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    VStack(spacing: 7.5) {
                        moduleToggleRow(icon: "arrow.up.arrow.down", color: PulsePalette.download, title: "实时网速（上传 / 下载）", isOn: $settings.showNetwork)
                        moduleToggleRow(icon: "cpu", color: PulsePalette.cpuCyan, title: "CPU 占用率", isOn: $settings.showCPU)
                        moduleToggleRow(icon: "thermometer.medium", color: PulsePalette.warning, title: "CPU 核心温度", isOn: $settings.showTemperature)
                        moduleToggleRow(icon: "memorychip", color: PulsePalette.memApp, title: "内存占用率", isOn: $settings.showMemory)
                        moduleToggleRow(icon: "internaldrive", color: PulsePalette.diskEnd, title: "磁盘占用率", isOn: $settings.showDisk)
                    }
                }

                GlassCard(padding: 12) {
                    Text("采样与系统集成")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    HStack {
                        Text("刷新频率")
                            .font(.system(size: 11.5))
                        Spacer()
                        Picker("", selection: $settings.refreshInterval) {
                            ForEach(AppSettings.availableIntervals, id: \.self) { sec in
                                Text("\(Int(sec))s").tag(sec)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 152)
                        .controlSize(.small)
                    }

                    HStack {
                        Text("温度单位")
                            .font(.system(size: 11.5))
                        Spacer()
                        Picker("", selection: $settings.temperatureUnit) {
                            ForEach(TemperatureUnit.allCases) { unit in
                                Text(unit.rawValue).tag(unit)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 112)
                        .controlSize(.small)
                    }

                    Toggle("高温 / 高负载智能着色预警", isOn: $settings.useColorAlerts)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle(
                        "登录 macOS 时自动启动",
                        isOn: Binding(
                            get: { settings.launchAtLogin },
                            set: { settings.setLaunchAtLogin($0) }
                        )
                    )
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    if let err = settings.launchAtLoginError {
                        Text(err)
                            .font(.system(size: 9.5))
                            .foregroundStyle(PulsePalette.warning)
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
        .onAppear {
            settings.refreshLaunchAtLoginState()
        }
    }

    private func moduleToggleRow(icon: String, color: Color, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color.opacity(0.16))
                    .frame(width: 21, height: 21)
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color)
            }
            Text(title)
                .font(.system(size: 11.5))
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    // MARK: - Bottom Micro-Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Text("运行 \(MetricFormatter.uptimeString(monitor.snapshot.system.uptime))")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)

            Text("·")
                .foregroundStyle(.quaternary)

            Text(
                String(
                    format: "负载 %.2f, %.2f, %.2f",
                    monitor.snapshot.system.loadAverage1m,
                    monitor.snapshot.system.loadAverage5m,
                    monitor.snapshot.system.loadAverage15m
                )
            )
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Spacer()

            Button {
                let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } label: {
                HStack(spacing: 3.5) {
                    Text("活动监视器")
                        .font(.system(size: 10, weight: .medium))
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8.5)
                .padding(.vertical, 3.5)
            }
            .buttonStyle(SubtlePillButtonStyle())
            .help("打开 macOS 系统活动监视器")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7.5)
    }

    // MARK: - Small Reusable Rows

    private func compactKeyValueRow(dot: Color, label: String, value: String) -> some View {
        HStack(spacing: 5.5) {
            Circle()
                .fill(dot)
                .frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(1)
        }
    }
}
