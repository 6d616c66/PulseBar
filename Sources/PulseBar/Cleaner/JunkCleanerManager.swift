import AppKit
import Foundation

enum JunkCategoryGroup: String, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case developer = "开发专项"
    case appleDev = "Apple"
    case frontend = "前端"
    case androidJvm = "JVM/安卓"
    case systems = "Py/Go/Rust"
    case ide = "IDE"
    case general = "系统通用"

    var id: String { rawValue }
}

enum JunkCategoryID: String, CaseIterable, Identifiable, Sendable {
    case xcodeBuild = "xcodeBuild"
    case xcodeDeviceSupport = "xcodeDeviceSupport"
    case frontendDev = "frontendDev"
    case androidJvmDev = "androidJvmDev"
    case systemsDev = "systemsDev"
    case ideCaches = "ideCaches"
    case userCaches = "userCaches"
    case browserCaches = "browserCaches"
    case userLogs = "userLogs"
    case trash = "trash"

    var id: String { rawValue }
}

struct JunkSubItem: Identifiable, Sendable {
    let id: String
    let name: String
    let path: String
    let sizeBytes: UInt64
    let isDirectory: Bool
}

struct JunkCategoryResult: Identifiable, Sendable {
    let id: JunkCategoryID
    let group: JunkCategoryGroup
    let isDeveloperCategory: Bool
    let title: String
    let subtitle: String
    let icon: String
    let isCaution: Bool
    let cautionTag: String?
    var isSelected: Bool
    var sizeBytes: UInt64
    var itemCount: Int
    var topItems: [JunkSubItem]
    var rootPaths: [String]
    var accessWarning: String?
}

enum JunkCleanerPhase: Sendable, Equatable {
    case idle
    case scanning
    case scanned
    case cleaning
    case cleaned
}

struct JunkCleanSummary: Sendable {
    let freedBytes: UInt64
    let removedItems: Int
    let skippedItems: Int
    let finishedAt: Date
}

struct CategoryScanOutput: Sendable {
    let id: JunkCategoryID
    let sizeBytes: UInt64
    let itemCount: Int
    let topItems: [JunkSubItem]
    let removablePaths: [String]
    let accessWarning: String?
}

@MainActor
final class JunkCleanerManager: ObservableObject {
    @Published var phase: JunkCleanerPhase = .idle
    @Published var progress: Double = 0
    @Published var statusMessage: String = "覆盖 Apple / 前端 / JVM / Py·Go·Rust / IDE 与系统缓存，一键安全扫描"
    @Published var categories: [JunkCategoryResult] = JunkCleanerManager.makeInitialCategories()
    @Published var selectedGroupFilter: JunkCategoryGroup = .all
    @Published var showCleanConfirmation: Bool = false
    @Published var lastCleanSummary: JunkCleanSummary? = nil
    @Published var lastScanDuration: TimeInterval? = nil
    @Published var busySingleItemPath: String? = nil

    /// Invoked after cleaning completes so DiskMonitor immediately refreshes free space.
    var onCleanupCompleted: (() -> Void)?

    private var removablePathsByCategory: [JunkCategoryID: [String]] = [:]
    private var activeTask: Task<Void, Never>?

    var isBusy: Bool {
        phase == .scanning || phase == .cleaning || busySingleItemPath != nil
    }

    var totalFoundBytes: UInt64 {
        categories.reduce(0) { $0 &+ $1.sizeBytes }
    }

