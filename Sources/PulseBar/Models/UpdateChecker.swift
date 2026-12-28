import AppKit
import Foundation

enum UpdateCheckStatus: Equatable {
    case idle
    case checking
    case upToDate(version: String)
    case updateAvailable(latest: String, releaseURL: URL)
    case failed(message: String)
}

/// Manual, on-demand GitHub Releases update checker (zero silent background network requests).
@MainActor
final class UpdateChecker: ObservableObject {
    @Published var status: UpdateCheckStatus = .idle

    private let releasesAPIURL = URL(string: "https://api.github.com/repos/6d616c66/PulseBar/releases/latest")!
    private let fallbackReleasesURL = URL(string: "https://github.com/6d616c66/PulseBar/releases")!

    func checkForUpdates(currentVersion: String = AppSettings.currentAppVersion, lang: ResolvedLanguage = .zh) {
        guard status != .checking else { return }
        status = .checking

        var request = URLRequest(url: releasesAPIURL)
        request.timeoutInterval = 8
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PulseBar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let fallbackURL = fallbackReleasesURL
        Task {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    self.status = .failed(message: L10n.t("无法连接 GitHub API", "Unable to reach GitHub API", lang: lang))
                    return
                }
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rawTag = json["tag_name"] as? String else {
                    self.status = .failed(message: L10n.t("解析版本信息失败", "Failed to parse release info", lang: lang))
                    return
                }

                let latest = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
                let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? fallbackURL

                if Self.isVersion(latest, newerThan: currentVersion) {
                    self.status = .updateAvailable(latest: latest, releaseURL: htmlURL)
                } else {
                    self.status = .upToDate(version: currentVersion)
                }
            } catch {
                self.status = .failed(message: L10n.t("网络请求失败", "Network request failed", lang: lang))
            }
        }
    }

    func openReleasePage(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    /// Compares semantic versions like "1.2.0" vs "1.1.0" safely (ignores leading "v").
    nonisolated static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = parseComponents(candidate)
        let rhs = parseComponents(current)
        let maxCount = max(lhs.count, rhs.count)
        for i in 0..<maxCount {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b {
                return a > b
            }
        }
        return false
    }

    private nonisolated static func parseComponents(_ version: String) -> [Int] {
        let clean = version
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            .split(separator: "-").first.map(String.init) ?? ""
        return clean.split(separator: ".").map { Int($0) ?? 0 }
    }
}
