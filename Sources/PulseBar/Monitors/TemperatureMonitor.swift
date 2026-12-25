import Darwin
import Foundation
import IOKit

/// Dual-channel temperature monitor supporting both Apple Silicon (arm64) and Intel (x86_64) Macs (macOS 13+):
/// - Apple Silicon: Primary IOHIDEventSystemClient (cached service handles) + lazy AppleSMC fallback.
/// - Intel Macs: Primary AppleSMC (exact 80-byte raw-buffer kernel ABI + cached key metadata) + IOHID fallback.
final class TemperatureMonitor: @unchecked Sendable {
    enum DetailMode: Sendable {
        case cpuOnly      // Menu bar / Overview: only poll CPU core sensors
        case allSensors   // Sensors tab: poll all hardware thermal groups
    }

    private var hidReader: IOHIDTemperatureReader?
    private var smcReader: AppleSMCReader?
    private var cachedMetrics = TemperatureMetrics()
    private var lastSampleUptime: TimeInterval = 0
    private var lastMode: DetailMode = .cpuOnly

    func sample(mode: DetailMode = .allSensors, force: Bool = false) -> TemperatureMetrics {
        let now = ProcessInfo.processInfo.systemUptime
        let minInterval: TimeInterval = (mode == .cpuOnly) ? 3.0 : 2.0

        if !force,
           cachedMetrics.cpuCelsius != nil,
           !(mode == .allSensors && lastMode == .cpuOnly),
           (now - lastSampleUptime) < minInterval {
            return cachedMetrics
        }

        let cpuOnly = (mode == .cpuOnly)

        #if arch(x86_64)
        // Intel Macs expose CPU/GPU/SSD/Battery sensors via AppleSMC; if running x86_64 under Rosetta 2
        // on Apple Silicon, AppleSMC lacks Intel CPU keys so we cleanly fall through to IOHID.
        let smcReadings = getSMCReader().readTemperatures(cpuOnly: cpuOnly)
        if Self.hasPrimaryCPUSensors(smcReadings) {
            let result = buildMetrics(from: smcReadings, source: "AppleSMC")
            cachedMetrics = result
            lastSampleUptime = now
            lastMode = mode
            return result
        }

        let hidReadings = getHIDReader().readSensors(cpuOnly: cpuOnly)
        if Self.hasPrimaryCPUSensors(hidReadings) {
            let result = buildMetrics(from: hidReadings, source: "IOHID")
            cachedMetrics = result
            lastSampleUptime = now
            lastMode = mode
            return result
        }

        if !smcReadings.isEmpty {
            let result = buildMetrics(from: smcReadings, source: "AppleSMC")
            cachedMetrics = result
            lastSampleUptime = now
            lastMode = mode
            return result
        }
        #else
        // Apple Silicon Macs expose fine-grained thermal sensors via IOHIDEventSystemClient
        let hidReadings = getHIDReader().readSensors(cpuOnly: cpuOnly)
        if Self.hasPrimaryCPUSensors(hidReadings) {
            let result = buildMetrics(from: hidReadings, source: "IOHID")
            cachedMetrics = result
            lastSampleUptime = now
            lastMode = mode
            return result
        }

        let smcReadings = getSMCReader().readTemperatures(cpuOnly: cpuOnly)
        if !smcReadings.isEmpty {
            let result = buildMetrics(from: smcReadings, source: "AppleSMC")
            cachedMetrics = result
            lastSampleUptime = now
            lastMode = mode
            return result
        }

        if !hidReadings.isEmpty {
            let result = buildMetrics(from: hidReadings, source: "IOHID")
            cachedMetrics = result
            lastSampleUptime = now
            lastMode = mode
            return result
        }
        #endif

        let unavailable = TemperatureMetrics(
            cpuCelsius: nil,
            cpuMaxCelsius: nil,
            source: "不可用",
            groups: [],
            sensors: []
        )
        cachedMetrics = unavailable
        lastSampleUptime = now
        lastMode = mode
        return unavailable
    }

