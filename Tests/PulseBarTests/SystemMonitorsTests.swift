import XCTest
@testable import PulseBarCore

final class SystemMonitorsTests: XCTestCase {
    func testCPUMonitorSamplingAndPerCoreToggle() {
        let monitor = CPUMonitor()
        Thread.sleep(forTimeInterval: 0.15)

        let full = monitor.sample(includePerCore: true)
        XCTAssertGreaterThan(full.coreCount, 0)
        XCTAssertEqual(full.perCoreUsage.count, full.coreCount)
        XCTAssertGreaterThanOrEqual(full.totalUsage, 0)
        XCTAssertLessThanOrEqual(full.totalUsage, 100)

        Thread.sleep(forTimeInterval: 0.1)
        let compact = monitor.sample(includePerCore: false)
        XCTAssertTrue(compact.perCoreUsage.isEmpty)
        XCTAssertGreaterThanOrEqual(compact.totalUsage, 0)
        XCTAssertLessThanOrEqual(compact.totalUsage, 100)

        monitor.resetBaseline()
    }

    func testMemoryMonitorConsistency() {
        let monitor = MemoryMonitor()
        let sampleNoSwap = monitor.sample(includeSwap: false)
        XCTAssertEqual(sampleNoSwap.totalBytes, ProcessInfo.processInfo.physicalMemory)
        XCTAssertGreaterThan(sampleNoSwap.usedBytes, 0)
        XCTAssertLessThanOrEqual(sampleNoSwap.usedBytes, sampleNoSwap.totalBytes)
        XCTAssertEqual(sampleNoSwap.swapUsedBytes, 0)
        XCTAssertGreaterThan(sampleNoSwap.usagePercent, 0)
        XCTAssertLessThanOrEqual(sampleNoSwap.usagePercent, 100)

        let sampleWithSwap = monitor.sample(includeSwap: true)
        XCTAssertEqual(sampleWithSwap.totalBytes, sampleNoSwap.totalBytes)
    }

    func testDiskMonitorRootVolumeCapacity() {
        let monitor = DiskMonitor()
        let sample = monitor.sample(includeIO: false, forceCapacityRefresh: true)
        XCTAssertGreaterThan(sample.totalBytes, 0)
        XCTAssertEqual(sample.usedBytes + sample.availableBytes, sample.totalBytes)
        XCTAssertEqual(sample.readBytesPerSec, 0)
        XCTAssertEqual(sample.writeBytesPerSec, 0)

        let sampleWithIO = monitor.sample(includeIO: true, forceCapacityRefresh: false)
        XCTAssertGreaterThanOrEqual(sampleWithIO.readBytesPerSec, 0)
        XCTAssertGreaterThanOrEqual(sampleWithIO.writeBytesPerSec, 0)
    }

    func testNetworkMonitor64BitCounters() {
        let monitor = NetworkMonitor()
        Thread.sleep(forTimeInterval: 0.15)
        let sampleAll = monitor.sample(includeIPInfo: true, scope: .allPhysical)
        XCTAssertGreaterThanOrEqual(sampleAll.downloadBytesPerSec, 0)
        XCTAssertGreaterThanOrEqual(sampleAll.uploadBytesPerSec, 0)

        Thread.sleep(forTimeInterval: 0.1)
        let samplePrimary = monitor.sample(includeIPInfo: true, scope: .primaryOnly)
        XCTAssertGreaterThanOrEqual(samplePrimary.downloadBytesPerSec, 0)
        XCTAssertGreaterThanOrEqual(samplePrimary.uploadBytesPerSec, 0)
        monitor.resetBaseline()
    }

    func testBatteryMonitorReading() {
        let monitor = BatteryMonitor()
        let sample = monitor.sample(force: true)
        if sample.isPresent {
            XCTAssertGreaterThanOrEqual(sample.chargePercent, 0)
            XCTAssertLessThanOrEqual(sample.chargePercent, 100)
            XCTAssertGreaterThanOrEqual(sample.cycleCount, 0)
            if let health = sample.healthPercent {
                XCTAssertGreaterThan(health, 10)
                XCTAssertLessThanOrEqual(health, 120)
            }
        }
    }

    func testProcessMonitorAndTerminationSafety() {
        let monitor = ProcessMonitor()
        _ = monitor.sample(topCount: 5)
        Thread.sleep(forTimeInterval: 0.15)
        let sample = monitor.sample(topCount: 5)

        XCTAssertFalse(sample.topByMemory.isEmpty)
        XCTAssertLessThanOrEqual(sample.topByMemory.count, 5)
        XCTAssertLessThanOrEqual(sample.topByCPU.count, 5)

        // Verify memory ordering descending
        if sample.topByMemory.count >= 2 {
            XCTAssertGreaterThanOrEqual(sample.topByMemory[0].memoryBytes, sample.topByMemory[1].memoryBytes)
        }

        // Protected PIDs (launchd=1, low kernel PIDs, and self) MUST be refused
        XCTAssertFalse(ProcessMonitor.terminateProcess(pid: 1))
        XCTAssertFalse(ProcessMonitor.terminateProcess(pid: 50))
        XCTAssertFalse(ProcessMonitor.terminateProcess(pid: getpid()))

        monitor.resetBaseline()
    }

    func testTemperatureMonitorDualChannelAndModeUpgrade() {
        let monitor = TemperatureMonitor()
        let cpuOnly = monitor.sample(mode: .cpuOnly, force: true)

        if let cpuTemp = cpuOnly.cpuCelsius {
            XCTAssertGreaterThan(cpuTemp, 10.0)
            XCTAssertLessThan(cpuTemp, 120.0)
            XCTAssertTrue(cpuOnly.source == "IOHID" || cpuOnly.source == "AppleSMC")
        }

        // Upgrading from cpuOnly -> allSensors must bypass throttle cache and return >= sensor count
        let all = monitor.sample(mode: .allSensors, force: false)
        XCTAssertGreaterThanOrEqual(all.sensors.count, cpuOnly.sensors.count)
    }
}
