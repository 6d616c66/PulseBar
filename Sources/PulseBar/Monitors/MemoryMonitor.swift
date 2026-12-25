import Darwin
import Foundation

final class MemoryMonitor: @unchecked Sendable {
    private let totalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    private let pageSize: UInt64

    init() {
        var size: vm_size_t = 0
        if host_page_size(mach_host_self(), &size) == KERN_SUCCESS, size > 0 {
            self.pageSize = UInt64(size)
        } else {
            self.pageSize = 16_384
        }
    }

    func sample(includeSwap: Bool = true) -> MemoryMetrics {
        var vmStat = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            return MemoryMetrics(totalBytes: totalBytes)
        }

        // Matches macOS Activity Monitor calculation:
        // App Memory = internal - purgeable
        // Memory Used = App Memory + Wired + Compressed
        let internalPages = UInt64(vmStat.internal_page_count)
        let purgeablePages = UInt64(vmStat.purgeable_count)
        let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
        let wiredPages = UInt64(vmStat.wire_count)
        let compressedPages = UInt64(vmStat.compressor_page_count)
        let cachedPages = UInt64(vmStat.external_page_count) + purgeablePages

        let appBytes = appPages * pageSize
        let wiredBytes = wiredPages * pageSize
        let compressedBytes = compressedPages * pageSize
        let cachedBytes = cachedPages * pageSize
        let usedBytes = min(appBytes + wiredBytes + compressedBytes, totalBytes)
        let freeBytes = totalBytes > usedBytes ? (totalBytes - usedBytes) : 0

        let (swapUsed, swapTotal) = includeSwap ? readSwapUsage() : (0, 0)
        let pressure = readPressureLevel()

        return MemoryMetrics(
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            cachedBytes: cachedBytes,
            freeBytes: freeBytes,
            swapUsedBytes: swapUsed,
            swapTotalBytes: swapTotal,
            pressureLevel: pressure
        )
    }

    private func readSwapUsage() -> (used: UInt64, total: UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        return (swap.xsu_used, swap.xsu_total)
    }

    private func readPressureLevel() -> MemoryPressureLevel {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .normal
        }
        switch level {
        case 4:
            return .critical
        case 2:
            return .warning
        default:
            return .normal
        }
    }
}