    private func getHIDReader() -> IOHIDTemperatureReader {
        if let hidReader { return hidReader }
        let created = IOHIDTemperatureReader()
        hidReader = created
        return created
    }

    private func getSMCReader() -> AppleSMCReader {
        if let smcReader { return smcReader }
        let created = AppleSMCReader()
        smcReader = created
        return created
    }

    private func buildMetrics(from rawReadings: [SensorReading], source: String) -> TemperatureMetrics {
        var groupedByName: [String: (sum: Double, count: Int, category: ThermalCategory)] = [:]
        groupedByName.reserveCapacity(rawReadings.count)

        for reading in rawReadings {
            if let existing = groupedByName[reading.name] {
                groupedByName[reading.name] = (existing.sum + reading.celsius, existing.count + 1, existing.category)
            } else {
                groupedByName[reading.name] = (reading.celsius, 1, reading.category)
            }
        }

        let sensors = groupedByName.map { name, info in
            SensorReading(
                name: name,
                celsius: info.sum / Double(info.count),
                category: info.category
            )
        }.sorted { $0.name < $1.name }

        var categoryBuckets: [ThermalCategory: [Double]] = [:]
        for sensor in sensors {
            categoryBuckets[sensor.category, default: []].append(sensor.celsius)
        }

        let groups: [ThermalGroup] = ThermalCategory.allCases.compactMap { category in
            guard let vals = categoryBuckets[category], !vals.isEmpty else { return nil }
            let avg = vals.reduce(0, +) / Double(vals.count)
            let peak = vals.max() ?? avg
            return ThermalGroup(
                category: category,
                averageCelsius: avg,
                maxCelsius: peak,
                sensorCount: vals.count
            )
        }

        let coreTemps = (categoryBuckets[.cpuPerformance] ?? []) + (categoryBuckets[.cpuEfficiency] ?? [])
        let primaryPool: [Double]
        if !coreTemps.isEmpty {
            primaryPool = coreTemps
        } else if let socTemps = categoryBuckets[.soc], !socTemps.isEmpty {
            primaryPool = socTemps
        } else if let pmuTemps = categoryBuckets[.pmu], !pmuTemps.isEmpty {
            primaryPool = pmuTemps
        } else {
            // Never report Battery or SSD temperature as headline CPU temperature
            primaryPool = []
        }

        let cpuAvg: Double? = primaryPool.isEmpty ? nil : (primaryPool.reduce(0, +) / Double(primaryPool.count))
        let cpuMax: Double? = primaryPool.max()

        return TemperatureMetrics(
            cpuCelsius: cpuAvg,
            cpuMaxCelsius: cpuMax,
            source: source,
            groups: groups,
            sensors: sensors
        )
    }

    private static func hasPrimaryCPUSensors(_ readings: [SensorReading]) -> Bool {
        readings.contains { reading in
            switch reading.category {
            case .cpuPerformance, .cpuEfficiency, .soc, .pmu:
                return true
            case .gpu, .ssd, .battery, .other:
                return false
            }
        }
    }
}

// MARK: - Channel 1: Apple Silicon IOHIDEventSystemClient (Cached Service Registry)

private final class IOHIDTemperatureReader {
    private struct CachedService {
        let service: CFTypeRef
        let name: String
        let category: ThermalCategory
    }

    private typealias CreateClientFn = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatchingFn = @convention(c) (CFTypeRef, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloatValueFn = @convention(c) (CFTypeRef, Int32) -> Double

    private static let kIOHIDEventTypeTemperature: Int64 = 15
    private static let kIOHIDEventFieldTemperatureLevel: Int32 = 15 << 16

    private var dlHandle: UnsafeMutableRawPointer?
    private var client: CFTypeRef?
    private var copyServicesFn: CopyServicesFn?
    private var copyPropertyFn: CopyPropertyFn?
    private var copyEventFn: CopyEventFn?
    private var getFloatValueFn: GetFloatValueFn?

    private var allCachedServices: [CachedService] = []
    private var cpuCachedServices: [CachedService] = []
    private var lastDiscoveryUptime: TimeInterval = 0
    private let rediscoveryInterval: TimeInterval = 300.0

    init() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return
        }
        self.dlHandle = handle

