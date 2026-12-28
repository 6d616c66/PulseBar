import Foundation
import IOKit

/// Reads native MacBook battery health, cycle count, live power wattage, and adapter info
/// directly from IOKit `AppleSmartBattery` with zero subprocess overhead.
final class BatteryMonitor: @unchecked Sendable {
    private var cached = BatteryMetrics()
    private var lastSampleUptime: TimeInterval = 0
    private let refreshInterval: TimeInterval = 5.0

    func sample(force: Bool = false) -> BatteryMetrics {
        let now = ProcessInfo.processInfo.systemUptime
        if !force, lastSampleUptime > 0, (now - lastSampleUptime) < refreshInterval {
            return cached
        }

        let next = readSmartBattery()
        cached = next
        lastSampleUptime = now
        return next
    }

    private func readSmartBattery() -> BatteryMetrics {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else {
            return BatteryMetrics(isPresent: false)
        }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = propsRef?.takeRetainedValue() as? [String: Any] else {
            return BatteryMetrics(isPresent: false)
        }

        let currentCap = (dict["CurrentCapacity"] as? NSNumber)?.intValue ?? 0
        let maxCap = max(1, (dict["MaxCapacity"] as? NSNumber)?.intValue ?? 100)
        let chargePercent = min(max(Int((Double(currentCap) / Double(maxCap) * 100.0).rounded()), 0), 100)

        let designCap = (dict["DesignCapacity"] as? NSNumber)?.doubleValue ?? 0
        let rawMaxCap = (dict["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
            ?? (dict["NominalChargeCapacity"] as? NSNumber)?.doubleValue
            ?? 0
        let healthPercent: Double? = (designCap > 0 && rawMaxCap > 0)
            ? min(max((rawMaxCap / designCap) * 100.0, 0), 100)
            : nil

        let cycleCount = (dict["CycleCount"] as? NSNumber)?.intValue ?? 0
        let isCharging = (dict["IsCharging"] as? NSNumber)?.boolValue ?? false
        let externalConnected = (dict["ExternalConnected"] as? NSNumber)?.boolValue ?? false

        // Voltage (mV) * signed Amperage (mA) / 1e6 -> Watts (+ charging, - discharging)
        let voltageMV = (dict["Voltage"] as? NSNumber)?.doubleValue ?? 0
        let rawAmpNum = (dict["InstantAmperage"] as? NSNumber) ?? (dict["Amperage"] as? NSNumber)
        let signedAmpMA: Int64 = rawAmpNum.map { Int64(bitPattern: $0.uint64Value) } ?? 0
        let powerWatts = (voltageMV * Double(signedAmpMA)) / 1_000_000.0

        var adapterWatts: Int? = nil
        if let adapterDict = dict["AdapterDetails"] as? [String: Any],
           let watts = (adapterDict["Watts"] as? NSNumber)?.intValue, watts > 0 {
            adapterWatts = watts
        }

        var timeRemaining: Int? = nil
        if isCharging {
            if let ttf = (dict["AvgTimeToFull"] as? NSNumber)?.intValue, ttf > 0, ttf < 60_000 {
                timeRemaining = ttf
            }
        } else if !externalConnected {
            if let tte = (dict["AvgTimeToEmpty"] as? NSNumber)?.intValue, tte > 0, tte < 60_000 {
                timeRemaining = tte
            }
        }

        var tempC: Double? = nil
        if let rawTemp = (dict["Temperature"] as? NSNumber)?.doubleValue, rawTemp > 0 {
            let c = rawTemp / 100.0
            if c > 0 && c < 100 { tempC = c }
        }

        return BatteryMetrics(
            isPresent: true,
            chargePercent: chargePercent,
            healthPercent: healthPercent,
            cycleCount: cycleCount,
            isCharging: isCharging,
            externalConnected: externalConnected,
            powerWatts: powerWatts,
            adapterWatts: adapterWatts,
            timeRemainingMinutes: timeRemaining,
            temperatureCelsius: tempC
        )
    }
}
