import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

enum DoctorCheckState: String, Sendable {
    case idle
    case running
    case ok
    case warn
    case fail
}

struct DoctorCheckCard: Identifiable, Sendable {
    let key: String
    let title: String
    let icon: String
    var state: DoctorCheckState
    var label: String

    var id: String { key }
}

enum DoctorLogKind: Sendable {
    case ok
    case warn
    case fail
    case info
    case section
    case plain
}

struct DoctorLogEntry: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let kind: DoctorLogKind
}

enum DoctorConfirmation: Identifiable {
    case repair
    case restore

    var id: String {
        switch self {
        case .repair: return "repair"
        case .restore: return "restore"
        }
    }
}

@MainActor
final class NetworkDoctorManager: ObservableObject {
    @Published var overallState: DoctorCheckState = .idle
    @Published var overallBadgeText: String = "待检测"
    @Published var progress: Double = 0
    @Published var statusMessage: String = "可先「一键检测」排查 Wi-Fi / DNS / 代理 / 时间 / 根证书（免密码）"
    @Published var cards: [DoctorCheckCard] = NetworkDoctorManager.makeInitialCards(running: false)
    @Published var logEntries: [DoctorLogEntry] = []

    @Published var isRunning: Bool = false
    @Published var isPrivilegedTask: Bool = false
    @Published var isPresentingPanel: Bool = false
    @Published var hasBackup: Bool = false
    @Published var redactReports: Bool = false
    @Published var lastReportPath: String? = nil
    @Published var reportFeedback: String? = nil
    @Published var pendingConfirmation: DoctorConfirmation? = nil
    @Published var shouldHighlightRepair: Bool = false

    private static let maxArchivedReports = 20

    var shouldPinPopover: Bool {
        isRunning || isPresentingPanel
    }

