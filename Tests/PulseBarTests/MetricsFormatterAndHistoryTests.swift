import XCTest
@testable import PulseBarCore

final class MetricsFormatterAndHistoryTests: XCTestCase {
    func testDecimalBytesFormattingAcrossScales() {
        XCTAssertEqual(MetricFormatter.decimalBytes(0), "0 B")
        XCTAssertEqual(MetricFormatter.decimalBytes(512), "512 B")
        XCTAssertEqual(MetricFormatter.decimalBytes(450_000), "450 KB")
        XCTAssertEqual(MetricFormatter.decimalBytes(12_300_000), "12.3 MB")
        XCTAssertEqual(MetricFormatter.decimalBytes(7_200_000_000), "7.2 GB")
        XCTAssertEqual(MetricFormatter.decimalBytes(1_500_000_000_000), "1.50 TB")
    }

    func testBinaryBytesFormattingAcrossScales() {
        XCTAssertEqual(MetricFormatter.binaryBytes(0), "0 B")
        XCTAssertEqual(MetricFormatter.binaryBytes(1_024), "1.0 KB")
        XCTAssertEqual(MetricFormatter.binaryBytes(1_048_576 * 5), "5.0 MB")
        XCTAssertEqual(MetricFormatter.binaryBytes(1_073_741_824 * 16), "16.00 GB")
    }

    func testCompactSpeedAndParts() {
        XCTAssertEqual(MetricFormatter.compactSpeedParts(-100).number, "0")
        XCTAssertEqual(MetricFormatter.compactSpeedParts(-100).unit, "B")

        let kb = MetricFormatter.compactSpeedParts(12_698) // ~12.4 KB/s
        XCTAssertEqual(kb.number, "12.4")
        XCTAssertEqual(kb.unit, "K")

        let mb = MetricFormatter.compactSpeedParts(1_572_864) // 1.5 MB/s
        XCTAssertEqual(mb.number, "1.5")
        XCTAssertEqual(mb.unit, "M")

        let gb = MetricFormatter.compactSpeedParts(2_147_483_648) // 2.0 GB/s
        XCTAssertEqual(gb.number, "2.0")
        XCTAssertEqual(gb.unit, "G")
    }

    func testTemperatureFormattingCelsiusAndFahrenheit() {
        XCTAssertEqual(MetricFormatter.temperature(nil, unit: .celsius), "-- °C")
        XCTAssertEqual(MetricFormatter.temperature(nil, unit: .celsius, compact: true), "--°")
        XCTAssertEqual(MetricFormatter.temperature(42.6, unit: .celsius), "42.6°C")
        XCTAssertEqual(MetricFormatter.temperature(42.6, unit: .celsius, compact: true), "43°C")
        XCTAssertEqual(MetricFormatter.temperature(0.0, unit: .fahrenheit), "32.0°F")
        XCTAssertEqual(MetricFormatter.temperature(100.0, unit: .fahrenheit, compact: true), "212°F")
    }

    func testCompactPercentClamping() {
        XCTAssertEqual(MetricFormatter.compactPercent(-5), " 0%")
        XCTAssertEqual(MetricFormatter.compactPercent(42.4), "42%")
        XCTAssertEqual(MetricFormatter.compactPercent(99.6), "100%")
        XCTAssertEqual(MetricFormatter.compactPercent(150), "100%")
    }

    func testUptimeFormatting() {
        XCTAssertEqual(MetricFormatter.uptimeString(30), "1分钟")
        XCTAssertEqual(MetricFormatter.uptimeString(3600 * 3 + 60 * 15), "3时 15分")
        XCTAssertEqual(MetricFormatter.uptimeString(86400 * 2 + 3600 * 5), "2天 5时")
    }

    func testMetricHistoryRingBufferEviction() {
        var history = MetricHistory()
        for i in 1...80 {
            var snap = MetricsSnapshot()
            snap.cpu.totalUsage = Double(i)
            snap.temperature.cpuCelsius = Double(30 + i)
            snap.memory.totalBytes = 100
            snap.memory.usedBytes = UInt64(i)
            snap.network.downloadBytesPerSec = Double(i * 100)
            snap.network.uploadBytesPerSec = Double(i * 50)
            history.append(snap)
        }

        XCTAssertEqual(history.cpu.count, MetricHistory.maxSamples)
        XCTAssertEqual(history.cpu.first, 21.0)
        XCTAssertEqual(history.cpu.last, 80.0)
        XCTAssertEqual(history.temperature.count, MetricHistory.maxSamples)
        XCTAssertEqual(history.downloadSpeed.last, 8000.0)
        XCTAssertEqual(history.uploadSpeed.last, 4000.0)
    }

    func testUsagePercentHandlesZeroTotalSafely() {
        let zeroMem = MemoryMetrics(totalBytes: 0, usedBytes: 100)
        XCTAssertEqual(zeroMem.usagePercent, 0)

        let zeroDisk = DiskMetrics(totalBytes: 0, usedBytes: 100, availableBytes: 0)
        XCTAssertEqual(zeroDisk.usagePercent, 0)
    }
}
