import SwiftUI

struct NetworkDoctorTabView: View {
    @ObservedObject var doctor: NetworkDoctorManager
    var lang: ResolvedLanguage = .zh
    @Environment(\.colorScheme) private var colorScheme

    private let gridColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                heroControlCard
                diagnosticMatrixCard
                liveTerminalCard
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
        .onAppear {
            doctor.refreshBackupState()
        }
    }

    // MARK: - 1. Hero Control & Status Card

    private var heroControlCard: some View {
        let stateColor = colorForState(doctor.overallState)

        return GlassCard(padding: 12, accentTint: stateColor) {
            HStack(spacing: 10) {
                // Sculpted Shield-Pulse Emblem
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [stateColor.opacity(0.28), stateColor.opacity(0.08)],
                                center: .center,
                                startRadius: 2,
                                endRadius: 22
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(stateColor.opacity(0.36), lineWidth: 0.8)
                        )
                        .frame(width: 34, height: 34)

                    if doctor.isRunning {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: emblemSymbol(for: doctor.overallState))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(stateColor)
                    }
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(L10n.t("网络诊断", "Network Doctor", lang: lang))
                            .font(.system(size: 12.5, weight: .bold))
                        StatusPill(text: doctor.overallBadgeText, color: stateColor, showDot: true)
                        Spacer(minLength: 2)
                        if doctor.progress > 0 {
                            Text("\(Int(doctor.progress.rounded()))%")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(doctor.statusMessage)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Luminous Gradient Progress Bar
            GeometryReader { geo in
                let frac = min(max(doctor.progress / 100.0, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    if frac > 0 {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: doctor.overallState == .fail
                                        ? [PulsePalette.warning, PulsePalette.critical]
                                        : [PulsePalette.cpuCyan, PulsePalette.download],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, geo.size.width * frac))
                            .shadow(color: stateColor.opacity(0.35), radius: 3)
                            .animation(.easeOut(duration: 0.28), value: frac)
                    }
                }
            }
            .frame(height: 5.5)

            // Primary Action Row
            HStack(spacing: 7) {
                if doctor.isRunning && !doctor.isPrivilegedTask {
                    actionButton(
                        title: L10n.t("停止检测", "Stop", lang: lang),
                        icon: "stop.fill",
                        fillColors: [PulsePalette.critical, Color(red: 0.82, green: 0.20, blue: 0.24)],
                        foreground: .white,
                        isEnabled: true
                    ) {
                        doctor.stopRunningTask()
                    }
                } else {
                    actionButton(
                        title: L10n.t("一键检测", "Diagnose", lang: lang),
                        icon: "stethoscope",
                        fillColors: [PulsePalette.cpuBlue, PulsePalette.cpuCyan],
                        foreground: .white,
                        isEnabled: !doctor.isRunning
                    ) {
                        doctor.startDiagnose()
                    }
                }

                actionButton(
                    title: L10n.t("一键修复", "Repair", lang: lang),
                    icon: "wrench.and.screwdriver.fill",
                    fillColors: [Color(red: 0.06, green: 0.65, blue: 0.45), PulsePalette.download],
                    foreground: .white,
                    isEnabled: !doctor.isRunning,
                    highlighted: doctor.shouldHighlightRepair
                ) {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                        doctor.requestRepair()
                    }
                }

                secondaryActionButton(
                    title: L10n.t("还原", "Restore", lang: lang),
                    icon: "arrow.uturn.backward",
                    tint: doctor.hasBackup ? PulsePalette.warning : .secondary,
                    isEnabled: !doctor.isRunning && doctor.hasBackup
                ) {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                        doctor.requestRestore()
                    }
                }
                .help(doctor.hasBackup ? L10n.t("还原首次一键修复前的原始 DNS 与代理设置", "Restore original DNS & proxy settings from backup", lang: lang) : L10n.t("执行过一键修复后将自动生成备份", "Backup is created automatically before first repair", lang: lang))

                secondaryActionButton(
                    title: L10n.t("测网页", "Test Web", lang: lang),
                    icon: "safari",
                    tint: .secondary,
                    isEnabled: true
                ) {
                    doctor.openTestWebpage()
                }
                .help(L10n.t("在默认浏览器中打开 https://www.baidu.com 验证连通性", "Open browser to test live web connectivity", lang: lang))
            }

            // Inline Liquid Glass Confirmation Banner (never triggers external NSAlert closing popover)
            if let confirmation = doctor.pendingConfirmation {
                inlineConfirmationView(for: confirmation)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func inlineConfirmationView(for confirmation: DoctorConfirmation) -> some View {
        let isRepair = (confirmation == .repair)
        let accent = isRepair ? PulsePalette.download : PulsePalette.warning

        return RecessedGlassWell(cornerRadius: 11, tint: accent) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: isRepair ? "checkmark.shield.fill" : "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(isRepair ? "确认执行「一键安全修复」" : "确认「还原修复前配置」")
                        .font(.system(size: 11, weight: .bold))
                }

                Text(
                    isRepair
                        ? "• 自动保留可用代理与正常内网 DNS，仅修复异常项（遇网页认证自动跳过）\n• 首次修复前自动备份全部活跃服务（支持随时还原）\n• 校对系统时间并离线校验补齐 10 张官方根证书\n• 点击确认后将弹出系统密码框授权"
                        : "• 将读取首次修复前保存的原始备份，严格校验字段后恢复全部服务的 DNS 与代理配置\n• 点击确认后将弹出系统密码框授权"
                )
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Spacer()
                    Button("取消") {
                        withAnimation(.easeOut(duration: 0.18)) {
                            doctor.cancelConfirmation()
                        }
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            if isRepair {
                                doctor.confirmRepair()
                            } else {
                                doctor.confirmRestore()
                            }
                        }
                    } label: {
                        Text(isRepair ? "授权并修复" : "授权并还原")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4.5)
                            .background(accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
        }
    }

    // MARK: - 2. 6-Item Diagnostic Status Matrix (3x2 Recessed Bento Grid)

    private var diagnosticMatrixCard: some View {
        GlassCard(padding: 11) {
            HStack {
                Text(L10n.t("六项核心诊断", "6-Point Diagnostics", lang: lang))
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                FrostedMetaBadge(text: L10n.t("含 10 张离线官方根证书", "10 Offline Root CAs", lang: lang))
            }

            LazyVGrid(columns: gridColumns, spacing: 8) {
                ForEach(doctor.cards) { card in
                    diagnosticMiniTile(card)
                }
            }
        }
    }

    private func diagnosticMiniTile(_ card: DoctorCheckCard) -> some View {
        let tint: Color? = {
            switch card.state {
            case .fail: return PulsePalette.critical
            case .warn: return PulsePalette.warning
            case .ok: return PulsePalette.download
            case .running: return PulsePalette.cpuCyan
            case .idle: return nil
            }
        }()
        let dotColor = colorForState(card.state)

        return RecessedGlassWell(cornerRadius: 10, tint: card.state == .ok ? nil : tint) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: card.icon)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(card.state == .idle ? .secondary : dotColor)
                    Text(card.title)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 4.5) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 5.5, height: 5.5)
                        .shadow(color: card.state == .idle ? .clear : dotColor.opacity(0.65), radius: 2.5)
                    Text(card.label)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(card.state == .fail ? PulsePalette.critical : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 3. Live Obsidian Terminal Log Console

    private var liveTerminalCard: some View {
        GlassCard(padding: 11) {
            HStack(spacing: 5) {
                Text(L10n.t("实时诊断日志", "Live Diagnostic Console", lang: lang))
                    .font(.system(size: 11.5, weight: .semibold))

                if let feedback = doctor.reportFeedback {
                    Text(feedback)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(PulsePalette.download)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    doctor.redactReports.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: doctor.redactReports ? "eye.slash.fill" : "eye.slash")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text(L10n.t("脱敏", "Redact", lang: lang))
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundStyle(doctor.redactReports ? PulsePalette.cpuCyan : .secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 3)
                    .background(
                        doctor.redactReports
                            ? PulsePalette.cpuCyan.opacity(0.16)
                            : Color.primary.opacity(0.05),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                doctor.redactReports
                                    ? PulsePalette.cpuCyan.opacity(0.4)
                                    : Color.primary.opacity(0.08),
                                lineWidth: 0.6
                            )
                    )
                }
                .buttonStyle(.plain)
                .help(L10n.t("开启后复制、导出与归档日志会自动隐藏 Wi-Fi 名称、内网 IP 末段和代理主机名", "Redacts Wi-Fi SSID, LAN IP suffix, and proxy hostnames when copying/exporting", lang: lang))

                microToolbarButton(L10n.t("复制", "Copy", lang: lang), disabled: false) {
                    doctor.copyLogsToClipboard()
                }
                .help(L10n.t("复制日志到剪贴板", "Copy logs to clipboard", lang: lang))

                microToolbarButton(L10n.t("导出", "Export", lang: lang), disabled: doctor.isRunning) {
                    doctor.exportReportWithSavePanel()
                }
                .help(L10n.t("选择位置导出诊断报告（默认下载目录）", "Export diagnostic report", lang: lang))

                microToolbarButton(L10n.t("日志", "Logs", lang: lang), disabled: false) {
                    doctor.revealLogsInFinder()
                }
                .help(L10n.t("在访达中打开 ~/Library/Logs/PulseBar 日志归档目录", "Reveal ~/Library/Logs/PulseBar in Finder", lang: lang))

                microToolbarButton(L10n.t("清空", "Clear", lang: lang), disabled: doctor.isRunning) {
                    doctor.clearLogs()
                }
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 2.5) {
                        ForEach(doctor.logEntries) { entry in
                            Text(entry.text.isEmpty ? " " : entry.text)
                                .font(.system(size: 9.8, weight: .regular, design: .monospaced))
                                .foregroundStyle(logColor(for: entry.kind))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(entry.id)
                        }
                    }
                    .padding(9)
                }
                .frame(height: 158)
                .background(
                    Color(red: 0.05, green: 0.07, blue: 0.11).opacity(colorScheme == .dark ? 0.88 : 0.94),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                )
                .onValueChange(of: doctor.logEntries.count) {
                    if let lastID = doctor.logEntries.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: - Button & Style Helpers

    private func actionButton(
        title: String,
        icon: String,
        fillColors: [Color],
        foreground: Color,
        isEnabled: Bool,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: fillColors, startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        highlighted ? Color.white.opacity(0.65) : Color.white.opacity(0.18),
                        lineWidth: highlighted ? 1.2 : 0.7
                    )
            )
            .shadow(
                color: (fillColors.last ?? PulsePalette.cpuCyan).opacity(highlighted ? 0.52 : 0.24),
                radius: highlighted ? 7 : 4,
                y: 1.5
            )
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private func secondaryActionButton(
        title: String,
        icon: String,
        tint: Color,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 6.5)
            .background(
                colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(tint.opacity(isEnabled ? 0.28 : 0.12), lineWidth: 0.7)
            )
            .opacity(isEnabled ? 1.0 : 0.42)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private func microToolbarButton(_ title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
        }
        .buttonStyle(SubtlePillButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1.0)
    }

    private func colorForState(_ state: DoctorCheckState) -> Color {
        switch state {
        case .idle: return .secondary
        case .running: return PulsePalette.cpuCyan
        case .ok: return PulsePalette.download
        case .warn: return PulsePalette.warning
        case .fail: return PulsePalette.critical
        }
    }

    private func emblemSymbol(for state: DoctorCheckState) -> String {
        switch state {
        case .idle: return "shield.lefthalf.filled"
        case .running: return "waveform.path.ecg"
        case .ok: return "checkmark.shield.fill"
        case .warn: return "exclamationmark.shield.fill"
        case .fail: return "xmark.shield.fill"
        }
    }

    private func logColor(for kind: DoctorLogKind) -> Color {
        switch kind {
        case .ok: return Color(red: 0.32, green: 0.90, blue: 0.56)
        case .warn: return Color(red: 0.99, green: 0.77, blue: 0.28)
        case .fail: return Color(red: 0.98, green: 0.46, blue: 0.48)
        case .info: return Color(red: 0.58, green: 0.80, blue: 0.99)
        case .section: return Color(red: 0.26, green: 0.78, blue: 0.98)
        case .plain: return Color(red: 0.86, green: 0.90, blue: 0.95)
        }
    }
}
