import Foundation

enum MemoryPressureLevel: String, Sendable {
    case normal = "正常"
    case warning = "偏高"
    case critical = "吃紧"

    func localized(_ lang: ResolvedLanguage) -> String {
        switch (self, lang) {
        case (.normal, .zh): return "正常"
        case (.warning, .zh): return "偏高"
        case (.critical, .zh): return "吃紧"
        case (.normal, .en): return "Normal"
        case (.warning, .en): return "Elevated"
        case (.critical, .en): return "Critical"
        }
    }
}

enum NetworkSpeedUnit: String, CaseIterable, Identifiable, Sendable {
    case bytesPerSecond = "B/s"
    case bitsPerSecond = "bps"

    var id: String { rawValue }
}

enum NetworkScopeMode: String, CaseIterable, Identifiable, Sendable {
    case allPhysical = "all"
    case primaryOnly = "primary"

    var id: String { rawValue }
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

    func localized(_ lang: ResolvedLanguage) -> String {
        guard lang == .en else { return rawValue }
        switch self {
        case .cpuPerformance: return "CPU P-Core"
        case .cpuEfficiency: return "CPU E-Core"
        case .soc: return "SoC Die"
        case .gpu: return "GPU"
        case .ssd: return "SSD NAND"
        case .pmu: return "PMU Power"
        case .battery: return "Battery"
        case .other: return "Other"
        }
    }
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

struct BatteryMetrics: Sendable {
    var isPresent: Bool = false
    var chargePercent: Int = 0
    var healthPercent: Double? = nil
    var cycleCount: Int = 0
    var isCharging: Bool = false
    var externalConnected: Bool = false
    var powerWatts: Double = 0
    var adapterWatts: Int? = nil
    var timeRemainingMinutes: Int? = nil
    var temperatureCelsius: Double? = nil
}

struct ProcessUsageEntry: Identifiable, Sendable {
    var id: Int32 { pid }
    let pid: Int32
    let name: String
    let cpuPercent: Double
    let memoryBytes: UInt64
}

struct ProcessMetrics: Sendable {
    var topByCPU: [ProcessUsageEntry] = []
    var topByMemory: [ProcessUsageEntry] = []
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
    var battery: BatteryMetrics = BatteryMetrics()
    var processes: ProcessMetrics = ProcessMetrics()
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
    static func compactSpeed(_ bytesPerSecond: Double, unit: NetworkSpeedUnit = .bytesPerSecond) -> String {
        let parts = compactSpeedParts(bytesPerSecond, unit: unit)
        return "\(parts.number)\(parts.unit)"
    }

    /// Splits compact speed into numeric part and unit part for refined typographic hierarchy in the menu bar.
    static func compactSpeedParts(
        _ bytesPerSecond: Double,
        unit: NetworkSpeedUnit = .bytesPerSecond
    ) -> (number: String, unit: String) {
        let raw = max(0, bytesPerSecond)
        switch unit {
        case .bytesPerSecond:
            if raw < 1_000 {
                return (String(format: "%.0f", raw), "B")
            } else if raw < 1_000_000 {
                let kb = raw / 1_024.0
                return kb < 100
                    ? (String(format: "%.1f", kb), "K")
                    : (String(format: "%.0f", kb), "K")
            } else if raw < 1_000_000_000 {
                let mb = raw / 1_048_576.0
                return mb < 100
                    ? (String(format: "%.1f", mb), "M")
                    : (String(format: "%.0f", mb), "M")
            } else {
                let gb = raw / 1_073_741_824.0
                return (String(format: "%.1f", gb), "G")
            }
        case .bitsPerSecond:
            let bits = raw * 8.0
            if bits < 1_000 {
                return (String(format: "%.0f", bits), "b")
            } else if bits < 1_000_000 {
                let kb = bits / 1_000.0
                return kb < 100
                    ? (String(format: "%.1f", kb), "k")
                    : (String(format: "%.0f", kb), "k")
            } else if bits < 1_000_000_000 {
                let mb = bits / 1_000_000.0
                return mb < 100
                    ? (String(format: "%.1f", mb), "m")
                    : (String(format: "%.0f", mb), "m")
            } else {
                let gb = bits / 1_000_000_000.0
                return (String(format: "%.1f", gb), "g")
            }
        }
    }

    /// Detailed speed string for popover, e.g. "1.24 MB/s" or "9.92 Mbps"
    static func detailedSpeed(_ bytesPerSecond: Double, unit: NetworkSpeedUnit = .bytesPerSecond) -> String {
        let value = max(0, bytesPerSecond)
        switch unit {
        case .bytesPerSecond:
            if value < 1_024 {
                return String(format: "%.0f B/s", value)
            } else if value < 1_048_576 {
                return String(format: "%.1f KB/s", value / 1_024.0)
            } else if value < 1_073_741_824 {
                return String(format: "%.2f MB/s", value / 1_048_576.0)
            } else {
                return String(format: "%.2f GB/s", value / 1_073_741_824.0)
            }
        case .bitsPerSecond:
            let bits = value * 8.0
            if bits < 1_000 {
                return String(format: "%.0f bps", bits)
            } else if bits < 1_000_000 {
                return String(format: "%.1f Kbps", bits / 1_000.0)
            } else if bits < 1_000_000_000 {
                return String(format: "%.2f Mbps", bits / 1_000_000.0)
            } else {
                return String(format: "%.2f Gbps", bits / 1_000_000_000.0)
            }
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

    static func uptimeString(_ seconds: TimeInterval, lang: ResolvedLanguage = .zh) -> String {
        let totalMinutes = Int(max(0, seconds)) / 60
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let minutes = totalMinutes % 60
        switch lang {
        case .zh:
            if days > 0 { return "\(days)天 \(hours)时" }
            if hours > 0 { return "\(hours)时 \(minutes)分" }
            return "\(max(1, minutes))分钟"
        case .en:
            if days > 0 { return "\(days)d \(hours)h" }
            if hours > 0 { return "\(hours)h \(minutes)m" }
            return "\(max(1, minutes))m"
        }
    }

    static func batteryTimeString(_ minutes: Int, lang: ResolvedLanguage = .zh) -> String {
        let h = minutes / 60
        let m = minutes % 60
        switch lang {
        case .zh:
            return h > 0 ? "\(h)时\(m)分" : "\(m)分钟"
        case .en:
            return h > 0 ? "\(h)h \(m)m" : "\(m)m"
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
