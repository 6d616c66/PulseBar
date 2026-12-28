import Foundation

enum MemoryPressureLevel: String, Sendable {
    case normal = "正常"
    case warning = "偏高"
    case critical = "吃紧"
}

struct CPUMetrics: Sendable {
    var totalUsage: Double = 0
    var userUsage: Double = 0
    var systemUsage: Double = 0
    var idleUsage: Double = 100
    var perCoreUsage: [Double] = []
    var coreCount: Int = ProcessInfo.processInfo.processorCount
}

struct SensorReading: Identifiable, Sendable {
    var id: String { name }
    let name: String
    let celsius: Double
    let category: ThermalCategory
}

enum ThermalCategory: String, CaseIterable, Sendable {
    case cpuPerformance = "CPU 性能核"
    case cpuEfficiency = "CPU 能效核"
    case soc = "SoC 芯片"
    case gpu = "GPU"
    case ssd = "SSD 闪存"
    case pmu = "PMU 电源"
    case battery = "电池"
    case other = "其他"
}

struct ThermalGroup: Identifiable, Sendable {
    var id: String { category.rawValue }
    let category: ThermalCategory
    let averageCelsius: Double
    let maxCelsius: Double
    let sensorCount: Int
}

struct TemperatureMetrics: Sendable {
    var cpuCelsius: Double? = nil
    var cpuMaxCelsius: Double? = nil
    var source: String = "检测中"
    var groups: [ThermalGroup] = []
    var sensors: [SensorReading] = []
}

struct MemoryMetrics: Sendable {
    var totalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    var usedBytes: UInt64 = 0
    var appBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var compressedBytes: UInt64 = 0
    var cachedBytes: UInt64 = 0
    var freeBytes: UInt64 = 0
    var swapUsedBytes: UInt64 = 0
    var swapTotalBytes: UInt64 = 0
    var pressureLevel: MemoryPressureLevel = .normal

    var usagePercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes) * 100.0, 0), 100)
    }
}

struct DiskMetrics: Sendable {
    var volumeName: String = "Macintosh HD"
    var mountPoint: String = "/"
    var totalBytes: UInt64 = 0
    var usedBytes: UInt64 = 0
    var availableBytes: UInt64 = 0
    var readBytesPerSec: Double = 0
    var writeBytesPerSec: Double = 0

    var usagePercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes) * 100.0, 0), 100)
    }
}

struct NetworkMetrics: Sendable {
    var uploadBytesPerSec: Double = 0
    var downloadBytesPerSec: Double = 0
    var sessionUploadedBytes: UInt64 = 0
    var sessionDownloadedBytes: UInt64 = 0
    var primaryInterface: String = "—"
    var localIPAddress: String? = nil
    var activeInterfaces: [String] = []
}

struct SystemInfoMetrics: Sendable {
    var uptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    var loadAverage1m: Double = 0
    var loadAverage5m: Double = 0
    var loadAverage15m: Double = 0
}

struct MetricsSnapshot: Sendable {
    var timestamp: Date = Date()
    var cpu: CPUMetrics = CPUMetrics()
    var temperature: TemperatureMetrics = TemperatureMetrics()
    var memory: MemoryMetrics = MemoryMetrics()
    var disk: DiskMetrics = DiskMetrics()
    var network: NetworkMetrics = NetworkMetrics()
    var system: SystemInfoMetrics = SystemInfoMetrics()
}

struct MetricHistory: Sendable {
    static let maxSamples = 60

    var cpu: [Double] = []
    var temperature: [Double] = []
    var memory: [Double] = []
    var downloadSpeed: [Double] = []
    var uploadSpeed: [Double] = []

    mutating func append(_ snapshot: MetricsSnapshot) {
        Self.push(snapshot.cpu.totalUsage, into: &cpu)
        if let temp = snapshot.temperature.cpuCelsius {
            Self.push(temp, into: &temperature)
        }
        Self.push(snapshot.memory.usagePercent, into: &memory)
        Self.push(snapshot.network.downloadBytesPerSec, into: &downloadSpeed)
        Self.push(snapshot.network.uploadBytesPerSec, into: &uploadSpeed)
    }

    private static func push(_ value: Double, into array: inout [Double]) {
        array.append(value)
        if array.count > maxSamples {
            array.removeFirst(array.count - maxSamples)
        }
    }
}