    var developerFoundBytes: UInt64 {
        categories.filter(\.isDeveloperCategory).reduce(0) { $0 &+ $1.sizeBytes }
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

        // After scanning, float non-empty space hogs to the top while keeping empty categories tucked below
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

    // MARK: - User Actions

    func startScan() {
        guard !isBusy else { return }
        showCleanConfirmation = false
        lastCleanSummary = nil
        phase = .scanning
        progress = 6
        statusMessage = "正在并发扫描 10 类开发者与系统缓存..."

        let currentSelections = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.isSelected) })
        let startTime = Date()

        activeTask?.cancel()
        activeTask = Task {
            let defs = Self.categoryDefinitions()
            let totalCount = defs.count
            var completed = 0

            await withTaskGroup(of: CategoryScanOutput.self) { group in
                for def in defs {
                    group.addTask(priority: .utility) {
                        if Task.isCancelled {
                            return CategoryScanOutput(
                                id: def.id,
                                sizeBytes: 0,
                                itemCount: 0,
                                topItems: [],
                                removablePaths: [],
                                accessWarning: nil
                            )
                        }
                        return Self.scanCategory(def)
                    }
                }

                for await output in group {
                    if Task.isCancelled { break }
                    completed += 1
                    self.progress = 8 + (Double(completed) / Double(max(totalCount, 1))) * 88.0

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

        let targets: [(JunkCategoryID, String, [String])] = categories.compactMap { cat in
            guard cat.isSelected,
                  let paths = removablePathsByCategory[cat.id],
                  !paths.isEmpty else {
                return nil
            }
            return (cat.id, cat.title, paths)
        }

        guard !targets.isEmpty else { return }

        phase = .cleaning
        progress = 5
        statusMessage = "正在安全清理已勾选的缓存文件..."

        let allowedRoots = Self.allowedDeletionRoots()

        activeTask?.cancel()
        activeTask = Task {
            var totalFreed: UInt64 = 0
            var totalRemoved = 0
            var totalSkipped = 0

            for (index, target) in targets.enumerated() {
                if Task.isCancelled { break }
                self.statusMessage = "正在清理：\(target.1)..."
                self.progress = 10 + (Double(index) / Double(targets.count)) * 84.0

                let result = await Task.detached(priority: .utility) {
                    Self.cleanPaths(target.2, allowedRoots: allowedRoots)
                }.value

                totalFreed &+= result.freedBytes
                totalRemoved += result.removedCount
                totalSkipped += result.skippedCount

                if let def = Self.categoryDefinitions().first(where: { $0.id == target.0 }) {
                    let refreshed = await Task.detached(priority: .utility) {
                        Self.scanCategory(def)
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

    /// Precision single-item cleanup (e.g., remove one old iOS DeviceSupport version or one DerivedData project).
    func cleanSingleItem(_ item: JunkSubItem, in categoryID: JunkCategoryID) {
        guard !isBusy else { return }
        busySingleItemPath = item.path
        statusMessage = "正在定向清理：\(item.name)..."
        let allowedRoots = Self.allowedDeletionRoots()

        Task {
            let result = await Task.detached(priority: .utility) {
                Self.cleanPaths([item.path], allowedRoots: allowedRoots)
            }.value

            if let def = Self.categoryDefinitions().first(where: { $0.id == categoryID }) {
                let refreshed = await Task.detached(priority: .utility) {
                    Self.scanCategory(def)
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

    // MARK: - CLI Diagnostic Probe (Pure Read-Only)

    nonisolated static func runReadOnlyProbe() -> String {
        let start = Date()
        var lines: [String] = ["=== PulseBar Developer & System Junk Probe (Read-Only) ==="]
        var grandTotal: UInt64 = 0
        var devTotal: UInt64 = 0

        for def in categoryDefinitions() {
            let result = scanCategory(def)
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

    // MARK: - Safe Developer + System Category Definitions (Zero Double-Counting)

    struct CategoryDef: Sendable {
        let id: JunkCategoryID
        let group: JunkCategoryGroup
        let isDeveloperCategory: Bool
        let title: String
        let subtitle: String
        let icon: String
        let isCaution: Bool
        let cautionTag: String?
        let targetDirs: [String]
        let excludedChildNames: Set<String>
    }

    private nonisolated static let browserCacheDirNames: Set<String> = [
        "Google",
        "Microsoft Edge",
        "company.thebrowser.Browser",
        "Firefox",
        "BraveSoftware",
        "Vivaldi",
        "Opera",
        "com.operasoftware.Opera"
    ]

    private nonisolated static let appleDevCacheNamesUnderLibraryCaches: Set<String> = [
        "com.apple.dt.Xcode",
        "org.swift.swiftpm",
        "CocoaPods",
        "Carthage"
    ]

    private nonisolated static let frontendCacheNamesUnderLibraryCaches: Set<String> = [
        "Yarn",
        "pnpm",
        "typescript",
        "electron",
        "electron-builder",
        "Cypress"
    ]

    private nonisolated static let androidJvmCacheNamesUnderLibraryCaches: Set<String> = [
        "kotlin"
    ]

    private nonisolated static let systemsDevCacheNamesUnderLibraryCaches: Set<String> = [
        "Homebrew",
        "pip",
        "pypoetry",
        "go-build",
        "ccache"
    ]

    private nonisolated static let ideCacheNamesUnderLibraryCaches: Set<String> = [
        "JetBrains",
        "dev.zed.Zed"
    ]

    private nonisolated static let protectedLibraryCacheNames: Set<String> = [
        "CloudKit",
        "FamilyCircle",
        "GeoServices",
        "com.apple.bird",
        "com.apple.Safari",
        "com.apple.HomeKit",
        "com.apple.accountsd",
        "com.apple.nsurlsessiond",
        "com.apple.ap.adprivacyd",
        "com.apple.Music",
        "com.apple.helpd",
        "com.apple.iCloudHelper",
        "com.apple.icloud.fmfd",
        "com.apple.passd",
        "com.apple.proactive.eventtracker",
        "com.apple.Spotlight",
        "com.pulsebar.app"
    ]

    private nonisolated static func discoverAndroidStudioCacheDirs(cachesDir: String) -> [String] {
        let googleDir = "\(cachesDir)/Google"
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: googleDir) else {
            return []
        }
        return names
            .filter { $0.hasPrefix("AndroidStudio") }
            .map { "\(googleDir)/\($0)" }
    }

    nonisolated static func categoryDefinitions(homeDirectory: String = NSHomeDirectory()) -> [CategoryDef] {
        let home = homeDirectory
        let caches = "\(home)/Library/Caches"
        let logs = "\(home)/Library/Logs"
        let appSupport = "\(home)/Library/Application Support"

        let userCachesExcluded = browserCacheDirNames
            .union(appleDevCacheNamesUnderLibraryCaches)
            .union(frontendCacheNamesUnderLibraryCaches)
            .union(androidJvmCacheNamesUnderLibraryCaches)
            .union(systemsDevCacheNamesUnderLibraryCaches)
            .union(ideCacheNamesUnderLibraryCaches)
            .union(protectedLibraryCacheNames)

        var androidDirs = [
            "\(home)/.gradle/caches",
            "\(home)/.gradle/daemon",
            "\(home)/.android/build-cache",
            "\(home)/.android/cache",
            "\(caches)/kotlin"
        ]
        androidDirs.append(contentsOf: discoverAndroidStudioCacheDirs(cachesDir: caches))

        return [
            CategoryDef(
                id: .xcodeBuild,
                group: .appleDev,
                isDeveloperCategory: true,
                title: "Xcode 编译与预览缓存",
                subtitle: "DerivedData / Previews / Simulator / SwiftPM / CocoaPods",
                icon: "hammer",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [
                    "\(home)/Library/Developer/Xcode/DerivedData",
                    "\(home)/Library/Developer/Xcode/Previews",
                    "\(home)/Library/Developer/Xcode/iOS Device Logs",
                    "\(home)/Library/Developer/CoreSimulator/Caches",
                    "\(caches)/com.apple.dt.Xcode",
                    "\(caches)/org.swift.swiftpm",
                    "\(caches)/CocoaPods",
                    "\(caches)/Carthage",
                    "\(home)/.cache/tuist"
                ],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .xcodeDeviceSupport,
                group: .appleDev,
                isDeveloperCategory: true,
                title: "Xcode 真机调试符号",
                subtitle: "iOS / watchOS / tvOS DeviceSupport（可展开按旧系统版本单删）",
                icon: "iphone.gen3",
                isCaution: true,
                cautionTag: "按需",
                targetDirs: [
                    "\(home)/Library/Developer/Xcode/iOS DeviceSupport",
                    "\(home)/Library/Developer/Xcode/watchOS DeviceSupport",
                    "\(home)/Library/Developer/Xcode/tvOS DeviceSupport"
                ],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .frontendDev,
                group: .frontend,
                isDeveloperCategory: true,
                title: "前端与 Node.js 缓存",
                subtitle: "Bun / npm / Yarn / pnpm / Electron / Cypress / Vite / Turbo",
                icon: "chevron.left.forwardslash.chevron.right",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [
                    "\(home)/.bun/install/cache",
                    "\(home)/.npm/_cacache",
                    "\(home)/.npm/_logs",
                    "\(caches)/Yarn",
                    "\(home)/.yarn/berry/cache",
                    "\(caches)/pnpm",
                    "\(caches)/typescript",
                    "\(caches)/electron",
                    "\(caches)/electron-builder",
                    "\(caches)/Cypress",
                    "\(home)/.cache/turbo",
                    "\(home)/.cache/vite",
                    "\(home)/.cache/node"
                ],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .androidJvmDev,
                group: .androidJvm,
                isDeveloperCategory: true,
                title: "Android / JVM 缓存",
                subtitle: "Gradle 缓存与守护日志 / Android 构建缓存 / Kotlin / AS 缓存",
                icon: "cube",
                isCaution: false,
                cautionTag: nil,
                targetDirs: androidDirs,
                excludedChildNames: []
            ),
            CategoryDef(
                id: .systemsDev,
                group: .systems,
                isDeveloperCategory: true,
                title: "Python / Go / Rust / Brew",
                subtitle: "Homebrew / pip / uv / Poetry / Go mod·build / Cargo / ccache",
                icon: "shippingbox",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [
                    "\(caches)/Homebrew",
                    "\(caches)/pip",
                    "\(home)/.cache/pip",
                    "\(home)/.cache/uv",
                    "\(caches)/pypoetry",
                    "\(home)/.cache/ruff",
                    "\(home)/.cache/mypy",
                    "\(caches)/go-build",
                    "\(home)/go/pkg/mod/cache/download",
                    "\(home)/.cargo/registry/cache",
                    "\(home)/.cargo/registry/src",
                    "\(home)/.cache/zig",
                    "\(caches)/ccache",
                    "\(home)/.ccache"
                ],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .ideCaches,
                group: .ide,
                isDeveloperCategory: true,
                title: "IDE 与编辑器缓存",
                subtitle: "JetBrains / VS Code / Cursor / Windsurf / Zed（保留插件与配置）",
                icon: "macwindow",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [
                    "\(caches)/JetBrains",
                    "\(caches)/dev.zed.Zed",
                    "\(appSupport)/Code/Cache",
                    "\(appSupport)/Code/CachedData",
                    "\(appSupport)/Code/CachedExtensionVSIXs",
                    "\(appSupport)/Code/logs",
                    "\(appSupport)/Cursor/Cache",
                    "\(appSupport)/Cursor/CachedData",
                    "\(appSupport)/Cursor/CachedExtensionVSIXs",
                    "\(appSupport)/Cursor/logs",
                    "\(appSupport)/Windsurf/Cache",
                    "\(appSupport)/Windsurf/CachedData",
                    "\(appSupport)/Windsurf/CachedExtensionVSIXs",
                    "\(appSupport)/Windsurf/logs",
                    "\(home)/.cache/vscode-ripgrep"
                ],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .userCaches,
                group: .general,
                isDeveloperCategory: false,
                title: "应用缓存",
                subtitle: "第三方 App 可重建缓存（自动排除系统保护项与开发目录）",
                icon: "folder.badge.gearshape",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [caches],
                excludedChildNames: userCachesExcluded
            ),
            CategoryDef(
                id: .browserCaches,
                group: .general,
                isDeveloperCategory: false,
                title: "浏览器缓存",
                subtitle: "Chrome / Edge / Arc / Firefox / Brave（保留密码与记录）",
                icon: "globe",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [
                    "\(caches)/Google/Chrome",
                    "\(caches)/Microsoft Edge",
                    "\(caches)/company.thebrowser.Browser",
                    "\(caches)/Firefox/Profiles",
                    "\(caches)/BraveSoftware"
                ],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .userLogs,
                group: .general,
                isDeveloperCategory: false,
                title: "应用与崩溃日志",
                subtitle: "~/Library/Logs 与 DiagnosticReports 历史日志",
                icon: "doc.text",
                isCaution: false,
                cautionTag: nil,
                targetDirs: [logs],
                excludedChildNames: ["PulseBar"]
            ),
            CategoryDef(
                id: .trash,
                group: .general,
                isDeveloperCategory: false,
                title: "废纸篓",
                subtitle: "清空 ~/.Trash（默认不勾选，确认后不可恢复）",
                icon: "trash",
                isCaution: true,
                cautionTag: "谨慎",
                targetDirs: ["\(home)/.Trash"],
                excludedChildNames: []
            )
        ]
    }

    nonisolated static func allowedDeletionRoots(homeDirectory: String = NSHomeDirectory()) -> [String] {
        var roots: [String] = []
        for def in categoryDefinitions(homeDirectory: homeDirectory) {
            for dir in def.targetDirs {
                let standardized = URL(fileURLWithPath: dir).standardizedFileURL.path
                roots.append(standardized.hasSuffix("/") ? standardized : standardized + "/")
            }
        }
        return roots
    }

    private static func makeInitialCategories() -> [JunkCategoryResult] {
        categoryDefinitions().map { def in
            JunkCategoryResult(
                id: def.id,
                group: def.group,
                isDeveloperCategory: def.isDeveloperCategory,
                title: def.title,
                subtitle: def.subtitle,
                icon: def.icon,
                isCaution: def.isCaution,
                cautionTag: def.cautionTag,
                isSelected: !def.isCaution,
                sizeBytes: 0,
                itemCount: 0,
                topItems: [],
                rootPaths: def.targetDirs,
                accessWarning: nil
            )
        }
    }

    nonisolated static func scanCategory(_ def: CategoryDef) -> CategoryScanOutput {
        let fm = FileManager.default
        var totalSize: UInt64 = 0
        var totalCount = 0
        var subItems: [JunkSubItem] = []
        var removablePaths: [String] = []
        var accessWarning: String? = nil

        for rootPath in def.targetDirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rootPath, isDirectory: &isDir), isDir.boolValue else {
                continue
            }

            let rootURL = URL(fileURLWithPath: rootPath)
            let children: [URL]
            do {
                children = try fm.contentsOfDirectory(
                    at: rootURL,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey],
                    options: []
                )
            } catch {
                let nsErr = error as NSError
                if nsErr.code == NSFileReadNoPermissionError || nsErr.code == EPERM || nsErr.code == EACCES {
                    accessWarning = "需完全磁盘访问权限"
                }
                continue
            }

            let parentLabel = readableParentLabel(for: rootURL)

            for childURL in children {
                let name = childURL.lastPathComponent
                if name == ".DS_Store" || def.excludedChildNames.contains(name) {
                    continue
                }

                if let vals = try? childURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
                   vals.isSymbolicLink == true {
                    continue
                }

                let (entrySize, entryCount, entryIsDir) = measureEntry(at: childURL, fm: fm)
                guard entrySize > 0 || entryCount > 0 else { continue }

                totalSize &+= entrySize
                totalCount += max(entryCount, 1)
                removablePaths.append(childURL.standardizedFileURL.path)

                let displayName: String
                if def.targetDirs.count > 1 && def.id != .userCaches && def.id != .userLogs && def.id != .trash {
                    displayName = "\(parentLabel)/\(name)"
                } else {
                    displayName = name
                }

                subItems.append(
                    JunkSubItem(
                        id: childURL.path,
                        name: displayName,
                        path: childURL.path,
                        sizeBytes: entrySize,
                        isDirectory: entryIsDir
                    )
                )
            }
        }

        let topEight = subItems
            .sorted { $0.sizeBytes > $1.sizeBytes }
            .prefix(8)
            .map { $0 }

        return CategoryScanOutput(
            id: def.id,
            sizeBytes: totalSize,
            itemCount: totalCount,
            topItems: topEight,
            removablePaths: removablePaths,
            accessWarning: accessWarning
        )
    }

    private nonisolated static func readableParentLabel(for url: URL) -> String {
        let last = url.lastPathComponent
        let parent = url.deletingLastPathComponent().lastPathComponent
        if last == "cache" || last == "caches" || last == "Cache" || last == "CachedData" || last == "logs" || last == "download" {
            return "\(parent)/\(last)"
        }
        return last
    }

    private nonisolated static func measureEntry(at url: URL, fm: FileManager) -> (bytes: UInt64, count: Int, isDir: Bool) {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]

        guard let values = try? url.resourceValues(forKeys: keys) else {
            return (0, 0, false)
        }

        if values.isSymbolicLink == true {
            return (0, 0, false)
        }

        if values.isDirectory != true {
            let sz = UInt64(max(0, values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0))
            return (sz, 1, false)
        }

        var sum: UInt64 = 0
        var count = 0

        if let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) {
            for case let fileURL as URL in enumerator {
                guard let fv = try? fileURL.resourceValues(forKeys: keys) else { continue }
                if fv.isSymbolicLink == true {
                    enumerator.skipDescendants()
                    continue
                }
                if fv.isRegularFile == true {
                    let sz = UInt64(max(0, fv.totalFileAllocatedSize ?? fv.fileAllocatedSize ?? fv.fileSize ?? 0))
                    sum &+= sz
                    count += 1
                }
            }
        }

        return (sum, count, true)
    }

    nonisolated static func cleanPaths(
        _ paths: [String],
        allowedRoots: [String]
    ) -> (freedBytes: UInt64, removedCount: Int, skippedCount: Int) {
        let fm = FileManager.default
        var freedBytes: UInt64 = 0
        var removedCount = 0
        var skippedCount = 0

        for rawPath in paths {
            let url = URL(fileURLWithPath: rawPath).standardizedFileURL
            let path = url.path

            guard allowedRoots.contains(where: { path.hasPrefix($0) && path.count > $0.count }) else {
                skippedCount += 1
                continue
            }

            if let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
                skippedCount += 1
                continue
            }

            let (beforeSize, beforeCount, isDir) = measureEntry(at: url, fm: fm)

            do {
                try fm.removeItem(at: url)
                freedBytes &+= beforeSize
                removedCount += max(beforeCount, 1)
            } catch {
                if isDir,
                   let innerChildren = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isSymbolicLinkKey], options: []) {
                    var anyRemoved = false
                    for child in innerChildren {
                        if let cv = try? child.resourceValues(forKeys: [.isSymbolicLinkKey]), cv.isSymbolicLink == true {
                            continue
                        }
                        let (cSize, cCount, _) = measureEntry(at: child, fm: fm)
                        do {
                            try fm.removeItem(at: child)
                            freedBytes &+= cSize
                            removedCount += max(cCount, 1)
                            anyRemoved = true
                        } catch {
                            skippedCount += 1
                        }
                    }
                    if !anyRemoved {
                        skippedCount += 1
                    }
                } else {
                    skippedCount += 1
                }
            }
        }

        return (freedBytes, removedCount, skippedCount)
    }
}
