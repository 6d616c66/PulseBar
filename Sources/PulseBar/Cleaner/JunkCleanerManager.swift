import AppKit
import Foundation

@MainActor
final class JunkCleanerManager: ObservableObject {
    @Published var phase: JunkCleanerPhase = .idle
    @Published var progress: Double = 0
    @Published var statusMessage: String = "覆盖 Apple / 前端 / JVM / Py·Go·Rust / Docker / IDE 与系统缓存，一键安全扫描"
    @Published var categories: [JunkCategoryResult] = JunkCleanerManager.makeInitialCategories()
    @Published var selectedGroupFilter: JunkCategoryGroup = .all
    @Published var showCleanConfirmation: Bool = false
    @Published var lastCleanSummary: JunkCleanSummary? = nil
    @Published var lastScanDuration: TimeInterval? = nil
    @Published var busySingleItemPath: String? = nil

    // Custom Workspace Dormant Build Artifacts
    @Published var workspacePath: String {
        didSet { UserDefaults.standard.set(workspacePath, forKey: "pulsebar.cleaner.workspacePath") }
    }
    @Published var dormantDays: Int {
        didSet { UserDefaults.standard.set(dormantDays, forKey: "pulsebar.cleaner.dormantDays") }
    }
    @Published var dormantArtifacts: [DormantBuildArtifact] = []
    @Published var isScanningDormant: Bool = false
    @Published var isPresentingPanel: Bool = false

    /// Invoked after cleaning completes so DiskMonitor immediately refreshes free space.
    var onCleanupCompleted: (() -> Void)?

    private var removablePathsByCategory: [JunkCategoryID: [String]] = [:]
    private var activeTask: Task<Void, Never>?

    init() {
        self.workspacePath = UserDefaults.standard.string(forKey: "pulsebar.cleaner.workspacePath") ?? ""
        let savedDays = UserDefaults.standard.integer(forKey: "pulsebar.cleaner.dormantDays")
        self.dormantDays = savedDays > 0 ? savedDays : 30
    }

    var isBusy: Bool {
        phase == .scanning || phase == .cleaning || busySingleItemPath != nil || isScanningDormant
    }

    var shouldPinPopover: Bool {
        isBusy || isPresentingPanel
    }

    var totalFoundBytes: UInt64 {
        categories.reduce(0) { $0 &+ $1.sizeBytes }
    }

    var developerFoundBytes: UInt64 {
        categories.filter(\.isDeveloperCategory).reduce(0) { $0 &+ $1.sizeBytes }
    }

    var dormantTotalBytes: UInt64 {
        dormantArtifacts.reduce(0) { $0 &+ $1.sizeBytes }
    }

    var selectedBytes: UInt64 {
        categories.filter(\.isSelected).reduce(0) { $0 &+ $1.sizeBytes }
    }

    var selectedItemCount: Int {
        categories.filter(\.isSelected).reduce(0) { $0 + $1.itemCount }
    }

    var selectedCategories: [JunkCategoryResult] {
        categories.filter { $0.isSelected && $0.sizeBytes > 0 }
    }

    var hasSelectedTrash: Bool {
        categories.contains { $0.id == .trash && $0.isSelected && $0.sizeBytes > 0 }
    }

    var hasSelectedDeviceSupport: Bool {
        categories.contains { $0.id == .xcodeDeviceSupport && $0.isSelected && $0.sizeBytes > 0 }
    }

    func filteredCategories(for filter: JunkCategoryGroup) -> [JunkCategoryResult] {
        let matched: [JunkCategoryResult]
        switch filter {
        case .all:
            matched = categories
        case .developer:
            matched = categories.filter(\.isDeveloperCategory)
        default:
            matched = categories.filter { $0.group == filter }
        }

        if phase == .idle {
            return matched
        }
        return matched.sorted { lhs, rhs in
            if (lhs.sizeBytes > 0) != (rhs.sizeBytes > 0) {
                return lhs.sizeBytes > 0
            }
            if lhs.sizeBytes != rhs.sizeBytes {
                return lhs.sizeBytes > rhs.sizeBytes
            }
            return lhs.title < rhs.title
        }
    }

    func groupBytes(for filter: JunkCategoryGroup) -> UInt64 {
        switch filter {
        case .all:
            return totalFoundBytes
        case .developer:
            return developerFoundBytes
        default:
            return categories.filter { $0.group == filter }.reduce(0) { $0 &+ $1.sizeBytes }
        }
    }

    func allSafeSelected(in filter: JunkCategoryGroup) -> Bool {
        let visible = filteredCategories(for: filter).filter { $0.sizeBytes > 0 && !$0.isCaution }
        guard !visible.isEmpty else { return false }
        return visible.allSatisfy(\.isSelected)
    }

