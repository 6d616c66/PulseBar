import XCTest
@testable import PulseBarCore

@MainActor
final class NetworkDoctorTests: XCTestCase {
    func testStructuredProtocolParsingPreservesPipes() {
        let manager = NetworkDoctorManager()

        let payload = [
            "@@PROGRESS|45|正在检查 DNS｜含竖线|保留尾部",
            "@@STATUS|proxy|fail|死代理阻塞",
            "@@STATUS|dns|ok|解析正常",
            "@@SUMMARY|warn|发现 1 项风险|请查看详情",
            "[正常] DNS 正常",
            "[异常] 发现死代理 127.0.0.1:7890"
        ].joined(separator: "\n") + "\n"

        manager.processIncomingData(Data(payload.utf8))

        XCTAssertEqual(manager.progress, 45)
        XCTAssertEqual(manager.overallState, .warn)
        XCTAssertEqual(manager.overallBadgeText, "发现风险")
        XCTAssertEqual(manager.statusMessage, "发现 1 项风险|请查看详情")
        XCTAssertTrue(manager.shouldHighlightRepair)

        let proxyCard = manager.cards.first { $0.key == "proxy" }
        XCTAssertEqual(proxyCard?.state, .fail)
        XCTAssertEqual(proxyCard?.label, "死代理阻塞")

        let dnsCard = manager.cards.first { $0.key == "dns" }
        XCTAssertEqual(dnsCard?.state, .ok)
        XCTAssertEqual(dnsCard?.label, "解析正常")

        let lastTwo = manager.logEntries.suffix(2)
        XCTAssertEqual(lastTwo.first?.kind, .ok)
        XCTAssertEqual(lastTwo.last?.kind, .fail)
    }

    func testUTF8MultiByteSplitAcrossChunks() {
        let manager = NetworkDoctorManager()
        let line = "[正常] 中文多字节边界测试：网络一切正常\n"
        let bytes = Array(line.utf8)

        // Deliberately slice in the middle of a 3-byte UTF-8 Chinese character
        let splitIdx = 11
        let part1 = Data(bytes[0..<splitIdx])
        let part2 = Data(bytes[splitIdx...])

        manager.processIncomingData(part1)
        manager.processIncomingData(part2)
        manager.flushByteBuffer()

        XCTAssertEqual(manager.logEntries.last?.text, "[正常] 中文多字节边界测试：网络一切正常")
        XCTAssertEqual(manager.logEntries.last?.kind, .ok)
    }

    func testPrivacyRedactionMasksSensitiveFieldsOnly() {
        let manager = NetworkDoctorManager()
        let sampleLog = """
        当前网络: Current Wi-Fi Network: Office_Secret_5G
        接口 en0 IPv4: 10.182.8.245, 网关: 192.168.1.1, 内网段: 172.20.4.88
        公共 DNS: 223.5.5.5, 8.8.8.8
        已启用系统 HTTP 代理: corp-proxy.internal.local:8080
        """

        let redacted = manager.redactReport(sampleLog)
        XCTAssertFalse(redacted.contains("Office_Secret_5G"))
        XCTAssertTrue(redacted.contains("Current Wi-Fi Network: [已脱敏]"))

        XCTAssertTrue(redacted.contains("10.182.8.***"))
        XCTAssertTrue(redacted.contains("192.168.1.***"))
        XCTAssertTrue(redacted.contains("172.20.4.***"))

        // Public DNS IPs must remain intact for diagnostics
        XCTAssertTrue(redacted.contains("223.5.5.5"))
        XCTAssertTrue(redacted.contains("8.8.8.8"))

        // Proxy host masked while port kept
        XCTAssertFalse(redacted.contains("corp-proxy.internal.local"))
        XCTAssertTrue(redacted.contains("代理: [已脱敏]:8080"))
    }

    func testArchivedLogRotationKeepsNewestFiles() throws {
        let manager = NetworkDoctorManager()
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("pulsebar_log_rot_\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 1...25 {
            let fileURL = tempDir.appendingPathComponent(String(format: "report_%02d.txt", i))
            try "log \(i)".write(to: fileURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.modificationDate: baseDate.addingTimeInterval(Double(i * 60))], ofItemAtPath: fileURL.path)
        }

        manager.pruneArchivedLogs(in: tempDir.path, keepingLatest: 20)

        let remaining = try fm.contentsOfDirectory(atPath: tempDir.path).sorted()
        XCTAssertEqual(remaining.count, 20)
        XCTAssertFalse(remaining.contains("report_01.txt"))
        XCTAssertFalse(remaining.contains("report_05.txt"))
        XCTAssertTrue(remaining.contains("report_06.txt"))
        XCTAssertTrue(remaining.contains("report_25.txt"))
    }

    func testLogDisplayBufferRespectsCap() {
        let manager = NetworkDoctorManager()
        var bigChunk = ""
        for i in 1...1500 {
            bigChunk += "[信息] line \(i)\n"
        }
        manager.processIncomingData(Data(bigChunk.utf8))

        XCTAssertEqual(manager.logEntries.count, NetworkDoctorManager.maxDisplayedLogEntries)
        XCTAssertEqual(manager.logEntries.last?.text, "[信息] line 1500")
    }
}
