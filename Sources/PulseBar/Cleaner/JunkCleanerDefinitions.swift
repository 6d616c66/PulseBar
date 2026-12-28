import Foundation

/// Pure, nonisolated scanning & safe-deletion engine for PulseBar's Developer & System Cleaner.
/// Handles zero-overlap category definitions, strict whitelist deletion, Xcode unavailable simulators,
/// Docker/OrbStack dangling build caches, and custom workspace dormant build artifacts.
enum JunkCleanerEngine {
    static let browserCacheDirNames: Set<String> = [
        "Google",
        "Microsoft Edge",
        "company.thebrowser.Browser",
        "Firefox",
        "BraveSoftware",
        "Vivaldi",
        "Opera",
        "com.operasoftware.Opera"
    ]

    static let appleDevCacheNamesUnderLibraryCaches: Set<String> = [
        "com.apple.dt.Xcode",
        "org.swift.swiftpm",
        "CocoaPods",
        "Carthage"
    ]

    static let frontendCacheNamesUnderLibraryCaches: Set<String> = [
        "Yarn",
        "pnpm",
        "typescript",
        "electron",
        "electron-builder",
        "Cypress"
    ]

    static let androidJvmCacheNamesUnderLibraryCaches: Set<String> = [
        "kotlin"
    ]

    static let systemsDevCacheNamesUnderLibraryCaches: Set<String> = [
        "Homebrew",
        "pip",
        "pypoetry",
        "go-build",
        "ccache"
    ]

    static let ideCacheNamesUnderLibraryCaches: Set<String> = [
        "JetBrains",
        "dev.zed.Zed"
    ]

    static let protectedLibraryCacheNames: Set<String> = [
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

    static let dormantArtifactNames: Set<String> = [
        "node_modules",
        ".build",
        "target",
        "Pods",
        ".next",
        ".nuxt",
        ".svelte-kit",
        "DerivedData"
    ]

    static func discoverAndroidStudioCacheDirs(cachesDir: String) -> [String] {
        let googleDir = "\(cachesDir)/Google"
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: googleDir) else {
            return []
        }
        return names
            .filter { $0.hasPrefix("AndroidStudio") }
            .map { "\(googleDir)/\($0)" }
    }