    // MARK: - Scan & Clean Actions

    func startScan() {
        guard !isBusy else { return }
        showCleanConfirmation = false
        lastCleanSummary = nil
        phase = .scanning
        progress = 6
        statusMessage = "正在并发扫描 12 类开发者与系统缓存..."

        let currentSelections = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.isSelected) })
        let startTime = Date()
        let wsPath = workspacePath
        let days = dormantDays

        activeTask?.cancel()
        activeTask = Task {
            let defs = JunkCleanerEngine.categoryDefinitions()
            let totalCount = defs.count
            var completed = 0

            await withTaskGroup(of: CategoryScanOutput.self) { group in
                for def in defs {
                    group.addTask(priority: .utility) {
                        if Task.isCancelled {
                            return CategoryScanOutput(id: def.id, sizeBytes: 0, itemCount: 0, topItems: [], removablePaths: [], accessWarning: nil)
                        }
                        return JunkCleanerEngine.scanCategory(def)
                    }
                }

                for await output in group {
                    if Task.isCancelled { break }
                    completed += 1
                    self.progress = 8 + (Double(completed) / Double(max(totalCount, 1))) * 84.0

                    if let idx = self.categories.firstIndex(where: { $0.id == output.id }) {
                        self.categories[idx].sizeBytes = output.sizeBytes
                        self.categories[idx].itemCount = output.itemCount
                        self.categories[idx].topItems = output.topItems
                        self.categories[idx].accessWarning = output.accessWarning
                        self.categories[idx].isSelected = currentSelections[output.id] ?? !self.categories[idx].isCaution
                        self.statusMessage = "已完成扫描：\(self.categories[idx].title) (\(completed)/\(totalCount))"
                    }
                    self.removablePathsByCategory[output.id] = output.removablePaths
                }
            }

            if !Task.isCancelled && !wsPath.isEmpty {
                self.statusMessage = "正在扫描沉睡项目构建产物..."
                self.progress = 94
                let foundDormant = await Task.detached(priority: .utility) {
                    JunkCleanerEngine.scanDormantProjects(in: wsPath, dormantDays: days)
                }.value
                if !Task.isCancelled {
                    self.dormantArtifacts = foundDormant
                }
            }

            if Task.isCancelled {
                self.phase = .idle
                self.progress = 0
                self.statusMessage = "已停止本次扫描"
                return
            }

            self.progress = 100
            self.lastScanDuration = Date().timeIntervalSince(startTime)
            self.phase = .scanned
            let total = self.totalFoundBytes
            let devBytes = self.developerFoundBytes
            if total > 0 {
                let devSuffix = devBytes > 0 ? "（其中开发缓存 \(MetricFormatter.decimalBytes(devBytes))）" : ""
                self.statusMessage = "共发现 \(MetricFormatter.decimalBytes(total)) 可释放空间\(devSuffix)"
            } else {
                self.statusMessage = "扫描完成：系统与开发环境都非常干净"
            }
        }
    }

    func chooseWorkspaceFolder() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "选择代码根目录（扫描沉睡项目构建产物）"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if !workspacePath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: workspacePath)
        } else {
            panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        }

        isPresentingPanel = true
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        isPresentingPanel = false

        guard response == .OK, let url = panel.url else { return }
        workspacePath = url.path
        scanDormantWorkspaceNow()
    }

    func scanDormantWorkspaceNow() {
        guard !workspacePath.isEmpty, !isBusy else { return }
        isScanningDormant = true
        let wsPath = workspacePath
        let days = dormantDays

        Task {
            let found = await Task.detached(priority: .utility) {
                JunkCleanerEngine.scanDormantProjects(in: wsPath, dormantDays: days)
            }.value
            self.dormantArtifacts = found
            self.isScanningDormant = false
            self.statusMessage = found.isEmpty
                ? "未发现超过 \(days) 天未动的沉睡项目构建产物"
                : "代码目录发现 \(found.count) 处沉睡构建产物（共 \(MetricFormatter.decimalBytes(self.dormantTotalBytes))）"
        }
    }

    func cleanDormantArtifact(_ artifact: DormantBuildArtifact) {
        guard !isBusy else { return }
        busySingleItemPath = artifact.path
        let wsRoot = workspacePath

        Task {
            let freed = await Task.detached(priority: .utility) {
                JunkCleanerEngine.cleanDormantArtifact(path: artifact.path, workspaceRoot: wsRoot)
            }.value
            self.busySingleItemPath = nil
            if freed > 0 {
                self.dormantArtifacts.removeAll { $0.id == artifact.id }
                self.statusMessage = "已清理 \(artifact.projectName)/\(artifact.artifactName)（释放 \(MetricFormatter.decimalBytes(freed))）"
                self.onCleanupCompleted?()
            } else {
                self.statusMessage = "清理 \(artifact.projectName)/\(artifact.artifactName) 失败或被占用"
            }
        }
    }

    func cancelActiveTask() {
        activeTask?.cancel()
        activeTask = nil
    }

    func toggleCategory(_ id: JunkCategoryID) {
        guard !isBusy, let idx = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[idx].isSelected.toggle()
        updatePostScanStatusMessage()
    }

    func toggleSelectAllSafe(in filter: JunkCategoryGroup) {
        guard !isBusy else { return }
        let targetState = !allSafeSelected(in: filter)
        let visibleIDs = Set(filteredCategories(for: filter).filter { !$0.isCaution }.map(\.id))
        for idx in categories.indices where visibleIDs.contains(categories[idx].id) {
            categories[idx].isSelected = targetState
        }
        updatePostScanStatusMessage()
    }

    func requestClean() {
        guard !isBusy, selectedBytes > 0 else { return }
        showCleanConfirmation = true
    }

    func cancelCleanConfirmation() {
        showCleanConfirmation = false
    }

    func confirmClean() {
        showCleanConfirmation = false
        guard !isBusy else { return }

        let targets = categories.filter { $0.isSelected && ($0.sizeBytes > 0 || $0.itemCount > 0) }
        guard !targets.isEmpty else { return }

        phase = .cleaning
        progress = 5
        statusMessage = "正在安全清理已勾选的缓存文件..."

        let allowedRoots = JunkCleanerEngine.allowedDeletionRoots()

        activeTask?.cancel()
        activeTask = Task {
            var totalFreed: UInt64 = 0
            var totalRemoved = 0
            var totalSkipped = 0

            for (index, target) in targets.enumerated() {
                if Task.isCancelled { break }
                self.statusMessage = "正在清理：\(target.title)..."
                self.progress = 10 + (Double(index) / Double(targets.count)) * 84.0

                let result: (freedBytes: UInt64, removedCount: Int, skippedCount: Int)
                switch target.strategy {
                case .filesystemPaths:
                    let paths = self.removablePathsByCategory[target.id] ?? []
                    result = await Task.detached(priority: .utility) {
                        JunkCleanerEngine.cleanPaths(paths, allowedRoots: allowedRoots)
                    }.value
                case .xcrunSimctlUnavailable:
                    let estBytes = target.sizeBytes
                    let estCount = target.itemCount
                    result = await Task.detached(priority: .utility) {
                        JunkCleanerEngine.cleanUnavailableSimulators(estimatedBytes: estBytes, estimatedCount: estCount)
                    }.value
                case .dockerPrune:
                    let estBytes = target.sizeBytes
                    result = await Task.detached(priority: .utility) {
                        JunkCleanerEngine.cleanDockerCache(estimatedBytes: estBytes)
                    }.value
                }

                totalFreed &+= result.freedBytes
                totalRemoved += result.removedCount
                totalSkipped += result.skippedCount

                if let def = JunkCleanerEngine.categoryDefinitions().first(where: { $0.id == target.id }) {
                    let refreshed = await Task.detached(priority: .utility) {
                        JunkCleanerEngine.scanCategory(def)
                    }.value
                    self.applyCategoryRefresh(refreshed)
                }
            }

            self.progress = 100
            self.phase = .cleaned
            self.lastCleanSummary = JunkCleanSummary(
                freedBytes: totalFreed,
                removedItems: totalRemoved,
                skippedItems: totalSkipped,
                finishedAt: Date()
            )

            if totalFreed > 0 {
                let skipNote = totalSkipped > 0 ? "（跳过 \(totalSkipped) 项占用/受保护文件）" : ""
                self.statusMessage = "清理完成：成功释放 \(MetricFormatter.decimalBytes(totalFreed))\(skipNote)"
            } else if totalSkipped > 0 {
                self.statusMessage = "所选项目当前均被系统或运行中应用占用，已安全跳过"
            } else {
                self.statusMessage = "清理完成，空间已是最新状态"
            }

            self.onCleanupCompleted?()
        }
    }

    func cleanSingleItem(_ item: JunkSubItem, in categoryID: JunkCategoryID) {
        guard !isBusy, item.canSingleDelete else { return }
        busySingleItemPath = item.path
        statusMessage = "正在定向清理：\(item.name)..."
        let allowedRoots = JunkCleanerEngine.allowedDeletionRoots()

        Task {
            let result = await Task.detached(priority: .utility) {
                JunkCleanerEngine.cleanPaths([item.path], allowedRoots: allowedRoots)
            }.value

            if let def = JunkCleanerEngine.categoryDefinitions().first(where: { $0.id == categoryID }) {
                let refreshed = await Task.detached(priority: .utility) {
                    JunkCleanerEngine.scanCategory(def)
                }.value
                self.applyCategoryRefresh(refreshed)
            }

            self.busySingleItemPath = nil
            if result.freedBytes > 0 {
                self.statusMessage = "已定向释放 \(item.name)（\(MetricFormatter.decimalBytes(result.freedBytes))）"
                self.onCleanupCompleted?()
            } else {
                self.statusMessage = "\(item.name) 当前被占用或受保护，已安全跳过"
            }
        }
    }

    func revealPathInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func applyCategoryRefresh(_ refreshed: CategoryScanOutput) {
        if let idx = categories.firstIndex(where: { $0.id == refreshed.id }) {
            categories[idx].sizeBytes = refreshed.sizeBytes
            categories[idx].itemCount = refreshed.itemCount
            categories[idx].topItems = refreshed.topItems
            categories[idx].accessWarning = refreshed.accessWarning
        }
        removablePathsByCategory[refreshed.id] = refreshed.removablePaths
    }

    private func updatePostScanStatusMessage() {
        guard phase == .scanned else { return }
        if totalFoundBytes > 0 {
            statusMessage = "共发现 \(MetricFormatter.decimalBytes(totalFoundBytes)) 可释放（已勾选 \(MetricFormatter.decimalBytes(selectedBytes))）"
        }
    }

    // MARK: - CLI Read-Only Probe & Test Forwarding

    nonisolated static func categoryDefinitions(homeDirectory: String = NSHomeDirectory()) -> [CategoryDef] {
        JunkCleanerEngine.categoryDefinitions(homeDirectory: homeDirectory)
    }

    nonisolated static func allowedDeletionRoots(homeDirectory: String = NSHomeDirectory()) -> [String] {
        JunkCleanerEngine.allowedDeletionRoots(homeDirectory: homeDirectory)
    }

    nonisolated static func scanCategory(_ def: CategoryDef) -> CategoryScanOutput {
        JunkCleanerEngine.scanCategory(def)
    }

    nonisolated static func cleanPaths(
        _ paths: [String],
        allowedRoots: [String]
    ) -> (freedBytes: UInt64, removedCount: Int, skippedCount: Int) {
        JunkCleanerEngine.cleanPaths(paths, allowedRoots: allowedRoots)
    }

    nonisolated static func runReadOnlyProbe() -> String {
        let start = Date()
        var lines: [String] = ["=== PulseBar Developer & System Junk Probe (Read-Only) ==="]
        var grandTotal: UInt64 = 0
        var devTotal: UInt64 = 0

        for def in JunkCleanerEngine.categoryDefinitions() {
            let result = JunkCleanerEngine.scanCategory(def)
            grandTotal &+= result.sizeBytes
            if def.isDeveloperCategory { devTotal &+= result.sizeBytes }
            let warn = result.accessWarning.map { " [\($0)]" } ?? ""
            let tag = def.cautionTag.map { " (\($0))" } ?? ""
            lines.append(
                "  - [\(def.group.rawValue)] \(def.title)\(tag): \(MetricFormatter.decimalBytes(result.sizeBytes)) (\(result.itemCount) 项)\(warn)"
            )
            for top in result.topItems.prefix(3) {
                lines.append("      · \(top.name): \(MetricFormatter.decimalBytes(top.sizeBytes))")
            }
        }
        let elapsed = Date().timeIntervalSince(start)
        lines.append(
            String(
                format: "Total reclaimable: %@ (Developer: %@, scanned in %.2fs)",
                MetricFormatter.decimalBytes(grandTotal),
                MetricFormatter.decimalBytes(devTotal),
                elapsed
            )
        )
        return lines.joined(separator: "\n")
    }

    private static func makeInitialCategories() -> [JunkCategoryResult] {
        JunkCleanerEngine.categoryDefinitions().map { def in
            JunkCategoryResult(
                id: def.id,
                group: def.group,
                isDeveloperCategory: def.isDeveloperCategory,
                strategy: def.strategy,
                title: def.title,
                englishTitle: def.englishTitle,
                subtitle: def.subtitle,
                englishSubtitle: def.englishSubtitle,
                icon: def.icon,
                isCaution: def.isCaution,
                cautionTag: def.cautionTag,
                englishCautionTag: def.englishCautionTag,
                isSelected: !def.isCaution,
                sizeBytes: 0,
                itemCount: 0,
                topItems: [],
                rootPaths: def.targetDirs,
                accessWarning: nil
            )
        }
    }
}