enum MetricFormatter {
    /// Fixed-width friendly compact speed string for the menu bar, e.g. " 12.4K", "  1.2M", "  512B"
    static func compactSpeed(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value < 1_000 {
            return String(format: "%4.0fB", value)
        } else if value < 1_000_000 {
            let kb = value / 1_024.0
            if kb < 10 {
                return String(format: "%4.1fK", kb)
            } else if kb < 100 {
                return String(format: "%4.1fK", kb)
            } else {
                return String(format: "%4.0fK", kb)
            }
        } else if value < 1_000_000_000 {
            let mb = value / 1_048_576.0
            if mb < 100 {
                return String(format: "%4.1fM", mb)
            } else {
                return String(format: "%4.0fM", mb)
            }
        } else {
            let gb = value / 1_073_741_824.0
            return String(format: "%4.1fG", gb)
        }
    }

    /// Detailed speed string for popover, e.g. "1.24 MB/s"
    static func detailedSpeed(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value < 1_024 {
            return String(format: "%.0f B/s", value)
        } else if value < 1_048_576 {
            return String(format: "%.1f KB/s", value / 1_024.0)
        } else if value < 1_073_741_824 {
            return String(format: "%.2f MB/s", value / 1_048_576.0)
        } else {
            return String(format: "%.2f GB/s", value / 1_073_741_824.0)
        }
    }

    /// Human-readable byte capacity in binary (GiB/MiB) for RAM & traffic
    static func binaryBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value < 1_024 {
            return "\(bytes) B"
        } else if value < 1_048_576 {
            return String(format: "%.1f KB", value / 1_024.0)
        } else if value < 1_073_741_824 {
            return String(format: "%.1f MB", value / 1_048_576.0)
        } else if value < 1_099_511_627_776 {
            return String(format: "%.2f GB", value / 1_073_741_824.0)
        } else {
            return String(format: "%.2f TB", value / 1_099_511_627_776.0)
        }
    }

    /// Decimal byte capacity (B/KB/MB/GB/TB) matching macOS Finder for Disk sizes & Cleaner
    static func decimalBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value < 1_000 {
            return "\(bytes) B"
        } else if value < 1_000_000 {
            return String(format: "%.0f KB", value / 1_000.0)
        } else if value < 1_000_000_000 {
            return String(format: "%.1f MB", value / 1_000_000.0)
        } else if value < 1_000_000_000_000 {
            return String(format: "%.1f GB", value / 1_000_000_000.0)
        } else {
            return String(format: "%.2f TB", value / 1_000_000_000_000.0)
        }
    }

    static func temperature(_ celsius: Double?, unit: TemperatureUnit, compact: Bool = false) -> String {
        guard let celsius else { return compact ? "--°" : "-- °C" }
        switch unit {
        case .celsius:
            return compact
                ? String(format: "%2.0f°C", celsius.rounded())
                : String(format: "%.1f°C", celsius)
        case .fahrenheit:
            let f = celsius * 9.0 / 5.0 + 32.0
            return compact
                ? String(format: "%3.0f°F", f.rounded())
                : String(format: "%.1f°F", f)
        }
    }

    /// Splits compact speed into numeric part and unit part for refined typographic hierarchy in the menu bar.
    static func compactSpeedParts(_ bytesPerSecond: Double) -> (number: String, unit: String) {
        let value = max(0, bytesPerSecond)
        if value < 1_000 {
            return (String(format: "%.0f", value), "B")
        } else if value < 1_000_000 {
            let kb = value / 1_024.0
            if kb < 100 {
                return (String(format: "%.1f", kb), "K")
            } else {
                return (String(format: "%.0f", kb), "K")
            }
        } else if value < 1_000_000_000 {
            let mb = value / 1_048_576.0
            if mb < 100 {
                return (String(format: "%.1f", mb), "M")
            } else {
                return (String(format: "%.0f", mb), "M")
            }
        } else {
            let gb = value / 1_073_741_824.0
            return (String(format: "%.1f", gb), "G")
        }
    }

    static func uptimeString(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(max(0, seconds)) / 60
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return "\(days)天 \(hours)时"
        } else if hours > 0 {
            return "\(hours)时 \(minutes)分"
        } else {
            return "\(max(1, minutes))分钟"
        }
    }

    static func compactPercent(_ percent: Double) -> String {
        let clamped = min(max(percent.rounded(), 0), 99)
        if percent >= 99.5 {
            return "100%"
        }
        return String(format: "%2.0f%%", clamped)
    }
}
