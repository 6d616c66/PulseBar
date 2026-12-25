import Darwin
import Foundation

/// Runs a shell script with macOS administrator privileges via osascript,
/// writing output to a 0700 mkdtemp directory and tailing incremental chunks safely.
@MainActor
final class PrivilegedScriptRunner {
    private var process: Process?
    private var tempDirPath: String?
    private var tempLogPath: String?
    private var readOffset: UInt64 = 0
    private var tailTimer: Timer?
    private var chunkHandler: ((Data) -> Void)?

    var isRunning: Bool {
        process?.isRunning == true
    }

    @discardableResult
    func runScript(
        at scriptPath: String,
        arguments: [String],
        prompt: String,
        onChunk: @escaping (Data) -> Void,
        onCompletion: @escaping (_ status: Int32, _ stderrMessage: String, _ cancelled: Bool, _ launchError: Error?) -> Void
    ) -> Bool {
        cleanup()

        // Create private 0700 temp directory via mkdtemp to avoid predictable /tmp symlink risks
        let template = (NSTemporaryDirectory() as NSString).appendingPathComponent("pulsebar_priv_XXXXXX")
        guard let cTemplate = strdup(template) else {
            onCompletion(-1, "mkdtemp allocation failed", false, NSError(domain: "PulseBar", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法分配临时路径"]))
            return false
        }
        defer { free(cTemplate) }

        guard let createdPtr = mkdtemp(cTemplate) else {
            onCompletion(-1, "mkdtemp failed", false, NSError(domain: "PulseBar", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法创建安全临时目录"]))
            return false
        }
        chmod(createdPtr, 0o700)
        let dirPath = String(cString: createdPtr)
        let logPath = (dirPath as NSString).appendingPathComponent("output.log")

        FileManager.default.createFile(
            atPath: logPath,
            contents: Data(),
            attributes: [.posixPermissions: NSNumber(value: 0o600)]
        )

        self.tempDirPath = dirPath
        self.tempLogPath = logPath
        self.readOffset = 0
        self.chunkHandler = onChunk

        let timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTempLog()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.tailTimer = timer

        var cmdParts = ["/bin/bash", Self.shellQuote(scriptPath)]
        cmdParts.append(contentsOf: arguments.map(Self.shellQuote))
        let shellCmd = "\(cmdParts.joined(separator: " ")) > \(Self.shellQuote(logPath)) 2>&1"

        let escapedCmd = Self.appleScriptEscape(shellCmd)
        let escapedPrompt = Self.appleScriptEscape(prompt)
        let appleScript = "do shell script \"\(escapedCmd)\" with administrator privileges with prompt \"\(escapedPrompt)\""

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", appleScript]

        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()

        proc.terminationHandler = { [weak self] finishedProc in
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(data: errData, encoding: .utf8) ?? ""
            let status = finishedProc.terminationStatus

            Task { @MainActor [weak self] in
                self?.pollTempLog()
                self?.cleanup()

                let cancelled = status != 0 && (
                    errMsg.contains("-128") ||
                    errMsg.contains("User canceled") ||
                    errMsg.contains("取消")
                )
                onCompletion(status, errMsg, cancelled, nil)
            }
        }

        self.process = proc
        do {
            try proc.run()
            return true
        } catch {
            cleanup()
            onCompletion(-1, error.localizedDescription, false, error)
            return false
        }
    }

    func terminate() {
        if let process, process.isRunning {
            process.terminate()
        }
    }

    func cleanup() {
        tailTimer?.invalidate()
        tailTimer = nil
        chunkHandler = nil
        if let tempDirPath {
            try? FileManager.default.removeItem(atPath: tempDirPath)
            self.tempDirPath = nil
            self.tempLogPath = nil
        }
        process = nil
    }

    private func pollTempLog() {
        guard let tempLogPath,
              let handle = FileHandle(forReadingAtPath: tempLogPath) else {
            return
        }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: readOffset)
            let newData = handle.readDataToEndOfFile()
            if !newData.isEmpty {
                readOffset += UInt64(newData.count)
                chunkHandler?(newData)
            }
        } catch {
            // Ignore transient read errors during log rotation/close
        }
    }

    private static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
