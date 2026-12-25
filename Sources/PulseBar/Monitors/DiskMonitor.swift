import Foundation
import IOKit

final class DiskMonitor: @unchecked Sendable {
    private var cachedCapacity: (volumeName: String, total: UInt64, available: UInt64, used: UInt64)?
    private var lastCapacitySampleTime: TimeInterval = 0
    private let capacityRefreshInterval: TimeInterval = 30.0

    private var previousIO: (readBytes: UInt64, writeBytes: UInt64, uptime: TimeInterval)?

    init() {
        _ = sample(includeIO: false, forceCapacityRefresh: true)
    }

    func resetBaseline() {
        previousIO = nil
    }

    func sample(includeIO: Bool = true, forceCapacityRefresh: Bool = false) -> DiskMetrics {
        let now = ProcessInfo.processInfo.systemUptime

        if forceCapacityRefresh || cachedCapacity == nil || (now - lastCapacitySampleTime) >= capacityRefreshInterval {
            cachedCapacity = readRootVolumeCapacity()
            lastCapacitySampleTime = now
        }

        var readPerSec: Double = 0
        var writePerSec: Double = 0

        if includeIO {
            if let currentIO = readDiskIOBytes() {
                if let prev = previousIO {
                    let dt = now - prev.uptime
                    if dt > 0.1 {
                        if currentIO.read >= prev.readBytes {
                            readPerSec = Double(currentIO.read - prev.readBytes) / dt
                        }
                        if currentIO.write >= prev.writeBytes {
                            writePerSec = Double(currentIO.write - prev.writeBytes) / dt
                        }
                    }
                }
                previousIO = (currentIO.read, currentIO.write, now)
            }
        } else {
            previousIO = nil
        }

        let cap = cachedCapacity ?? ("Macintosh HD", 0, 0, 0)
        return DiskMetrics(
            volumeName: cap.volumeName,
            mountPoint: "/",
            totalBytes: cap.total,
            usedBytes: cap.used,
            availableBytes: cap.available,
            readBytesPerSec: readPerSec,
            writeBytesPerSec: writePerSec
        )
    }

    private func readRootVolumeCapacity() -> (volumeName: String, total: UInt64, available: UInt64, used: UInt64) {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]

        guard let values = try? url.resourceValues(forKeys: keys) else {
            return ("Macintosh HD", 0, 0, 0)
        }

        let name = values.volumeName ?? "Macintosh HD"
        let total = UInt64(max(0, values.volumeTotalCapacity ?? 0))

        let available: UInt64
        if let important = values.volumeAvailableCapacityForImportantUsage, important >= 0 {
            available = UInt64(important)
        } else if let plain = values.volumeAvailableCapacity, plain >= 0 {
            available = UInt64(plain)
        } else {
            available = 0
        }

        let used = total > available ? (total - available) : 0
        return (name, total, available, used)
    }

    private func readDiskIOBytes() -> (read: UInt64, write: UInt64)? {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else { return nil }
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            guard let prop = IORegistryEntryCreateCFProperty(
                service,
                "Statistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            if let readNum = prop["Bytes (Read)"] as? NSNumber {
                totalRead &+= readNum.uint64Value
            }
            if let writeNum = prop["Bytes (Write)"] as? NSNumber {
                totalWrite &+= writeNum.uint64Value
            }
        }

        return (totalRead, totalWrite)
    }
}