        guard let create: CreateClientFn = loadSymbol(handle, "IOHIDEventSystemClientCreate"),
              let setMatching: SetMatchingFn = loadSymbol(handle, "IOHIDEventSystemClientSetMatching"),
              let copyServices: CopyServicesFn = loadSymbol(handle, "IOHIDEventSystemClientCopyServices"),
              let copyProperty: CopyPropertyFn = loadSymbol(handle, "IOHIDServiceClientCopyProperty"),
              let copyEvent: CopyEventFn = loadSymbol(handle, "IOHIDServiceClientCopyEvent"),
              let getFloat: GetFloatValueFn = loadSymbol(handle, "IOHIDEventGetFloatValue"),
              let hidClient = create(kCFAllocatorDefault)?.takeRetainedValue() else {
            return
        }

        let matching: [String: Any] = [
            "PrimaryUsagePage": 0xff00,
            "PrimaryUsage": 5
        ]
        setMatching(hidClient, matching as CFDictionary)

        self.client = hidClient
        self.copyServicesFn = copyServices
        self.copyPropertyFn = copyProperty
        self.copyEventFn = copyEvent
        self.getFloatValueFn = getFloat
    }

    deinit {
        allCachedServices.removeAll()
        cpuCachedServices.removeAll()
        client = nil
        if let dlHandle {
            dlclose(dlHandle)
        }
    }

    func readSensors(cpuOnly: Bool) -> [SensorReading] {
        guard let copyEventFn, let getFloatValueFn else { return [] }

        let now = ProcessInfo.processInfo.systemUptime
        if allCachedServices.isEmpty || (now - lastDiscoveryUptime) >= rediscoveryInterval {
            discoverServices()
            lastDiscoveryUptime = now
        }

        let targets = (cpuOnly && !cpuCachedServices.isEmpty) ? cpuCachedServices : allCachedServices
        guard !targets.isEmpty else { return [] }

        var readings: [SensorReading] = []
        readings.reserveCapacity(targets.count)

        for entry in targets {
            guard let event = copyEventFn(entry.service, Self.kIOHIDEventTypeTemperature, 0, 0)?.takeRetainedValue() else {
                continue
            }
            let temp = getFloatValueFn(event, Self.kIOHIDEventFieldTemperatureLevel)
            guard temp.isFinite, temp > 5.0, temp < 125.0 else { continue }
            readings.append(SensorReading(name: entry.name, celsius: temp, category: entry.category))
        }

        return readings
    }

    private func discoverServices() {
        guard let client,
              let copyServicesFn,
              let copyPropertyFn,
              let copyEventFn,
              let getFloatValueFn,
              let servicesCF = copyServicesFn(client)?.takeRetainedValue() else {
            return
        }

        let count = CFArrayGetCount(servicesCF)
        var discovered: [CachedService] = []
        discovered.reserveCapacity(count)

        for idx in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(servicesCF, idx) else { continue }
            let service = Unmanaged<CFTypeRef>.fromOpaque(rawPtr).takeUnretainedValue()

            guard let name = copyPropertyFn(service, "Product" as CFString)?.takeRetainedValue() as? String else {
                continue
            }
            if name.localizedCaseInsensitiveContains("tcal") {
                continue
            }
            guard let event = copyEventFn(service, Self.kIOHIDEventTypeTemperature, 0, 0)?.takeRetainedValue() else {
                continue
            }
            let temp = getFloatValueFn(event, Self.kIOHIDEventFieldTemperatureLevel)
            guard temp.isFinite, temp > 5.0, temp < 125.0 else { continue }

            let category = Self.classify(sensorName: name)
            discovered.append(CachedService(service: service, name: name, category: category))
        }

        allCachedServices = discovered

        let coreOnly = discovered.filter { $0.category == .cpuPerformance || $0.category == .cpuEfficiency }
        if !coreOnly.isEmpty {
            cpuCachedServices = coreOnly
        } else {
            let socOnly = discovered.filter { $0.category == .soc }
            cpuCachedServices = socOnly.isEmpty ? discovered : socOnly
        }
    }

    private func loadSymbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String) -> T? {
        guard let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    private static func classify(sensorName: String) -> ThermalCategory {
        let lower = sensorName.lowercased()
        if lower.hasPrefix("pacc") || lower.contains("p-core") {
            return .cpuPerformance
        } else if lower.hasPrefix("eacc") || lower.contains("e-core") {
            return .cpuEfficiency
        } else if lower.contains("soc") || lower.hasPrefix("pmgr") {
            return .soc
        } else if lower.hasPrefix("gpu") {
            return .gpu
        } else if lower.contains("nand") || lower.contains("ssd") {
            return .ssd
        } else if lower.contains("battery") {
            return .battery
        } else if lower.hasPrefix("pmu") {
            return .pmu
        } else {
            return .other
        }
    }
}

