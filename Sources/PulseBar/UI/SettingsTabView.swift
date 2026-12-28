import SwiftUI

struct SettingsTabView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var updateChecker: UpdateChecker

    private var lang: ResolvedLanguage { settings.resolvedLanguage }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                GlassCard(padding: 12) {
                    LiveMenuBarPreview(snapshot: monitor.snapshot, settings: settings)
                }

                statusBarStyleCard
                visibleModulesCard
                samplingAndNetworkCard
                aboutAndUpdatesCard
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
        .onAppear {
            settings.refreshLaunchAtLoginState()
        }
    }

    private var statusBarStyleCard: some View {
        GlassCard(padding: 12) {
            Text(L10n.t("顶部栏显示风格", "Menu Bar Style", lang: lang))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            Picker("", selection: $settings.statusBarStyle) {
                ForEach(StatusBarStyle.allCases) { style in
                    Text(style.localized(lang)).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            Text(
                settings.statusBarStyle == .enhanced
                    ? L10n.t("仪表增强：配备双色渐变微缩负载条、矢量箭头与分级字重。", "Enhanced: Dual-tone vertical load bars, vector arrows, and typographic hierarchy.", lang: lang)
                    : L10n.t("纯净双行：仅保留等宽双行数字，极致节省顶部菜单栏空间。", "Minimal: Clean two-line monospaced digits for maximum menu bar space.", lang: lang)
            )
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
        }
    }

    private var visibleModulesCard: some View {
        GlassCard(padding: 12) {
            Text(L10n.t("顶部栏常驻指标", "Menu Bar Metrics", lang: lang))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 7.5) {
                moduleToggleRow(
                    icon: "arrow.up.arrow.down",
                    color: PulsePalette.download,
                    title: L10n.t("实时网速（上传 / 下载）", "Network Speed (Up / Down)", lang: lang),
                    isOn: $settings.showNetwork
                )
                moduleToggleRow(
                    icon: "cpu",
                    color: PulsePalette.cpuCyan,
                    title: L10n.t("CPU 占用率", "CPU Usage", lang: lang),
                    isOn: $settings.showCPU
                )
                moduleToggleRow(
                    icon: "thermometer.medium",
                    color: PulsePalette.warning,
                    title: L10n.t("CPU 核心温度", "CPU Temperature", lang: lang),
                    isOn: $settings.showTemperature
                )
                moduleToggleRow(
                    icon: "memorychip",
                    color: PulsePalette.memApp,
                    title: L10n.t("内存占用率", "Memory Usage", lang: lang),
                    isOn: $settings.showMemory
                )
                moduleToggleRow(
                    icon: "internaldrive",
                    color: PulsePalette.diskEnd,
                    title: L10n.t("磁盘占用率", "Disk Usage", lang: lang),
                    isOn: $settings.showDisk
                )
                if monitor.snapshot.battery.isPresent {
                    moduleToggleRow(
                        icon: "battery.75",
                        color: PulsePalette.cool,
                        title: L10n.t("电池电量与实时功率", "Battery & Power Wattage", lang: lang),
                        isOn: $settings.showBattery
                    )
                }
            }
        }
    }

    private var samplingAndNetworkCard: some View {
        GlassCard(padding: 12) {
            Text(L10n.t("采样、网络与系统集成", "Sampling, Network & System", lang: lang))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack {
                Text(L10n.t("界面语言", "Language", lang: lang))
                    .font(.system(size: 11.5))
                Spacer()
                Picker("", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { item in
                        Text(item.displayName(lang)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 176)
                .controlSize(.small)
            }

            HStack {
                Text(L10n.t("刷新频率", "Refresh Rate", lang: lang))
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
                Text(L10n.t("温度单位", "Temperature", lang: lang))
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

            HStack {
                Text(L10n.t("网速单位", "Speed Unit", lang: lang))
                    .font(.system(size: 11.5))
                Spacer()
                Picker("", selection: $settings.networkSpeedUnit) {
                    ForEach(NetworkSpeedUnit.allCases) { unit in
                        Text(unit.rawValue).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
                .controlSize(.small)
            }

            HStack {
                Text(L10n.t("网速统计范围", "Network Scope", lang: lang))
                    .font(.system(size: 11.5))
                Spacer()
                Picker("", selection: $settings.networkScope) {
                    Text(L10n.t("全部物理网卡", "All NICs", lang: lang)).tag(NetworkScopeMode.allPhysical)
                    Text(L10n.t("仅主路由网卡", "Primary Only", lang: lang)).tag(NetworkScopeMode.primaryOnly)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 176)
                .controlSize(.small)
            }

            Toggle(L10n.t("高温 / 高负载智能着色预警", "Smart Thermal & Load Color Alerts", lang: lang), isOn: $settings.useColorAlerts)
                .font(.system(size: 11.5))
                .toggleStyle(.switch)
                .controlSize(.small)

            Toggle(
                L10n.t("登录 macOS 时自动启动", "Launch at Login", lang: lang),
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

    private var aboutAndUpdatesCard: some View {
        GlassCard(padding: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("PulseBar v\(AppSettings.currentAppVersion)")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        FrostedMetaBadge(text: "macOS 13+")
                    }
                    updateStatusSubtitle
                }

                Spacer(minLength: 4)

                switch updateChecker.status {
                case .checking:
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                case .updateAvailable(_, let url):
                    Button {
                        updateChecker.openReleasePage(url)
                    } label: {
                        Text(L10n.t("前往下载", "Download", lang: lang))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(PulsePalette.download, in: Capsule())
                    }
                    .buttonStyle(.plain)
                default:
                    Button {
                        updateChecker.checkForUpdates(lang: lang)
                    } label: {
                        Text(L10n.t("检查更新", "Check Updates", lang: lang))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusSubtitle: some View {
        switch updateChecker.status {
        case .idle:
            Text(L10n.t("零后台联网 · 仅手动点击时查询 GitHub Releases", "Zero background telemetry · On-demand GitHub check", lang: lang))
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        case .checking:
            Text(L10n.t("正在查询最新版本...", "Checking latest release...", lang: lang))
                .font(.system(size: 9))
                .foregroundStyle(PulsePalette.cpuCyan)
        case .upToDate(let v):
            Text(L10n.t("已是最新版本 (v\(v))", "Up to date (v\(v))", lang: lang))
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(PulsePalette.download)
        case .updateAvailable(let latest, _):
            Text(L10n.t("发现新版本 v\(latest)！", "New version v\(latest) available!", lang: lang))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(PulsePalette.download)
        case .failed(let msg):
            Text(msg)
                .font(.system(size: 9))
                .foregroundStyle(PulsePalette.warning)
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
}
