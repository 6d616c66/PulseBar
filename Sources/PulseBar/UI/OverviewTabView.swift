import AppKit
import SwiftUI

struct OverviewTabView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var doctor: NetworkDoctorManager
    @ObservedObject var cleaner: JunkCleanerManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var navigation: PopoverNavigationState

    @Environment(\.colorScheme) private var colorScheme
    @State private var copiedIP = false
    @State private var processSortByMemory = false
    @State private var confirmingTerminatePID: Int32? = nil
    @State private var terminateFeedback: String? = nil

    private var lang: ResolvedLanguage { settings.resolvedLanguage }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                cpuThermalHeroCard
                HStack(alignment: .top, spacing: 10) {
                    memoryBentoCard
                    diskBentoCard
                }
                networkHeroCard
                topProcessesCard
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
    }

    // MARK: - 1. CPU & Thermal Hero

    private var cpuThermalHeroCard: some View {
        let cpu = monitor.snapshot.cpu
        let temp = monitor.snapshot.temperature
        let cpuColor = PulsePalette.cpuColor(cpu.totalUsage)
        let tempColor = PulsePalette.thermalColor(temp.cpuCelsius)
        let coreText = lang == .en ? "\(cpu.coreCount) Cores" : "\(cpu.coreCount) 核心"

        return GlassCard(padding: 13, accentTint: cpuColor) {
            HStack {
                Text(L10n.t("CPU 与核心温度", "CPU & Thermal", lang: lang))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                FrostedMetaBadge(text: "\(coreText) · \(temp.source)")
            }

            HStack(alignment: .center, spacing: 12) {
                RingGaugeView(
                    progress: cpu.totalUsage / 100.0,
                    valueText: "\(Int(cpu.totalUsage.rounded()))%",
                    subtitle: "CPU",
                    arcColors: PulsePalette.cpuArcColors(cpu.totalUsage),
                    size: 80,
                    lineWidth: 6.4
                )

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
                        Text("\(L10n.t("用户", "Usr", lang: lang)) \(Int(cpu.userUsage.rounded()))%")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("\(L10n.t("系统", "Sys", lang: lang)) \(Int(cpu.systemUsage.rounded()))%")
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

                RecessedGlassWell(cornerRadius: 12, tint: PulsePalette.warning) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.t("核心温度", "Core Temp", lang: lang))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        Text(MetricFormatter.temperature(temp.cpuCelsius, unit: settings.temperatureUnit))
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle((temp.cpuCelsius ?? 0) >= 72 ? tempColor : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        if let peak = temp.cpuMaxCelsius {
                            Text("\(L10n.t("峰值", "Peak", lang: lang)) \(MetricFormatter.temperature(peak, unit: settings.temperatureUnit))")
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

    // MARK: - 2. Memory Bento Card

    private var memoryBentoCard: some View {
        let mem = monitor.snapshot.memory
        let total = max(Double(mem.totalBytes), 1)
        let appFrac = Double(mem.appBytes) / total
        let wiredFrac = Double(mem.wiredBytes) / total
        let compFrac = Double(mem.compressedBytes) / total
        let pressureColor = PulsePalette.pressureColor(mem.pressureLevel)

        return GlassCard(padding: 12, accentTint: PulsePalette.memApp) {
            HStack {
                Text(L10n.t("内存", "Memory", lang: lang))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                StatusPill(text: mem.pressureLevel.localized(lang), color: pressureColor)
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
                compactKeyValueRow(dot: PulsePalette.memWired, label: L10n.t("联动", "Wired", lang: lang), value: MetricFormatter.binaryBytes(mem.wiredBytes))
                compactKeyValueRow(dot: PulsePalette.memCompressed, label: L10n.t("压缩", "Compressed", lang: lang), value: MetricFormatter.binaryBytes(mem.compressedBytes))
            }
            .padding(.top, 2)
        }
    }

    // MARK: - 3. Disk Bento Card

    private var diskBentoCard: some View {
        let disk = monitor.snapshot.disk
        let pct = min(max(disk.usagePercent / 100.0, 0), 1)
        let accent = PulsePalette.diskColor(disk.usagePercent)

        return GlassCard(padding: 12, accentTint: accent) {
            HStack(spacing: 5) {
                Text(L10n.t("磁盘", "Disk", lang: lang))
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
                        Text(L10n.t("清理", "Clean", lang: lang))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(PulsePalette.diskEnd)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                }
                .buttonStyle(SubtlePillButtonStyle())
                .help(L10n.t("一键扫描与清理系统及开发缓存", "Scan and clean developer & system caches", lang: lang))

                FrostedMetaBadge(text: "\(L10n.t("余", "Free", lang: lang)) \(MetricFormatter.decimalBytes(disk.availableBytes))")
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
                    label: L10n.t("读取", "Read", lang: lang),
                    value: MetricFormatter.detailedSpeed(disk.readBytesPerSec)
                )
                compactKeyValueRow(
                    dot: PulsePalette.warning.opacity(disk.writeBytesPerSec > 10_240 ? 1 : 0.45),
                    label: L10n.t("写入", "Write", lang: lang),
                    value: MetricFormatter.detailedSpeed(disk.writeBytesPerSec)
                )
                compactKeyValueRow(
                    dot: Color.secondary.opacity(0.45),
                    label: L10n.t("卷标", "Volume", lang: lang),
                    value: disk.volumeName
                )
            }
            .padding(.top, 2)
        }
    }

    // MARK: - 4. Network Hero Card

    private var networkHeroCard: some View {
        let net = monitor.snapshot.network
        let speedUnit = settings.networkSpeedUnit

        return GlassCard(padding: 13, accentTint: PulsePalette.download) {
            HStack(spacing: 6) {
                Text(L10n.t("实时网络", "Live Network", lang: lang))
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
                        Text(L10n.t("网络体检", "Doctor", lang: lang))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(PulsePalette.cpuCyan)
                    }
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                }
                .buttonStyle(SubtlePillButtonStyle())
                .help(L10n.t("进入「网络诊断」一键检测并修复网络、DNS、代理与根证书", "Open Network Doctor to diagnose and repair DNS, proxy & TLS", lang: lang))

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
                                ? L10n.t("已复制本机 IP", "Copied IP", lang: lang)
                                : (net.localIPAddress.map { "\(net.primaryInterface) · \($0)" } ?? net.primaryInterface)
                        )
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(copiedIP ? PulsePalette.download : .secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                }
                .buttonStyle(SubtlePillButtonStyle())
                .help(L10n.t("点击复制本机 IP 地址", "Click to copy local IP address", lang: lang))
            }

            HStack(spacing: 10) {
                networkSpeedTile(
                    title: L10n.t("下载", "Down", lang: lang),
                    icon: "arrow.down",
                    color: PulsePalette.download,
                    speed: MetricFormatter.detailedSpeed(net.downloadBytesPerSec, unit: speedUnit),
                    total: MetricFormatter.binaryBytes(net.sessionDownloadedBytes)
                )
                networkSpeedTile(
                    title: L10n.t("上传", "Up", lang: lang),
                    icon: "arrow.up",
                    color: PulsePalette.upload,
                    speed: MetricFormatter.detailedSpeed(net.uploadBytesPerSec, unit: speedUnit),
                    total: MetricFormatter.binaryBytes(net.sessionUploadedBytes)
                )
            }

            DualTelemetryChart(
                downloadValues: monitor.history.downloadSpeed,
                uploadValues: monitor.history.uploadSpeed,
                speedUnit: speedUnit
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

    // MARK: - 5. Top 5 Process Monitor Card

    private var topProcessesCard: some View {
        let entries = processSortByMemory
            ? monitor.snapshot.processes.topByMemory
            : monitor.snapshot.processes.topByCPU

        return GlassCard(padding: 12, accentTint: processSortByMemory ? PulsePalette.memApp : PulsePalette.cpuCyan) {
            HStack(spacing: 6) {
                Text(L10n.t("Top 5 进程", "Top 5 Processes", lang: lang))
                    .font(.system(size: 12, weight: .semibold))

                if let feedback = terminateFeedback {
                    Text(feedback)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(PulsePalette.download)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 2) {
                    processModeChip(title: "CPU", selected: !processSortByMemory) {
                        processSortByMemory = false
                    }
                    processModeChip(title: L10n.t("内存", "RAM", lang: lang), selected: processSortByMemory) {
                        processSortByMemory = true
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.05), in: Capsule())
            }

            if entries.isEmpty {
                Text(L10n.t("正在采样进程占用...", "Sampling active processes...", lang: lang))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 5) {
                    ForEach(entries) { entry in
                        processRow(entry)
                    }
                }
            }
        }
    }

    private func processModeChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let activeFill = colorScheme == .dark ? Color.white.opacity(0.15) : Color.white.opacity(0.92)
        return Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(selected ? activeFill : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func processRow(_ entry: ProcessUsageEntry) -> some View {
        let isConfirming = confirmingTerminatePID == entry.pid
        let isProtected = entry.pid <= 100 || entry.pid == getpid()
        let cpuText = String(format: "%.1f%%", entry.cpuPercent)
        let memText = MetricFormatter.binaryBytes(entry.memoryBytes)
        let cpuHot = entry.cpuPercent >= 50.0

        return RecessedGlassWell(cornerRadius: 8) {
            HStack(spacing: 7) {
                Text(entry.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text("PID \(entry.pid)")
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(.tertiary)

                Spacer(minLength: 4)

                Text(cpuText)
                    .font(.system(size: 10, weight: processSortByMemory ? .regular : .semibold, design: .monospaced))
                    .foregroundStyle(cpuHot ? PulsePalette.warning : (processSortByMemory ? .secondary : .primary))
                    .frame(width: 44, alignment: .trailing)

                Text(memText)
                    .font(.system(size: 10, weight: processSortByMemory ? .semibold : .regular, design: .monospaced))
                    .foregroundStyle(processSortByMemory ? .primary : .secondary)
                    .frame(width: 56, alignment: .trailing)

                if !isProtected {
                    if isConfirming {
                        Button {
                            confirmingTerminatePID = nil
                            let ok = monitor.terminateProcess(pid: entry.pid)
                            terminateFeedback = ok
                                ? L10n.t("已发送终止信号给 \(entry.name)", "Sent SIGTERM to \(entry.name)", lang: lang)
                                : L10n.t("无权限结束 \(entry.name)", "Permission denied for \(entry.name)", lang: lang)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                terminateFeedback = nil
                            }
                        } label: {
                            Text(L10n.t("结束?", "End?", lang: lang))
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(PulsePalette.critical, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                confirmingTerminatePID = entry.pid
                            }
                            let pidToReset = entry.pid
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                if confirmingTerminatePID == pidToReset {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        confirmingTerminatePID = nil
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                        .help(L10n.t("安全结束进程（发送 SIGTERM）", "Terminate process gracefully (SIGTERM)", lang: lang))
                    }
                }
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5.5)
        }
    }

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