// MARK: - Channel 2: AppleSMC Reader (Exact 80-Byte Kernel ABI for Intel x86_64 & Apple Silicon arm64)

private final class AppleSMCReader {
    private struct CachedSMCKey {
        let name: String
        let fourCC: UInt32
        let dataSize: UInt32
        let dataType: String
        let category: ThermalCategory
    }

    // Exact byte offsets of Apple's C `SMCKeyData_t` (total 80 bytes on both x86_64 and arm64):
    //   0..3   : UInt32 key
    //   28..31 : UInt32 keyInfo.dataSize
    //   32..35 : UInt32 keyInfo.dataType
    //   40     : UInt8  result
    //   42     : UInt8  data8 (command: 9 = kSMCGetKeyInfo, 5 = kSMCReadKey)
    //   48..79 : UInt8[32] bytes
    private static let smcStructSize = 80
    private static let offsetKey = 0
    private static let offsetDataSize = 28
    private static let offsetDataType = 32
    private static let offsetResult = 40
    private static let offsetCommand = 42
    private static let offsetBytes = 48

    private var connection: io_connect_t = 0
    private var isOpen = false
    private var discoveredAllKeys: [CachedSMCKey] = []
    private var discoveredCPUKeys: [CachedSMCKey] = []
    private var hasDiscovered = false

