import Foundation

enum ResolvedLanguage: String, Sendable {
    case zh
    case en
}

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zh = "zh"
    case en = "en"

    var id: String { rawValue }

    func displayName(_ resolved: ResolvedLanguage) -> String {
        switch self {
        case .system: return resolved == .en ? "System" : "跟随系统"
        case .zh: return "中文"
        case .en: return "English"
        }
    }

    func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        switch self {
        case .zh:
            return .zh
        case .en:
            return .en
        case .system:
            let first = preferredLanguages.first?.lowercased() ?? "zh"
            return first.hasPrefix("zh") ? .zh : .en
        }
    }
}

enum L10n {
    static func t(_ zh: String, _ en: String, lang: ResolvedLanguage) -> String {
        lang == .en ? en : zh
    }
}
