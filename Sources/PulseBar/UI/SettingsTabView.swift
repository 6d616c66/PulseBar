import SwiftUI

struct SettingsTabView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var updateChecker: UpdateChecker

    @Environment(\.colorScheme) private var colorScheme
    @State private var customizationSubTab: Int = 0 // 0 = Typography, 1 = Colors

    private var lang: ResolvedLanguage { settings.resolvedLanguage }

    var body: some View {
        VStack(spacing: 0) {
            // Sticky Live Menu Bar Preview so tweaks update right before your eyes while scrolling
            GlassCard(padding: 11) {
                LiveMenuBarPreview(snapshot: monitor.snapshot, settings: settings)
            }
            .padding(.horizontal, 13)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Divider().opacity(0.22)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    statusBarStyleCard
                    typographyAndColorsCard
                    visibleModulesCard
                    samplingAndNetworkCard
                    aboutAndUpdatesCard
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
            }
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

    // MARK: - Custom Menu Bar Typography & Colors (Liquid Glass Bento Card)

    private var typographyAndColorsCard: some View {
        GlassCard(padding: 12, accentTint: PulsePalette.cpuCyan) {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PulsePalette.cpuCyan)
                Text(L10n.t("字体、字号与颜色自定义", "Typography & Color Studio", lang: lang))
                    .font(.system(size: 11.5, weight: .semibold))

                Spacer(minLength: 4)

                if settings.isMenuBarAppearanceCustomized {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            settings.resetMenuBarAppearance()
                        }
                    } label: {
                        Text(L10n.t("恢复默认", "Reset", lang: lang))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(PulsePalette.warning)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 2.5)
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                }
            }

            // Quick 1-Tap Visual Presets
            HStack(spacing: 5.5) {
                ForEach(MenuBarVisualPreset.allCases) { preset in
                    presetPill(preset)
                }
            }

            // Compact Sub-Tab Switcher: Typography vs Per-Element Colors
            HStack(spacing: 3) {
                subTabButton(title: L10n.t("字体与字号", "Fonts & Sizes", lang: lang), icon: "textformat.size", tag: 0)
                subTabButton(title: L10n.t("独立配色", "Custom Colors", lang: lang), icon: "paintpalette", tag: 1)
            }
            .padding(2.5)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            if customizationSubTab == 0 {
                typographySubTabContent
            } else {
                colorsSubTabContent
            }
        }
    }

    private func presetPill(_ preset: MenuBarVisualPreset) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) {
                settings.applyMenuBarPreset(preset)
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(MenuBarColorHex.swiftUIColor(from: preset.accentSwatchHex))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: MenuBarColorHex.swiftUIColor(from: preset.accentSwatchHex).opacity(0.6), radius: 2)
                Text(preset.localized(lang))
                    .font(.system(size: 9.2, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(SubtlePillButtonStyle())
    }

    private func subTabButton(title: String, icon: String, tag: Int) -> some View {
        let selected = customizationSubTab == tag
        let fill = colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.95)

        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                customizationSubTab = tag
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
            }
            .foregroundStyle(selected ? .primary : .secondary)
            .padding(.vertical, 4.5)
            .frame(maxWidth: .infinity)
            .background(selected ? fill : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var typographySubTabContent: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L10n.t("字体风格", "Font Family", lang: lang))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.menuBarFontDesign) {
                    ForEach(MenuBarFontDesign.allCases) { design in
                        Text(design.localized(lang)).tag(design)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 172)
                .controlSize(.small)
            }

            typographyControlGroup(
                title: L10n.t("数值", "Numbers", lang: lang),
                sample: "24",
                size: $settings.menuBarNumberFontSize,
                range: 8.0...11.5,
                weight: $settings.menuBarNumberFontWeight
            )

            typographyControlGroup(
                title: L10n.t("标签", "Labels", lang: lang),
                sample: "CPU",
                size: $settings.menuBarLabelFontSize,
                range: 6.5...9.5,
                weight: $settings.menuBarLabelFontWeight
            )

            typographyControlGroup(
                title: L10n.t("单位", "Units", lang: lang),
                sample: "% / M",
                size: $settings.menuBarUnitFontSize,
                range: 6.5...9.5,
                weight: $settings.menuBarUnitFontWeight
            )

            RecessedGlassWell(cornerRadius: 9) {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Text(L10n.t("标签透明度", "Label Opacity", lang: lang))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Slider(value: $settings.menuBarLabelOpacity, in: 0.40...1.0, step: 0.05)
                            .frame(width: 132)
                            .controlSize(.mini)
                        Text("\(Int((settings.menuBarLabelOpacity * 100).rounded()))%")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PulsePalette.cpuCyan)
                            .frame(width: 34, alignment: .trailing)
                    }

                    HStack(spacing: 8) {
                        Text(L10n.t("列间距", "Column Gap", lang: lang))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Slider(value: $settings.menuBarColumnSpacing, in: 5...14, step: 1)
                            .frame(width: 132)
                            .controlSize(.mini)
                        Text("\(Int(settings.menuBarColumnSpacing))pt")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PulsePalette.cpuCyan)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
            }
        }
    }

    private var colorsSubTabContent: some View {
        VStack(spacing: 6.5) {
            HStack {
                Text(L10n.t("关闭开关即自动适配壁纸明暗，点击圆点或取色盘即可自选", "Off = auto wallpaper contrast · Tap swatch or wheel to override", lang: lang))
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                Spacer()
            }

            customColorRow(
                title: L10n.t("数字主色", "Numbers", lang: lang),
                isEnabled: $settings.useCustomNumberColor,
                hex: $settings.customNumberColorHex,
                swatches: ["#FFFFFF", "#E2F1FF", "#61E6FF", "#57F094", "#FFD147", "#111827"]
            )
            customColorRow(
                title: L10n.t("标签颜色", "Labels", lang: lang),
                isEnabled: $settings.useCustomLabelColor,
                hex: $settings.customLabelColorHex,
                swatches: ["#D6E4FF", "#FFFFFF", "#94A3B8", "#61E6FF", "#C4B5FD", "#334155"]
            )
            customColorRow(
                title: L10n.t("上传 / 青色", "Upload / Cyan", lang: lang),
                isEnabled: $settings.useCustomUploadColor,
                hex: $settings.customUploadColorHex,
                swatches: ["#61E6FF", "#38BDF8", "#818CF8", "#FFFFFF"]
            )
            customColorRow(
                title: L10n.t("下载 / 绿色", "Download / Green", lang: lang),
                isEnabled: $settings.useCustomDownloadColor,
                hex: $settings.customDownloadColorHex,
                swatches: ["#57F094", "#34D399", "#A3E635", "#FFFFFF"]
            )
            customColorRow(
                title: L10n.t("偏高预警色", "Warning", lang: lang),
                isEnabled: $settings.useCustomWarningColor,
                hex: $settings.customWarningColorHex,
                swatches: ["#FFD147", "#FB923C", "#FACC15", "#F472B6"]
            )
            customColorRow(
                title: L10n.t("严重预警色", "Critical", lang: lang),
                isEnabled: $settings.useCustomCriticalColor,
                hex: $settings.customCriticalColorHex,
                swatches: ["#FF7070", "#F87171", "#FB7185", "#EF4444"]
            )
        }
    }

    private func typographyControlGroup(
        title: String,
        sample: String,
        size: Binding<Double>,
        range: ClosedRange<Double>,
        weight: Binding<MenuBarFontWeight>
    ) -> some View {
        RecessedGlassWell(cornerRadius: 9) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                    FrostedMetaBadge(text: sample)
                    Spacer()

                    // Custom Glass - / Size / + Pill
                    HStack(spacing: 2) {
                        Button {
                            size.wrappedValue = max(range.lowerBound, ((size.wrappedValue - 0.5) * 10).rounded() / 10)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 8.5, weight: .bold))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(size.wrappedValue <= range.lowerBound + 0.01)
                        .opacity(size.wrappedValue <= range.lowerBound + 0.01 ? 0.35 : 0.9)

                        Text(String(format: "%.1fpt", size.wrappedValue))
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PulsePalette.cpuCyan)
                            .frame(width: 36, alignment: .center)

                        Button {
                            size.wrappedValue = min(range.upperBound, ((size.wrappedValue + 0.5) * 10).rounded() / 10)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 8.5, weight: .bold))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(size.wrappedValue >= range.upperBound - 0.01)
                        .opacity(size.wrappedValue >= range.upperBound - 0.01 ? 0.35 : 0.9)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.05), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.6))
                }

                Picker("", selection: weight) {
                    ForEach(MenuBarFontWeight.allCases) { w in
                        Text(w.localized(lang)).tag(w)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
        }
    }

    private func customColorRow(
        title: String,
        isEnabled: Binding<Bool>,
        hex: Binding<String>,
        swatches: [String]
    ) -> some View {
        let colorBinding = Binding<Color>(
            get: { MenuBarColorHex.swiftUIColor(from: hex.wrappedValue) },
            set: { newColor in
                hex.wrappedValue = MenuBarColorHex.hexString(from: newColor, fallback: hex.wrappedValue)
                if !isEnabled.wrappedValue {
                    isEnabled.wrappedValue = true
                }
            }
        )

        return RecessedGlassWell(cornerRadius: 8.5) {
            HStack(spacing: 6) {
                Toggle(isOn: isEnabled) {
                    Text(title)
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(isEnabled.wrappedValue ? .primary : .secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                Spacer(minLength: 4)

                HStack(spacing: 4.5) {
                    ForEach(swatches, id: \.self) { swatchHex in
                        let isActive = isEnabled.wrappedValue && hex.wrappedValue.uppercased() == swatchHex.uppercased()
                        let swatchColor = MenuBarColorHex.swiftUIColor(from: swatchHex)
                        Button {
                            hex.wrappedValue = swatchHex
                            isEnabled.wrappedValue = true
                        } label: {
                            Circle()
                                .fill(swatchColor)
                                .frame(width: 12, height: 12)
                                .shadow(color: isActive ? swatchColor.opacity(0.65) : .clear, radius: 3)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            isActive ? Color.white : Color.primary.opacity(0.25),
                                            lineWidth: isActive ? 1.5 : 0.7
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .help(swatchHex)
                    }

                    ColorPicker("", selection: colorBinding, supportsOpacity: false)
                        .labelsHidden()
                        .scaleEffect(0.82)
                        .frame(width: 24, height: 18)
                }
                .opacity(isEnabled.wrappedValue ? 1.0 : 0.55)
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5.5)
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