    var logsDirectoryPath: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("Library/Logs/PulseBar")
    }

    private let readQueue = DispatchQueue(label: "com.pulsebar.networkdoctor.read", qos: .userInitiated)
    private let privilegedRunner = PrivilegedScriptRunner()
    private var currentProcess: Process?
    private var userStopped = false
    private var rawByteBuffer = Data()
    private var plainLogLines: [String] = []

    init() {
        refreshBackupState()
        appendWelcomeMessage()
    }

    // MARK: - Paths & Script Discovery

    var backupDirectoryPath: String {
        if let override = ProcessInfo.processInfo.environment["MND_BACKUP_DIR"], !override.isEmpty {
            return override
        }
        return (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/PulseBar/NetworkDoctor")
    }

    private var legacyBackupDirectoryPath: String {
        (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/MacNetworkDoctor")
    }

    private func activeRestoreBackupDirectory() -> String? {
        if Self.directoryHasBackup(backupDirectoryPath) {
            return backupDirectoryPath
        }
        if Self.directoryHasBackup(legacyBackupDirectoryPath) {
            return legacyBackupDirectoryPath
        }
        return nil
    }

    private static func directoryHasBackup(_ dir: String) -> Bool {
        let fm = FileManager.default
        for file in ["original_backup.env", "last_backup.env"] {
            let path = (dir as NSString).appendingPathComponent(file)
            if let attrs = try? fm.attributesOfItem(atPath: path),
               let size = attrs[.size] as? NSNumber,
               size.uint64Value > 0 {
                return true
            }
        }
        return false
    }

    func refreshBackupState() {
        hasBackup = (activeRestoreBackupDirectory() != nil)
    }

    private func scriptPath(named name: String) -> String? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("NetworkDoctor/\(name)"))
            candidates.append(resURL.appendingPathComponent(name))
        }

        let cwdURL = URL(fileURLWithPath: fm.currentDirectoryPath)
        candidates.append(cwdURL.appendingPathComponent("Resources/NetworkDoctor/\(name)"))

        // Also check relative to executable for `.build/release/PulseBar`
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        candidates.append(execDir.appendingPathComponent("../../Resources/NetworkDoctor/\(name)"))

        for url in candidates {
            let standardized = url.standardizedFileURL.path
            if fm.fileExists(atPath: standardized) {
                return standardized
            }
        }
        return nil
    }

    // MARK: - Actions

    func startDiagnose() {
        guard !isRunning else { return }
        pendingConfirmation = nil
        reportFeedback = nil
        shouldHighlightRepair = false

        guard let script = scriptPath(named: "diagnose.sh") else {
            overallState = .fail
            overallBadgeText = "缺少脚本"
            statusMessage = "未找到内置诊断脚本 Resources/NetworkDoctor/diagnose.sh"
            appendLog("[异常] 缺少内置诊断脚本，请通过 ./scripts/build_app.sh 重新打包。")
            return
        }

        userStopped = false
        resetLogsForRun()
        isRunning = true
        isPrivilegedTask = false
        cards = Self.makeInitialCards(running: true)
        overallState = .running
        overallBadgeText = "体检中..."
        progress = 5
        statusMessage = "正在全面诊断网络、DNS、代理、时间与根证书（免密码，约 10 秒）..."

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [script]

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        currentProcess = proc

        do {
            try proc.run()
        } catch {
            currentProcess = nil
            isRunning = false
            overallState = .fail
            overallBadgeText = "启动失败"
            appendLog("[异常] 无法启动检测脚本：\(error.localizedDescription)")
            return
        }

        let readHandle = pipe.fileHandleForReading
        readQueue.async { [weak self] in
            while true {
                let data = readHandle.availableData
                if data.isEmpty { break }
                Task { @MainActor [weak self] in
                    self?.processIncomingData(data)
                }
            }
            proc.waitUntilExit()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.flushByteBuffer()
                self.currentProcess = nil
                self.isRunning = false
                self.isPrivilegedTask = false
                self.refreshBackupState()

                if self.userStopped {
                    self.overallState = .idle
                    self.overallBadgeText = "已停止"
                    self.progress = 0
                    self.statusMessage = "已手动停止本次网络检测"
                    self.appendLog("[提示] 用户已手动停止本次检测。")
                    return
                }

                self.progress = 100
                if let saved = self.archiveReport(prefix: "PulseBar网络诊断报告") {
                    self.appendLog("")
                    self.appendLog("[信息] 诊断日志已归档至 ~/Library/Logs/PulseBar/\((saved as NSString).lastPathComponent)")
                }
            }
        }
    }

    func stopRunningTask() {
        guard isRunning, !isPrivilegedTask, let proc = currentProcess, proc.isRunning else { return }
        userStopped = true
        proc.terminate()
    }

    func requestRepair() {
        guard !isRunning else { return }
        pendingConfirmation = .repair
    }

    func requestRestore() {
        guard !isRunning, hasBackup else { return }
        pendingConfirmation = .restore
    }

    func cancelConfirmation() {
        pendingConfirmation = nil
    }

    func confirmRepair() {
        pendingConfirmation = nil
        guard !isRunning else { return }
        reportFeedback = nil
        shouldHighlightRepair = false

        guard let script = scriptPath(named: "repair.sh") else {
            overallState = .fail
            overallBadgeText = "缺少脚本"
            appendLog("[异常] 缺少内置修复脚本 Resources/NetworkDoctor/repair.sh。")
            return
        }

        let args = [
            "--backup-dir", backupDirectoryPath,
            "--owner-uid", "\(getuid())",
            "--owner-gid", "\(getgid())"
        ]
        runPrivilegedScript(
            scriptPath: script,
            arguments: args,
            reportPrefix: "PulseBar一键修复报告",
            actionTitle: "修复",
            prompt: "PulseBar 网络医生需要管理员权限来按需清理失效代理、智能修复 DNS、校准系统时间并补齐受信任根证书。"
        )
    }

    func confirmRestore() {
        pendingConfirmation = nil
        guard !isRunning, let restoreDir = activeRestoreBackupDirectory() else { return }
        reportFeedback = nil

        guard let script = scriptPath(named: "restore.sh") else {
            overallState = .fail
            overallBadgeText = "缺少脚本"
            appendLog("[异常] 缺少内置还原脚本 Resources/NetworkDoctor/restore.sh。")
            return
        }

        runPrivilegedScript(
            scriptPath: script,
            arguments: ["--backup-dir", restoreDir],
            reportPrefix: "PulseBar还原备份报告",
            actionTitle: "还原",
            prompt: "PulseBar 网络医生需要管理员权限来还原修复前的 DNS 与代理配置。"
        )
    }

    private func runPrivilegedScript(
        scriptPath: String,
        arguments: [String],
        reportPrefix: String,
        actionTitle: String,
        prompt: String
    ) {
        resetLogsForRun()
        isRunning = true
        isPrivilegedTask = true
        cards = Self.makeInitialCards(running: true)
        overallState = .running
        overallBadgeText = "等待授权..."
        progress = 5
        statusMessage = "请在系统弹窗中输入 Mac 开机密码以授权\(actionTitle)..."

        privilegedRunner.runScript(
            at: scriptPath,
            arguments: arguments,
            prompt: prompt,
            onChunk: { [weak self] chunk in
                guard let self else { return }
                self.overallBadgeText = "\(actionTitle)中..."
                self.processIncomingData(chunk)
            },
            onCompletion: { [weak self] status, stderrMsg, cancelled, launchError in
                guard let self else { return }
                self.flushByteBuffer()
                self.isRunning = false
                self.isPrivilegedTask = false
                self.refreshBackupState()

                if let launchError {
                    self.overallState = .fail
                    self.overallBadgeText = "启动失败"
                    self.statusMessage = "无法调用管理员授权"
                    self.appendLog("[异常] 无法调用管理员授权：\(launchError.localizedDescription)")
                    return
                }

                if cancelled {
                    self.cards = Self.makeInitialCards(running: false)
                    self.overallState = .idle
                    self.overallBadgeText = "已取消"
                    self.progress = 0
                    self.statusMessage = "已取消管理员授权，未对系统做任何修改"
                    self.appendLog("[提示] 已取消管理员密码授权，系统配置未被改动。")
                    return
                }

                if status != 0 && self.plainLogLines.isEmpty {
                    self.overallState = .fail
                    self.overallBadgeText = "授权失败"
                    self.statusMessage = "未能完成管理员提权执行"
                    self.appendLog("[失败] 提权执行异常：\(stderrMsg)")
                    return
                }

                self.progress = 100
                if let saved = self.archiveReport(prefix: reportPrefix) {
                    self.appendLog("")
                    self.appendLog("[信息] \(actionTitle)日志已归档至 ~/Library/Logs/PulseBar/\((saved as NSString).lastPathComponent)")
                }
            }
        )
    }

    func openTestWebpage() {
        if let url = URL(string: "https://www.baidu.com") {
            NSWorkspace.shared.open(url)
        }
    }

    func copyLogsToClipboard() {
        guard !plainLogLines.isEmpty else {
            flashFeedback("暂无可复制日志")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(formattedReportContent(), forType: .string)
        flashFeedback("已复制")
    }

    func exportReportWithSavePanel() {
        guard !plainLogLines.isEmpty else {
            flashFeedback("暂无可导出日志")
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let defaultName = "PulseBar网络报告_\(formatter.string(from: Date())).txt"

        let panel = NSSavePanel()
        panel.title = "导出网络诊断报告"
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        if let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            panel.directoryURL = downloadsURL
        }

        isPresentingPanel = true
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        isPresentingPanel = false

        guard response == .OK, let targetURL = panel.url else { return }

        do {
            try formattedReportContent().write(to: targetURL, atomically: true, encoding: .utf8)
            lastReportPath = targetURL.path
            flashFeedback("已导出")
        } catch {
            flashFeedback("导出失败")
            appendLog("[失败] 导出报告失败：\(error.localizedDescription)")
        }
    }

    func revealLogsInFinder() {
        let fm = FileManager.default
        if let lastReportPath, fm.fileExists(atPath: lastReportPath) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: lastReportPath)])
            return
        }
        try? fm.createDirectory(atPath: logsDirectoryPath, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: logsDirectoryPath))
    }

    func clearLogs() {
        guard !isRunning else { return }
        pendingConfirmation = nil
        shouldHighlightRepair = false
        reportFeedback = nil
        cards = Self.makeInitialCards(running: false)
        overallState = .idle
        overallBadgeText = "待检测"
        progress = 0
        statusMessage = "日志已清空，随时可重新执行「一键检测」或「一键修复」"
        resetLogsForRun()
        appendWelcomeMessage()
    }

    func abortActiveTask() {
        if let proc = currentProcess, proc.isRunning {
            userStopped = true
            proc.terminate()
        }
        if privilegedRunner.isRunning {
            privilegedRunner.terminate()
        }
        privilegedRunner.cleanup()
    }

    // MARK: - Structured Protocol & UTF-8 Line Buffering

    private func resetLogsForRun() {
        rawByteBuffer.removeAll(keepingCapacity: true)
        plainLogLines.removeAll(keepingCapacity: true)
        logEntries.removeAll(keepingCapacity: true)
    }

    private func appendWelcomeMessage() {
        appendLog("PulseBar 网络医生 · 内置 MacNetworkDoctor v1.3 引擎")
        appendLog("[信息] 「一键检测」：纯只读检查（免密码），快速定位 Wi-Fi/DNS/死代理/时间/10张官方根证书问题。")
        appendLog("[信息] 「一键修复」：保留可用代理与内网 DNS，仅修复异常项；首次修复前自动建立多服务原始备份。")
        appendLog("[信息] 「还原备份」：支持随时恢复首次修复前的原始 DNS 与代理配置。")
    }

    private static let maxDisplayedLogEntries = 1_200

    private func processIncomingData(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        rawByteBuffer.append(chunk)
        let newline = UInt8(ascii: "\n")

        var pendingBatch: [DoctorLogEntry] = []

        while let idx = rawByteBuffer.firstIndex(of: newline) {
            let lineData = rawByteBuffer[rawByteBuffer.startIndex..<idx]
            rawByteBuffer.removeSubrange(rawByteBuffer.startIndex...idx)
            if let entry = handleLine(decodeLine(Data(lineData)), deferLogAppend: true) {
                pendingBatch.append(entry)
            }
        }

        if !pendingBatch.isEmpty {
            logEntries.append(contentsOf: pendingBatch)
            if logEntries.count > Self.maxDisplayedLogEntries {
                logEntries.removeFirst(logEntries.count - Self.maxDisplayedLogEntries)
            }
        }
    }

    private func flushByteBuffer() {
        guard !rawByteBuffer.isEmpty else { return }
        let line = decodeLine(rawByteBuffer)
        rawByteBuffer.removeAll(keepingCapacity: false)
        _ = handleLine(line, deferLogAppend: false)
    }

    private func decodeLine(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        var text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        if text.hasSuffix("\r") {
            text.removeLast()
        }
        return text
    }

    @discardableResult
    private func handleLine(_ line: String, deferLogAppend: Bool = false) -> DoctorLogEntry? {
        if line.hasPrefix("@@PROGRESS|") {
            let parts = line.components(separatedBy: "|")
            if parts.count >= 3 {
                progress = min(max(Double(parts[1]) ?? progress, 0), 100)
                statusMessage = parts[2...].joined(separator: "|")
            }
            return nil
        }

        if line.hasPrefix("@@STATUS|") {
            let parts = line.components(separatedBy: "|")
            if parts.count >= 4 {
                let key = parts[1]
                let state = DoctorCheckState(rawValue: parts[2]) ?? .idle
                let label = parts[3...].joined(separator: "|")
                if let idx = cards.firstIndex(where: { $0.key == key }) {
                    cards[idx].state = state
                    cards[idx].label = label
                }
            }
            return nil
        }

        if line.hasPrefix("@@SUMMARY|") {
            let parts = line.components(separatedBy: "|")
            if parts.count >= 3 {
                let state = DoctorCheckState(rawValue: parts[1]) ?? .idle
                overallState = state
                switch state {
                case .ok: overallBadgeText = "网络健康"
                case .warn: overallBadgeText = "发现风险"
                case .fail: overallBadgeText = "发现异常"
                case .running: overallBadgeText = "执行中"
                case .idle: overallBadgeText = "已完成"
                }
                statusMessage = parts[2...].joined(separator: "|")
                shouldHighlightRepair = (state == .warn || state == .fail)
            }
            return nil
        }

        let entry = makeLogEntry(line)
        if !deferLogAppend {
            logEntries.append(entry)
            if logEntries.count > Self.maxDisplayedLogEntries {
                logEntries.removeFirst(logEntries.count - Self.maxDisplayedLogEntries)
            }
        }
        return entry
    }

    private func appendLog(_ line: String) {
        let entry = makeLogEntry(line)
        logEntries.append(entry)
        if logEntries.count > Self.maxDisplayedLogEntries {
            logEntries.removeFirst(logEntries.count - Self.maxDisplayedLogEntries)
        }
    }

    private func makeLogEntry(_ line: String) -> DoctorLogEntry {
        plainLogLines.append(line)
        let kind: DoctorLogKind
        if line.hasPrefix("[正常]") || line.hasPrefix("[成功]") {
            kind = .ok
        } else if line.hasPrefix("[警告]") || line.hasPrefix("[提示]") {
            kind = .warn
        } else if line.hasPrefix("[异常]") || line.hasPrefix("[失败]") {
            kind = .fail
        } else if line.hasPrefix("[信息]") {
            kind = .info
        } else if line.hasPrefix("====") || line.hasPrefix("[") {
            kind = .section
        } else {
            kind = .plain
        }
        return DoctorLogEntry(text: line, kind: kind)
    }

    // MARK: - Privacy Redaction & Report Saving

    private func redactReport(_ text: String) -> String {
        var out = text
        let patterns: [(String, String)] = [
            ("(Current (?:Wi-Fi|AirPort) Network:\\s*).+", "$1[已脱敏]"),
            ("\\b((?:10|192\\.168|172\\.(?:1[6-9]|2[0-9]|3[01]))(?:\\.[0-9]{1,3}){1,2})\\.[0-9]{1,3}\\b", "$1.***"),
            ("(代理:\\s*)[^:\\s]+(:[0-9]+)", "$1[已脱敏]$2")
        ]
        for (pattern, replacement) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(out.startIndex..., in: out)
                out = regex.stringByReplacingMatches(in: out, options: [], range: range, withTemplate: replacement)
            }
        }
        return out
    }

    private func formattedReportContent() -> String {
        let raw = plainLogLines.joined(separator: "\n") + "\n"
        return redactReports ? redactReport(raw) : raw
    }

    private func flashFeedback(_ text: String) {
        reportFeedback = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.reportFeedback == text {
                self?.reportFeedback = nil
            }
        }
    }

    /// Mainstream macOS practice: silently archive diagnostic logs in ~/Library/Logs/PulseBar with rotation.
    @discardableResult
    private func archiveReport(prefix: String) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: logsDirectoryPath, withIntermediateDirectories: true)
        } catch {
            flashFeedback("归档失败")
            return nil
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let fileName = "\(prefix)_\(formatter.string(from: Date())).txt"
        let filePath = (logsDirectoryPath as NSString).appendingPathComponent(fileName)

        do {
            try formattedReportContent().write(toFile: filePath, atomically: true, encoding: .utf8)
            lastReportPath = filePath
            pruneArchivedLogs(in: logsDirectoryPath, keepingLatest: Self.maxArchivedReports)
            flashFeedback("已归档日志")
            return filePath
        } catch {
            flashFeedback("归档失败")
            return nil
        }
    }

    private func pruneArchivedLogs(in directoryPath: String, keepingLatest limit: Int) {
        let fm = FileManager.default
        let dirURL = URL(fileURLWithPath: directoryPath)
        guard let items = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let logFiles = items.filter { $0.pathExtension.lowercased() == "txt" }
        guard logFiles.count > limit else { return }

        let sorted = logFiles.sorted { lhs, rhs in
            let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return d1 > d2
        }

        for staleURL in sorted.dropFirst(limit) {
            try? fm.removeItem(at: staleURL)
        }
    }

    private static func makeInitialCards(running: Bool) -> [DoctorCheckCard] {
        let state: DoctorCheckState = running ? .running : .idle
        let label = running ? "检测中..." : "待检测"
        return [
            DoctorCheckCard(key: "wifi", title: "Wi-Fi / IP", icon: "wifi", state: state, label: label),
            DoctorCheckCard(key: "net", title: "外网连通", icon: "globe.asia.australia", state: state, label: label),
            DoctorCheckCard(key: "dns", title: "DNS 解析", icon: "signpost.right.and.left", state: state, label: label),
            DoctorCheckCard(key: "proxy", title: "系统代理", icon: "arrow.triangle.branch", state: state, label: label),
            DoctorCheckCard(key: "time", title: "系统时间", icon: "clock.badge.checkmark", state: state, label: label),
            DoctorCheckCard(key: "https", title: "HTTPS / 证书", icon: "lock.shield", state: state, label: label)
        ]
    }
}
