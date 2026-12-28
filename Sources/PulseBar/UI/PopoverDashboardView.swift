import AppKit
import Darwin
import SwiftUI

struct PopoverDashboardView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var doctor: NetworkDoctorManager
    @ObservedObject var cleaner: JunkCleanerManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var updateChecker: UpdateChecker
    @ObservedObject var navigation: PopoverNavigationState
    let onQuit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var tabAnimation

    static let chipBrand: String = {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        if size > 0, sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 {
            var brand = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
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

    private var lang: ResolvedLanguage { settings.resolvedLanguage }

    var body: some View {
        ZStack {
            ambientBackground

            VStack(spacing: 0) {
                headerBar
                Divider().opacity(0.28)

                Group {
                    switch navigation.selectedTab {
                    case .overview:
                        OverviewTabView(
                            monitor: monitor,
                            doctor: doctor,
                            cleaner: cleaner,
                            settings: settings,
                            navigation: navigation
                        )
                    case .cleaner:
                        JunkCleanerTabView(
                            cleaner: cleaner,
                            disk: monitor.snapshot.disk,
                            lang: lang
                        )
                    case .doctor:
                        NetworkDoctorTabView(
                            doctor: doctor,
                            lang: lang
                        )
                    case .sensors:
                        SensorsTabView(
                            monitor: monitor,
                            settings: settings
                        )
                    case .settings:
                        SettingsTabView(
                            monitor: monitor,
                            settings: settings,
                            updateChecker: updateChecker
                        )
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
        let coreSuffix = lang == .en
            ? "\(monitor.snapshot.cpu.coreCount) Cores"
            : "\(monitor.snapshot.cpu.coreCount) 核"

        return HStack(spacing: 8) {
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
                Text("\(Self.chipBrand) · \(coreSuffix)")
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            tabSegmentedControl

            Button(action: onQuit) {
                Image(systemName: "power")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverIconButtonStyle())
            .help(L10n.t("退出 PulseBar", "Quit PulseBar", lang: lang))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var tabSegmentedControl: some View {
        let isDark = colorScheme == .dark
        let trackFill = isDark ? Color.white.opacity(0.045) : Color.black.opacity(0.05)
        let trackStroke = isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.07)

        return HStack(spacing: 1.5) {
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
                Text(tab.localized(lang))
                    .font(.system(size: lang == .en ? 9.4 : 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if let indicatorColor {
                    Circle()
                        .fill(indicatorColor)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .padding(.horizontal, lang == .en ? 6.5 : 7.5)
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
                .frame(width: 28, height: 28)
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
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [PulsePalette.upload, PulsePalette.download, PulsePalette.warning],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            .frame(width: 27, height: 27)
        }
    }

    // MARK: - Bottom Micro-Footer

    private var footerBar: some View {
        let upLabel = L10n.t("运行", "Up", lang: lang)
        let loadLabel = L10n.t("负载", "Load", lang: lang)

        return HStack(spacing: 8) {
            Text("\(upLabel) \(MetricFormatter.uptimeString(monitor.snapshot.system.uptime, lang: lang))")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)

            Text("·")
                .foregroundStyle(.quaternary)

            Text(
                String(
                    format: "%@ %.2f, %.2f, %.2f",
                    loadLabel,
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
                    Text(L10n.t("活动监视器", "Activity Monitor", lang: lang))
                        .font(.system(size: 10, weight: .medium))
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8.5)
                .padding(.vertical, 3.5)
            }
            .buttonStyle(SubtlePillButtonStyle())
            .help(L10n.t("打开 macOS 系统活动监视器", "Open macOS Activity Monitor", lang: lang))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7.5)
    }
}