    private static let candidateKeys: [(key: String, label: String, category: ThermalCategory)] = [
        // Intel Mac CPU Die / Proximity / PECI / Per-Core keys
        ("TC0D", "CPU Die (TC0D)", .cpuPerformance),
        ("TC0P", "CPU Proximity (TC0P)", .cpuPerformance),
        ("TC0E", "CPU Core E (TC0E)", .cpuPerformance),
        ("TC0F", "CPU Core F (TC0F)", .cpuPerformance),
        ("TCXC", "PECI CPU (TCXC)", .cpuPerformance),
        ("TCXc", "PECI CPU (TCXc)", .cpuPerformance),
        ("TC0C", "CPU Core 0 (TC0C)", .cpuPerformance),
        ("TC1C", "CPU Core 1 (TC1C)", .cpuPerformance),
        ("TC2C", "CPU Core 2 (TC2C)", .cpuPerformance),
        ("TC3C", "CPU Core 3 (TC3C)", .cpuPerformance),
        ("TC4C", "CPU Core 4 (TC4C)", .cpuPerformance),
        ("TC5C", "CPU Core 5 (TC5C)", .cpuPerformance),
        ("TC6C", "CPU Core 6 (TC6C)", .cpuPerformance),
        ("TC7C", "CPU Core 7 (TC7C)", .cpuPerformance),
        ("TC8C", "CPU Core 8 (TC8C)", .cpuPerformance),
        ("TCSA", "PECI SA (TCSA)", .soc),
        ("TC0H", "CPU Heatsink (TC0H)", .soc),
        // Intel Mac GPU keys
        ("TG0D", "GPU Die (TG0D)", .gpu),
        ("TG0P", "GPU Proximity (TG0P)", .gpu),
        ("TG0H", "GPU Heatsink (TG0H)", .gpu),
        ("TG1D", "GPU 2 Die (TG1D)", .gpu),
        ("TCGC", "PECI GPU (TCGC)", .gpu),
        // Intel / Shared SSD & Storage keys
        ("TH0x", "SSD (TH0x)", .ssd),
        ("TH0a", "SSD A (TH0a)", .ssd),
        ("TH0b", "SSD B (TH0b)", .ssd),
        ("TH0A", "SSD A (TH0A)", .ssd),
        ("TH0B", "SSD B (TH0B)", .ssd),
        ("TH0P", "SSD Proximity (TH0P)", .ssd),
        // Battery keys (Intel & Apple Silicon)
        ("TB0T", "Battery (TB0T)", .battery),
        ("TB1T", "Battery 1 (TB1T)", .battery),
        ("TB2T", "Battery 2 (TB2T)", .battery),
        // Apple Silicon SMC backup keys (M1 / M2 / M3 / M4)
        ("Tp09", "CPU P-Core (Tp09)", .cpuPerformance),
        ("Tp0T", "CPU P-Core (Tp0T)", .cpuPerformance),
        ("Tp01", "CPU P-Core (Tp01)", .cpuPerformance),
        ("Tp05", "CPU P-Core (Tp05)", .cpuPerformance),
        ("Tp0D", "CPU P-Core (Tp0D)", .cpuPerformance),
        ("Tp0H", "CPU P-Core (Tp0H)", .cpuPerformance),
        ("Tp0L", "CPU P-Core (Tp0L)", .cpuPerformance),
        ("Tp0P", "CPU P-Core (Tp0P)", .cpuPerformance),
        ("Tp0X", "CPU P-Core (Tp0X)", .cpuPerformance),
        ("Tp0b", "CPU P-Core (Tp0b)", .cpuPerformance),
        ("Te05", "CPU E-Core (Te05)", .cpuEfficiency),
        ("Te0L", "CPU E-Core (Te0L)", .cpuEfficiency),
        ("Te0P", "CPU E-Core (Te0P)", .cpuEfficiency),
        ("Te0S", "CPU E-Core (Te0S)", .cpuEfficiency),
        ("Tg05", "GPU (Tg05)", .gpu),
        ("Tg0D", "GPU (Tg0D)", .gpu),
        ("Tg0L", "GPU (Tg0L)", .gpu),
        ("Tg0T", "GPU (Tg0T)", .gpu)
    ]

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        if IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS {
            isOpen = true
        }
    }

    deinit {
        if isOpen {
            IOServiceClose(connection)
        }
    }

    func readTemperatures(cpuOnly: Bool) -> [SensorReading] {
        guard isOpen else { return [] }

        if !hasDiscovered {
            discoverValidKeys()
            hasDiscovered = true
        }

        let targets = (cpuOnly && !discoveredCPUKeys.isEmpty) ? discoveredCPUKeys : discoveredAllKeys
        guard !targets.isEmpty else { return [] }

        var readings: [SensorReading] = []
        readings.reserveCapacity(targets.count)

        for key in targets {
            if let temp = readCachedKey(key), temp.isFinite, temp > 5.0, temp < 125.0 {
                readings.append(SensorReading(name: key.name, celsius: temp, category: key.category))
            }
        }
        return readings
    }

    private func discoverValidKeys() {
        var found: [CachedSMCKey] = []

        for item in Self.candidateKeys {
            guard let fourCC = Self.fourCharCode(item.key),
                  let info = queryKeyInfo(fourCC: fourCC) else {
                continue
            }
            let cached = CachedSMCKey(
                name: item.label,
                fourCC: fourCC,
                dataSize: info.dataSize,
                dataType: info.dataType,
                category: item.category
            )
            if let temp = readCachedKey(cached), temp.isFinite, temp > 5.0, temp < 125.0 {
                found.append(cached)
            }
        }

        discoveredAllKeys = found
        let cpuOnly = found.filter { $0.category == .cpuPerformance || $0.category == .cpuEfficiency }
        if !cpuOnly.isEmpty {
            discoveredCPUKeys = cpuOnly
        } else {
            let socOnly = found.filter { $0.category == .soc }
            discoveredCPUKeys = socOnly.isEmpty ? found : socOnly
        }
    }

    private func queryKeyInfo(fourCC: UInt32) -> (dataSize: UInt32, dataType: String)? {
        var input = [UInt8](repeating: 0, count: Self.smcStructSize)
        Self.writeUInt32(fourCC, into: &input, at: Self.offsetKey)
        input[Self.offsetCommand] = 9 // kSMCGetKeyInfo

        guard let output = callSMC(input) else { return nil }
        let dataSize = Self.readUInt32(from: output, at: Self.offsetDataSize)
        let dataTypeRaw = Self.readUInt32(from: output, at: Self.offsetDataType)
        guard dataSize > 0 else { return nil }

        let dataType = Self.decodeFourCharCode(dataTypeRaw)
        guard dataType == "flt " || dataType == "sp78" || dataType == "fpe2" else {
            return nil
        }
        return (dataSize, dataType)
    }

    private func readCachedKey(_ key: CachedSMCKey) -> Double? {
        var input = [UInt8](repeating: 0, count: Self.smcStructSize)
        Self.writeUInt32(key.fourCC, into: &input, at: Self.offsetKey)
        Self.writeUInt32(key.dataSize, into: &input, at: Self.offsetDataSize)
        input[Self.offsetCommand] = 5 // kSMCReadKey

        guard let output = callSMC(input) else { return nil }
        let b0 = output[Self.offsetBytes]
        let b1 = output[Self.offsetBytes + 1]

        switch key.dataType {
        case "flt ":
            guard key.dataSize >= 4 else { return nil }
            let rawBits = Self.readUInt32(from: output, at: Self.offsetBytes)
            return Double(Float(bitPattern: rawBits))
        case "sp78":
            guard key.dataSize >= 2 else { return nil }
            let signed = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
            return Double(signed) / 256.0
        case "fpe2":
            guard key.dataSize >= 2 else { return nil }
            let raw = (UInt16(b0) << 8) | UInt16(b1)
            return Double(raw) / 4.0
        default:
            return nil
        }
    }

    private func callSMC(_ input: [UInt8]) -> [UInt8]? {
        var output = [UInt8](repeating: 0, count: Self.smcStructSize)
        var outputSize = Self.smcStructSize

        let kr = input.withUnsafeBytes { inPtr in
            output.withUnsafeMutableBytes { outPtr in
                IOConnectCallStructMethod(
                    connection,
                    2, // kSMCHandleYPCEvent
                    inPtr.baseAddress,
                    Self.smcStructSize,
                    outPtr.baseAddress,
                    &outputSize
                )
            }
        }

        guard kr == KERN_SUCCESS, output[Self.offsetResult] == 0 else {
            return nil
        }
        return output
    }

    private static func writeUInt32(_ value: UInt32, into buffer: inout [UInt8], at offset: Int) {
        var copy = value
        withUnsafeBytes(of: &copy) { src in
            for i in 0..<4 {
                buffer[offset + i] = src[i]
            }
        }
    }

    private static func readUInt32(from buffer: [UInt8], at offset: Int) -> UInt32 {
        buffer.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
    }

    private static func fourCharCode(_ string: String) -> UInt32? {
        let utf8 = Array(string.utf8)
        guard utf8.count == 4 else { return nil }
        return (UInt32(utf8[0]) << 24)
            | (UInt32(utf8[1]) << 16)
            | (UInt32(utf8[2]) << 8)
            | UInt32(utf8[3])
    }

    private static func decodeFourCharCode(_ value: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}
