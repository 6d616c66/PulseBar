import SwiftUI

struct JunkCleanerTabView: View {
    @ObservedObject var cleaner: JunkCleanerManager
    let disk: DiskMetrics
    @Environment(\.colorScheme) private var colorScheme

    @State private var expandedCategoryIDs: Set<JunkCategoryID> = []

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                heroControlCard
                categoriesListCard
                safetyNoteStrip
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
    }

    // MARK: - 1. Hero Storage & Scan/Clean Card

    private var heroControlCard: some View {
        let accent = heroAccentColor

        return GlassCard(padding: 12, accentTint: accent) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [accent.opacity(0.30), accent.opacity(0.08)],
                                center: .center,
                                startRadius: 2,
                                endRadius: 24
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(accent.opacity(0.38), lineWidth: 0.8)
                        )
                        .frame(width: 40, height: 40)

                    if cleaner.isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: heroIcon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text("开发与系统清理")
                            .font(.system(size: 12.5, weight: .bold))
                        StatusPill(text: phaseBadgeText, color: accent, showDot: true)
                        Spacer(minLength: 2)
                        FrostedMetaBadge(text: "磁盘余 \(MetricFormatter.decimalBytes(disk.availableBytes))")
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(heroSizeReadout)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(cleaner.phase == .cleaned ? PulsePalette.download : .primary)

                        Text(heroSizeCaption)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4.5) {
                HStack {
                    Text(cleaner.statusMessage)
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if cleaner.isBusy {
                        Text("\(Int(cleaner.progress.rounded()))%")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

                if cleaner.isBusy || cleaner.progress > 0 {
                    GeometryReader { geo in
                        let frac = min(max(cleaner.progress / 100.0, 0), 1)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: cleaner.phase == .cleaned
                                            ? [PulsePalette.download, PulsePalette.cpuCyan]
                                            : [PulsePalette.diskStart, PulsePalette.cpuCyan],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(8, geo.size.width * frac))
                                .animation(.easeOut(duration: 0.25), value: frac)
                        }
                    }
                    .frame(height: 5)
                }
            }

            HStack(spacing: 7) {
                if cleaner.phase == .scanning {
                    primaryActionButton(
                        title: "停止扫描",
                        icon: "stop.fill",
                        colors: [PulsePalette.critical, Color(red: 0.82, green: 0.20, blue: 0.24)],
                        enabled: true
                    ) {
                        cleaner.cancelActiveTask()
                    }
                } else {
                    primaryActionButton(
                        title: cleaner.phase == .idle ? "一键查询" : "重新扫描",
                        icon: "magnifyingglass",
                        colors: [PulsePalette.diskStart, PulsePalette.cpuBlue],
                        enabled: !cleaner.isBusy
                    ) {
                        cleaner.startScan()
                    }
                }

                let canClean = !cleaner.isBusy && cleaner.selectedBytes > 0
                let cleanTitle = cleaner.selectedBytes > 0
                    ? "一键清理 (\(MetricFormatter.decimalBytes(cleaner.selectedBytes)))"
                    : "一键清理"

                primaryActionButton(
                    title: cleanTitle,
                    icon: "sparkles",
                    colors: [Color(red: 0.06, green: 0.66, blue: 0.46), PulsePalette.download],
                    enabled: canClean,
                    highlighted: canClean && cleaner.phase == .scanned
                ) {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                        cleaner.requestClean()
                    }
                }

                let allSelected = cleaner.allSafeSelected(in: cleaner.selectedGroupFilter)
                Button {
                    cleaner.toggleSelectAllSafe(in: cleaner.selectedGroupFilter)
                } label: {
                    Text(allSelected ? "全不选" : "全选")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6.5)
                        .background(
                            colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.7)
                        )
                }
                .buttonStyle(.plain)
                .disabled(cleaner.isBusy || cleaner.totalFoundBytes == 0)
                .opacity(cleaner.isBusy || cleaner.totalFoundBytes == 0 ? 0.42 : 1.0)
            }

            if cleaner.showCleanConfirmation {
                cleanConfirmationBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var cleanConfirmationBanner: some View {
        let hasWarning = cleaner.hasSelectedTrash || cleaner.hasSelectedDeviceSupport
        let accent = hasWarning ? PulsePalette.warning : PulsePalette.download
        let selectedNames = cleaner.selectedCategories.map(\.title).joined(separator: "、")

        var extraNotes: [String] = []
        if cleaner.hasSelectedDeviceSupport {
            extraNotes.append("• 已勾选「Xcode 真机调试符号」：重连真机时 Xcode 会自动重新提取")
        }
        if cleaner.hasSelectedTrash {
            extraNotes.append("• 已勾选「废纸篓」：清空后废纸篓内文件不可恢复")
        }
        if extraNotes.isEmpty {
            extraNotes.append("• 仅清理可重建缓存与日志，不触碰代码仓库、个人文档与账号登录态")
        }

        return RecessedGlassWell(cornerRadius: 11, tint: accent) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: hasWarning ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("确认一键清理 \(MetricFormatter.decimalBytes(cleaner.selectedBytes))？")
                        .font(.system(size: 11, weight: .bold))
                }

                Text(
                    "• 清理范围：\(selectedNames)（约 \(cleaner.selectedItemCount) 项）\n"
                    + "• 运行中应用正在占用的缓存文件会自动安全跳过\n"
                    + extraNotes.joined(separator: "\n")
                )
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Spacer()
                    Button("取消") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            cleaner.cancelCleanConfirmation()
                        }
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            cleaner.confirmClean()
                        }
                    } label: {
                        Text("确认清理")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4.5)
                            .background(accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
        }
    }

    // MARK: - 2. Developer Role Filter Strip & Category Checklist

    private var categoriesListCard: some View {
        let visibleCategories = cleaner.filteredCategories(for: cleaner.selectedGroupFilter)

        return GlassCard(padding: 11) {
            HStack {
                Text("分类明细")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                if let dur = cleaner.lastScanDuration {
                    FrostedMetaBadge(text: String(format: "%.1fs · 展开可单删大目录", dur))
                } else {
                    FrostedMetaBadge(text: "按技术栈筛选 · 展开支持单删")
                }
            }

            // Developer Ecosystem Filter Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(JunkCategoryGroup.allCases) { group in
                        roleFilterChip(group)
                    }
                }
                .padding(.vertical, 1)
            }

            VStack(spacing: 7) {
                ForEach(visibleCategories) { category in
                    categoryRow(category)
                }
            }
        }
    }

    private func roleFilterChip(_ group: JunkCategoryGroup) -> some View {
        let isSelected = cleaner.selectedGroupFilter == group
        let bytes = cleaner.groupBytes(for: group)
        let showSize = cleaner.phase != .idle && bytes >= 1_000_000 && group != .all

        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                cleaner.selectedGroupFilter = group
            }
        } label: {
            HStack(spacing: 3.5) {
                Text(group.rawValue)
                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium))
                if showSize {
                    Text(MetricFormatter.decimalBytes(bytes))
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? PulsePalette.cpuCyan : .secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .foregroundStyle(isSelected ? .primary : .secondary)
            .background(
                isSelected
                    ? (colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.92))
                    : Color.primary.opacity(0.045),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected
                            ? PulsePalette.cpuCyan.opacity(0.45)
                            : Color.primary.opacity(0.08),
                        lineWidth: 0.65
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func categoryRow(_ category: JunkCategoryResult) -> some View {
        let isExpanded = expandedCategoryIDs.contains(category.id)
        let hasItems = !category.topItems.isEmpty
        let tintColor = categoryColor(category.id)
        let rowTint: Color? = (category.isCaution && category.isSelected && category.sizeBytes > 0)
            ? PulsePalette.warning
            : nil

        return RecessedGlassWell(cornerRadius: 10, tint: rowTint) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button {
                        cleaner.toggleCategory(category.id)
                    } label: {
                        Image(systemName: category.isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(category.isSelected ? tintColor : .secondary.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                    .disabled(cleaner.isBusy)

                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(tintColor.opacity(0.16))
                            .frame(width: 24, height: 24)
                        Image(systemName: category.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(tintColor)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4.5) {
                            Text(category.title)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)

                            if let tag = category.cautionTag {
                                Text(tag)
                                    .font(.system(size: 8, weight: .semibold))
                                    .foregroundStyle(PulsePalette.warning)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(PulsePalette.warning.opacity(0.14), in: Capsule())
                            }

                            if let warning = category.accessWarning {
                                Text(warning)
                                    .font(.system(size: 8, weight: .medium))
                                    .foregroundStyle(PulsePalette.warning)
                                    .lineLimit(1)
                            }
                        }

                        Text(categorySubtitle(category))
                            .font(.system(size: 9, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        Text(category.sizeBytes > 0 ? MetricFormatter.decimalBytes(category.sizeBytes) : (cleaner.phase == .idle ? "—" : "0 B"))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(category.sizeBytes > 0 ? .primary : .tertiary)

                        if hasItems {
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                        }
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7.5)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard hasItems else { return }
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isExpanded {
                            expandedCategoryIDs.remove(category.id)
                        } else {
                            expandedCategoryIDs.insert(category.id)
                        }
                    }
                }

                if isExpanded && hasItems {
                    Divider().opacity(0.22).padding(.horizontal, 9)
                    VStack(spacing: 4.5) {
                        ForEach(category.topItems) { item in
                            subItemRow(item, in: category.id)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                }
            }
        }
        .opacity(cleaner.phase != .idle && category.sizeBytes == 0 ? 0.58 : 1.0)
    }

    private func subItemRow(_ item: JunkSubItem, in categoryID: JunkCategoryID) -> some View {
        let isDeletingThis = cleaner.busySingleItemPath == item.path

        return HStack(spacing: 6) {
            Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)

            Text(item.name)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            Text(MetricFormatter.decimalBytes(item.sizeBytes))
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)

            Button {
                cleaner.revealPathInFinder(item.path)
            } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help("在访达中查看")

            if isDeletingThis {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                    .frame(width: 14, height: 14)
            } else {
                Button {
                    cleaner.cleanSingleItem(item, in: categoryID)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(PulsePalette.critical.opacity(0.85))
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .disabled(cleaner.isBusy)
                .help("定向清理此项（\(item.name)）")
            }
        }
        .padding(.vertical, 1)
    }

    // MARK: - 3. Safety Strip

    private var safetyNoteStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(PulsePalette.cool)
            Text("自动跳过 Xcode Archives、AI 大模型、Conda 环境、IDE 插件配置与个人文件")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: - Helpers

    private var heroAccentColor: Color {
        switch cleaner.phase {
        case .idle: return PulsePalette.diskEnd
        case .scanning: return PulsePalette.cpuCyan
        case .scanned: return cleaner.totalFoundBytes > 0 ? PulsePalette.diskEnd : PulsePalette.download
        case .cleaning: return PulsePalette.cpuCyan
        case .cleaned: return PulsePalette.download
        }
    }

    private var heroIcon: String {
        switch cleaner.phase {
        case .idle: return "sparkles"
        case .scanning, .cleaning: return "arrow.triangle.2.circlepath"
        case .scanned: return cleaner.totalFoundBytes > 0 ? "trash.slash" : "checkmark.seal.fill"
        case .cleaned: return "checkmark.seal.fill"
        }
    }

    private var phaseBadgeText: String {
        switch cleaner.phase {
        case .idle: return "待扫描"
        case .scanning: return "扫描中"
        case .scanned: return cleaner.totalFoundBytes > 0 ? "可释放" : "很干净"
        case .cleaning: return "清理中"
        case .cleaned: return "已清理"
        }
    }

    private var heroSizeReadout: String {
        if cleaner.phase == .cleaned, let summary = cleaner.lastCleanSummary {
            return MetricFormatter.decimalBytes(summary.freedBytes)
        }
        if cleaner.phase == .idle {
            return "—"
        }
        return MetricFormatter.decimalBytes(cleaner.selectedBytes)
    }

    private var heroSizeCaption: String {
        switch cleaner.phase {
        case .idle:
            return "10 大开发与系统分类 · 并发高速扫描"
        case .scanning:
            return "已发现 \(MetricFormatter.decimalBytes(cleaner.totalFoundBytes))"
        case .scanned:
            return "已选 \(cleaner.selectedItemCount) 项 · 开发缓存 \(MetricFormatter.decimalBytes(cleaner.developerFoundBytes))"
        case .cleaning:
            return "正在释放空间..."
        case .cleaned:
            if let summary = cleaner.lastCleanSummary {
                return "本次释放 · 已移除 \(summary.removedItems) 项"
            }
            return "清理完毕"
        }
    }

    private func categorySubtitle(_ cat: JunkCategoryResult) -> String {
        if cleaner.phase != .idle && cat.itemCount > 0 {
            if let biggest = cat.topItems.first {
                return "\(cat.itemCount) 项 · 最大：\(biggest.name) (\(MetricFormatter.decimalBytes(biggest.sizeBytes)))"
            }
            return "\(cat.itemCount) 项可清理"
        }
        return cat.subtitle
    }

    private func categoryColor(_ id: JunkCategoryID) -> Color {
        switch id {
        case .xcodeBuild: return PulsePalette.cpuCyan
        case .xcodeDeviceSupport: return PulsePalette.warning
        case .frontendDev: return PulsePalette.download
        case .androidJvmDev: return Color(red: 0.36, green: 0.80, blue: 0.42)
        case .systemsDev: return PulsePalette.diskEnd
        case .ideCaches: return PulsePalette.cpuBlue
        case .userCaches: return Color(red: 0.56, green: 0.62, blue: 0.96)
        case .browserCaches: return Color(red: 0.20, green: 0.78, blue: 0.72)
        case .userLogs: return PulsePalette.warm
        case .trash: return PulsePalette.warning
        }
    }

    private func primaryActionButton(
        title: String,
        icon: String,
        colors: [Color],
        enabled: Bool,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing),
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
                color: (colors.last ?? PulsePalette.diskEnd).opacity(highlighted ? 0.45 : 0.22),
                radius: highlighted ? 6 : 3.5,
                y: 1.5
            )
            .opacity(enabled ? 1.0 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
