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

    func localized(_ lang: ResolvedLanguage) -> String {
        guard lang == .en else { return rawValue }
        switch self {
        case .all: return "All"
        case .developer: return "Dev"
        case .appleDev: return "Apple"
        case .frontend: return "Frontend"
        case .androidJvm: return "JVM/Android"
        case .systems: return "Py/Go/Rust"
        case .ide: return "IDE"
        case .general: return "System"
        }
    }
}

enum JunkCategoryID: String, CaseIterable, Identifiable, Sendable {
    case xcodeBuild = "xcodeBuild"
    case xcodeSimulators = "xcodeSimulators"
    case xcodeDeviceSupport = "xcodeDeviceSupport"
    case frontendDev = "frontendDev"
    case androidJvmDev = "androidJvmDev"
    case systemsDev = "systemsDev"
    case dockerCache = "dockerCache"
    case ideCaches = "ideCaches"
    case userCaches = "userCaches"
    case browserCaches = "browserCaches"
    case userLogs = "userLogs"
    case trash = "trash"

    var id: String { rawValue }
}

enum JunkCleanStrategy: Sendable {
    case filesystemPaths
    case xcrunSimctlUnavailable
    case dockerPrune
}

struct JunkSubItem: Identifiable, Sendable {
    let id: String
    let name: String
    let path: String
    let sizeBytes: UInt64
    let isDirectory: Bool
    let canSingleDelete: Bool

    init(
        id: String,
        name: String,
        path: String,
        sizeBytes: UInt64,
        isDirectory: Bool,
        canSingleDelete: Bool = true
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.sizeBytes = sizeBytes
        self.isDirectory = isDirectory
        self.canSingleDelete = canSingleDelete
    }
}

struct DormantBuildArtifact: Identifiable, Sendable {
    let id: String
    let projectName: String
    let artifactName: String
    let path: String
    let sizeBytes: UInt64
    let daysInactive: Int
}

struct JunkCategoryResult: Identifiable, Sendable {
    let id: JunkCategoryID
    let group: JunkCategoryGroup
    let isDeveloperCategory: Bool
    let strategy: JunkCleanStrategy
    let title: String
    let englishTitle: String
    let subtitle: String
    let englishSubtitle: String
    let icon: String
    let isCaution: Bool
    let cautionTag: String?
    let englishCautionTag: String?
    var isSelected: Bool
    var sizeBytes: UInt64
    var itemCount: Int
    var topItems: [JunkSubItem]
    var rootPaths: [String]
    var accessWarning: String?

    func localizedTitle(_ lang: ResolvedLanguage) -> String {
        lang == .en ? englishTitle : title
    }

    func localizedSubtitle(_ lang: ResolvedLanguage) -> String {
        lang == .en ? englishSubtitle : subtitle
    }

    func localizedCautionTag(_ lang: ResolvedLanguage) -> String? {
        lang == .en ? englishCautionTag : cautionTag
    }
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

struct CategoryDef: Sendable {
    let id: JunkCategoryID
    let group: JunkCategoryGroup
    let isDeveloperCategory: Bool
    let strategy: JunkCleanStrategy
    let title: String
    let englishTitle: String
    let subtitle: String
    let englishSubtitle: String
    let icon: String
    let isCaution: Bool
    let cautionTag: String?
    let englishCautionTag: String?
    let targetDirs: [String]
    let excludedChildNames: Set<String>
}