    static func categoryDefinitions(homeDirectory: String = NSHomeDirectory()) -> [CategoryDef] {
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
                strategy: .filesystemPaths,
                title: "Xcode 编译与预览缓存",
                englishTitle: "Xcode Build & Previews",
                subtitle: "DerivedData / Previews / Simulator / SwiftPM / CocoaPods",
                englishSubtitle: "DerivedData / Previews / Simulator / SwiftPM / CocoaPods",
                icon: "hammer",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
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
                id: .xcodeSimulators,
                group: .appleDev,
                isDeveloperCategory: true,
                strategy: .xcrunSimctlUnavailable,
                title: "已淘汰的 Xcode 模拟器",
                englishTitle: "Unavailable Simulators",
                subtitle: "升级 Xcode 后残留的不可用 Simulator 设备数据",
                englishSubtitle: "Orphaned unavailable iOS/watchOS simulator data",
                icon: "rectangle.stack.badge.minus",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
                targetDirs: [],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .xcodeDeviceSupport,
                group: .appleDev,
                isDeveloperCategory: true,
                strategy: .filesystemPaths,
                title: "Xcode 真机调试符号",
                englishTitle: "Xcode DeviceSupport",
                subtitle: "iOS / watchOS / tvOS DeviceSupport（可展开按旧系统单删）",
                englishSubtitle: "iOS / watchOS / tvOS symbols (expand to remove old versions)",
                icon: "iphone.gen3",
                isCaution: true,
                cautionTag: "按需",
                englishCautionTag: "Opt-in",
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
                strategy: .filesystemPaths,
                title: "前端与 Node.js 缓存",
                englishTitle: "Frontend & Node Caches",
                subtitle: "Bun / npm / Yarn / pnpm / Electron / Cypress / Vite / Turbo",
                englishSubtitle: "Bun / npm / Yarn / pnpm / Electron / Cypress / Vite / Turbo",
                icon: "chevron.left.forwardslash.chevron.right",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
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
                strategy: .filesystemPaths,
                title: "Android / JVM 缓存",
                englishTitle: "Android & JVM Caches",
                subtitle: "Gradle 缓存与守护日志 / Android 构建缓存 / Kotlin / AS 缓存",
                englishSubtitle: "Gradle caches & daemons / Android build cache / Kotlin / AS",
                icon: "cube",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
                targetDirs: androidDirs,
                excludedChildNames: []
            ),
            CategoryDef(
                id: .systemsDev,
                group: .systems,
                isDeveloperCategory: true,
                strategy: .filesystemPaths,
                title: "Python / Go / Rust / Brew",
                englishTitle: "Python / Go / Rust / Brew",
                subtitle: "Homebrew / pip / uv / Poetry / Go mod·build / Cargo / ccache",
                englishSubtitle: "Homebrew / pip / uv / Poetry / Go mod·build / Cargo / ccache",
                icon: "shippingbox",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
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
                id: .dockerCache,
                group: .systems,
                isDeveloperCategory: true,
                strategy: .dockerPrune,
                title: "Docker / OrbStack 悬空缓存",
                englishTitle: "Docker / OrbStack Cache",
                subtitle: "可回收的 Build Cache 与未标记悬空镜像（保留运行容器）",
                englishSubtitle: "Reclaimable build cache & dangling images (safe for containers)",
                icon: "shippingbox.fill",
                isCaution: true,
                cautionTag: "按需",
                englishCautionTag: "Opt-in",
                targetDirs: [],
                excludedChildNames: []
            ),
            CategoryDef(
                id: .ideCaches,
                group: .ide,
                isDeveloperCategory: true,
                strategy: .filesystemPaths,
                title: "IDE 与编辑器缓存",
                englishTitle: "IDE & Editor Caches",
                subtitle: "JetBrains / VS Code / Cursor / Windsurf / Zed（保留插件与配置）",
                englishSubtitle: "JetBrains / VS Code / Cursor / Windsurf / Zed (keeps settings)",
                icon: "macwindow",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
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
                strategy: .filesystemPaths,
                title: "应用缓存",
                englishTitle: "Application Caches",
                subtitle: "第三方 App 可重建缓存（自动排除系统保护项与开发目录）",
                englishSubtitle: "Rebuildable third-party app caches (skips protected Apple caches)",
                icon: "folder.badge.gearshape",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
                targetDirs: [caches],
                excludedChildNames: userCachesExcluded
            ),
            CategoryDef(
                id: .browserCaches,
                group: .general,
                isDeveloperCategory: false,
                strategy: .filesystemPaths,
                title: "浏览器缓存",
                englishTitle: "Browser Caches",
                subtitle: "Chrome / Edge / Arc / Firefox / Brave（保留密码与记录）",
                englishSubtitle: "Chrome / Edge / Arc / Firefox / Brave (keeps logins & history)",
                icon: "globe",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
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
                strategy: .filesystemPaths,
                title: "应用与崩溃日志",
                englishTitle: "App & Crash Logs",
                subtitle: "~/Library/Logs 与 DiagnosticReports 历史日志",
                englishSubtitle: "~/Library/Logs & DiagnosticReports history",
                icon: "doc.text",
                isCaution: false,
                cautionTag: nil,
                englishCautionTag: nil,
                targetDirs: [logs],
                excludedChildNames: ["PulseBar"]
            ),
            CategoryDef(
                id: .trash,
                group: .general,
                isDeveloperCategory: false,
                strategy: .filesystemPaths,
                title: "废纸篓",
                englishTitle: "Trash",
                subtitle: "清空 ~/.Trash（默认不勾选，确认后不可恢复）",
                englishSubtitle: "Empty ~/.Trash (unchecked by default, irreversible)",
                icon: "trash",
                isCaution: true,
                cautionTag: "谨慎",
                englishCautionTag: "Caution",
                targetDirs: ["\(home)/.Trash"],
                excludedChildNames: []
            )
        ]
    }

    static func allowedDeletionRoots(homeDirectory: String = NSHomeDirectory()) -> [String] {
        var roots: [String] = []
        for def in categoryDefinitions(homeDirectory: homeDirectory) {
            for dir in def.targetDirs {
                let standardized = URL(fileURLWithPath: dir).standardizedFileURL.path
                roots.append(standardized.hasSuffix("/") ? standardized : standardized + "/")
            }
        }
        return roots
    }

    static func scanCategory(_ def: CategoryDef) -> CategoryScanOutput {
        switch def.strategy {
        case .filesystemPaths:
            return scanFilesystemCategory(def)
        case .xcrunSimctlUnavailable:
            return scanUnavailableSimulators(def)
        case .dockerPrune:
            return scanDockerReclaimable(def)
        }
    }

    // MARK: - Filesystem Scanner

    private static func scanFilesystemCategory(_ def: CategoryDef) -> CategoryScanOutput {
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
                if let vals = try? childURL.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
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
                        isDirectory: entryIsDir,
                        canSingleDelete: true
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

    // MARK: - Unavailable Xcode Simulators (xcrun simctl)

    private static func scanUnavailableSimulators(_ def: CategoryDef) -> CategoryScanOutput {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/xcrun"),
              let output = runQuickCommand("/usr/bin/xcrun", args: ["simctl", "list", "devices", "unavailable", "-j"], timeout: 4.0),
              let data = output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devicesMap = json["devices"] as? [String: [[String: Any]]] else {
            return CategoryScanOutput(id: def.id, sizeBytes: 0, itemCount: 0, topItems: [], removablePaths: [], accessWarning: nil)
        }

        let fm = FileManager.default
        var totalSize: UInt64 = 0
        var totalCount = 0
        var items: [JunkSubItem] = []

        for (runtime, devices) in devicesMap {
            let shortRuntime = runtime
                .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
                .replacingOccurrences(of: "-", with: " ")
            for dev in devices {
                let name = (dev["name"] as? String) ?? "Simulator"
                let dataPath = (dev["dataPath"] as? String) ?? ""
                var sizeBytes = (dev["dataPathSize"] as? NSNumber)?.uint64Value ?? 0
                if sizeBytes == 0, !dataPath.isEmpty, fm.fileExists(atPath: dataPath) {
                    sizeBytes = measureEntry(at: URL(fileURLWithPath: dataPath), fm: fm).bytes
                }
                totalCount += 1
                totalSize &+= sizeBytes
                if !dataPath.isEmpty {
                    items.append(
                        JunkSubItem(
                            id: (dev["udid"] as? String) ?? dataPath,
                            name: "\(name) (\(shortRuntime))",
                            path: dataPath,
                            sizeBytes: sizeBytes,
                            isDirectory: true,
                            canSingleDelete: false
                        )
                    )
                }
            }
        }

        let topItems = items.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(8).map { $0 }
        return CategoryScanOutput(
            id: def.id,
            sizeBytes: totalSize,
            itemCount: totalCount,
            topItems: topItems,
            removablePaths: [],
            accessWarning: nil
        )
    }

    static func cleanUnavailableSimulators(estimatedBytes: UInt64, estimatedCount: Int) -> (freedBytes: UInt64, removedCount: Int, skippedCount: Int) {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/xcrun") else {
            return (0, 0, 1)
        }
        let ok = runQuickCommand("/usr/bin/xcrun", args: ["simctl", "delete", "unavailable"], timeout: 20.0) != nil
        return ok ? (estimatedBytes, max(estimatedCount, 1), 0) : (0, 0, 1)
    }

    // MARK: - Docker / OrbStack Reclaimable Build Cache & Dangling Images

    static func locateDockerBinary() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "\(home)/.orbstack/bin/docker",
            "\(home)/.docker/bin/docker"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func scanDockerReclaimable(_ def: CategoryDef) -> CategoryScanOutput {
        guard let docker = locateDockerBinary(),
              let output = runQuickCommand(docker, args: ["system", "df", "--format", "{{.Type}}|{{.Reclaimable}}"], timeout: 3.0) else {
            return CategoryScanOutput(id: def.id, sizeBytes: 0, itemCount: 0, topItems: [], removablePaths: [], accessWarning: nil)
        }

        var totalBytes: UInt64 = 0
        var items: [JunkSubItem] = []

        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let typeName = parts[0].trimmingCharacters(in: .whitespaces)
            // Only count safe reclaimable build cache & dangling images (never touch Volumes or Containers)
            guard typeName == "Build Cache" || typeName == "Images" else { continue }

            let sizeToken = parts[1].split(separator: " ").first.map(String.init) ?? ""
            let parsed = parseDockerHumanSize(sizeToken)
            guard parsed > 0 else { continue }

            totalBytes &+= parsed
            items.append(
                JunkSubItem(
                    id: "docker-\(typeName)",
                    name: "Docker \(typeName)",
                    path: docker,
                    sizeBytes: parsed,
                    isDirectory: false,
                    canSingleDelete: false
                )
            )
        }

        return CategoryScanOutput(
            id: def.id,
            sizeBytes: totalBytes,
            itemCount: items.count,
            topItems: items,
            removablePaths: [],
            accessWarning: nil
        )
    }

    static func cleanDockerCache(estimatedBytes: UInt64) -> (freedBytes: UInt64, removedCount: Int, skippedCount: Int) {
        guard let docker = locateDockerBinary() else { return (0, 0, 1) }
        let b1 = runQuickCommand(docker, args: ["builder", "prune", "-f"], timeout: 30.0) != nil
        let b2 = runQuickCommand(docker, args: ["image", "prune", "-f"], timeout: 30.0) != nil
        return (b1 || b2) ? (estimatedBytes, 1, 0) : (0, 0, 1)
    }

    /// Parses Docker human-readable sizes like "1.42GB", "320MB", "48.5kB", "0B".
    static func parseDockerHumanSize(_ token: String) -> UInt64 {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }

        var numStr = ""
        var unitStr = ""
        for ch in trimmed {
            if ch.isNumber || ch == "." {
                numStr.append(ch)
            } else {
                unitStr.append(ch)
            }
        }
        guard let value = Double(numStr), value > 0 else { return 0 }
        switch unitStr.lowercased() {
        case "b": return UInt64(value)
        case "kb", "kib", "k": return UInt64(value * 1_000)
        case "mb", "mib", "m": return UInt64(value * 1_000_000)
        case "gb", "gib", "g": return UInt64(value * 1_000_000_000)
        case "tb", "tib", "t": return UInt64(value * 1_000_000_000_000)
        default: return 0
        }
    }

    // MARK: - Dormant Project Build Artifacts Scanner

    /// Scans a user-chosen code workspace (max depth 4) for dormant build folders (`node_modules`, `.build`, `target`, `Pods`, etc.)
    /// whose parent project has not been modified for at least `dormantDays` days.
    static func scanDormantProjects(in workspacePath: String, dormantDays: Int) -> [DormantBuildArtifact] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard !workspacePath.isEmpty, fm.fileExists(atPath: workspacePath, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        let rootURL = URL(fileURLWithPath: workspacePath).standardizedFileURL
        let now = Date()
        let cutoffInterval = TimeInterval(max(1, dormantDays) * 86_400)
        var results: [DormantBuildArtifact] = []

        func walk(_ dirURL: URL, depth: Int) {
            guard depth <= 4 else { return }
            guard let children = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: []
            ) else {
                return
            }

            for child in children {
                let name = child.lastPathComponent
                if name == ".git" || name == ".svn" || name == ".hg" { continue }

                guard let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]),
                      vals.isSymbolicLink != true,
                      vals.isDirectory == true else {
                    continue
                }

                if dormantArtifactNames.contains(name) {
                    let parentModDate = (try? dirURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                        ?? vals.contentModificationDate
                        ?? now
                    let age = now.timeIntervalSince(parentModDate)
                    if age >= cutoffInterval {
                        let (sizeBytes, _, _) = measureEntry(at: child, fm: fm)
                        if sizeBytes >= 1_000_000 { // Only surface >= 1 MB build artifacts
                            results.append(
                                DormantBuildArtifact(
                                    id: child.path,
                                    projectName: dirURL.lastPathComponent,
                                    artifactName: name,
                                    path: child.standardizedFileURL.path,
                                    sizeBytes: sizeBytes,
                                    daysInactive: max(1, Int(age / 86_400))
                                )
                            )
                        }
                    }
                    // Never descend inside node_modules / .build / target / Pods
                    continue
                }

                if !name.hasPrefix(".") {
                    walk(child, depth: depth + 1)
                }
            }
        }

        walk(rootURL, depth: 0)
        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    static func cleanDormantArtifact(path: String, workspaceRoot: String) -> UInt64 {
        let rootStd = URL(fileURLWithPath: workspaceRoot).standardizedFileURL.path
        let prefix = rootStd.hasSuffix("/") ? rootStd : rootStd + "/"
        let targetURL = URL(fileURLWithPath: path).standardizedFileURL
        let targetPath = targetURL.path

        // Must be strictly inside workspaceRoot AND named one of our approved build artifact names
        guard targetPath.hasPrefix(prefix),
              dormantArtifactNames.contains(targetURL.lastPathComponent) else {
            return 0
        }
        if let vals = try? targetURL.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
            return 0
        }

        let fm = FileManager.default
        let beforeSize = measureEntry(at: targetURL, fm: fm).bytes
        do {
            try fm.removeItem(at: targetURL)
            return beforeSize
        } catch {
            return 0
        }
    }

    // MARK: - Core File Measurement & Strict Whitelist Deletion

    static func readableParentLabel(for url: URL) -> String {
        let last = url.lastPathComponent
        let parent = url.deletingLastPathComponent().lastPathComponent
        if last == "cache" || last == "caches" || last == "Cache" || last == "CachedData" || last == "logs" || last == "download" {
            return "\(parent)/\(last)"
        }
        return last
    }

    static func measureEntry(at url: URL, fm: FileManager) -> (bytes: UInt64, count: Int, isDir: Bool) {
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

    static func cleanPaths(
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

    private static func runQuickCommand(_ executable: String, args: [String], timeout: TimeInterval) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = Pipe()

        do {
            try proc.run()
        } catch {
            return nil
        }

        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }

        if sem.wait(timeout: .now() + timeout) == .timedOut {
            proc.terminate()
            return nil
        }
        guard proc.terminationStatus == 0 else { return nil }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
