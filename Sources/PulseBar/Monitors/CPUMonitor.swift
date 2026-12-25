import Darwin
import Foundation

final class CPUMonitor: @unchecked Sendable {
    private struct CoreTicks {
        let user: UInt32
        let system: UInt32
        let idle: UInt32
        let nice: UInt32
    }

    private var previousTicks: [CoreTicks] = []

    init() {
        _ = readCurrentTicks().map { previousTicks = $0 }
    }

    func resetBaseline() {
        previousTicks = readCurrentTicks() ?? []
    }

    func sample(includePerCore: Bool = true) -> CPUMetrics {
        guard let currentTicks = readCurrentTicks(), !currentTicks.isEmpty else {
            return CPUMetrics()
        }

        guard previousTicks.count == currentTicks.count else {
            previousTicks = currentTicks
            return CPUMetrics(
                totalUsage: 0,
                userUsage: 0,
                systemUsage: 0,
                idleUsage: 100,
                perCoreUsage: Array(repeating: 0, count: currentTicks.count),
                coreCount: currentTicks.count
            )
        }

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalIdle: UInt64 = 0
        var totalNice: UInt64 = 0
        var perCore: [Double] = []
        if includePerCore {
            perCore.reserveCapacity(currentTicks.count)
        }

        for i in 0..<currentTicks.count {
            let prev = previousTicks[i]
            let curr = currentTicks[i]

            let dUser = UInt64(curr.user &- prev.user)
            let dSystem = UInt64(curr.system &- prev.system)
            let dIdle = UInt64(curr.idle &- prev.idle)
            let dNice = UInt64(curr.nice &- prev.nice)

            totalUser += dUser
            totalSystem += dSystem
            totalIdle += dIdle
            totalNice += dNice

            if includePerCore {
                let coreTotal = dUser + dSystem + dIdle + dNice
                if coreTotal > 0 {
                    let busy = Double(dUser + dSystem + dNice) / Double(coreTotal) * 100.0
                    perCore.append(min(max(busy, 0), 100))
                } else {
                    perCore.append(0)
                }
            }
        }

        previousTicks = currentTicks

        let sumAll = totalUser + totalSystem + totalIdle + totalNice
        guard sumAll > 0 else {
            return CPUMetrics(
                totalUsage: 0,
                userUsage: 0,
                systemUsage: 0,
                idleUsage: 100,
                perCoreUsage: perCore,
                coreCount: currentTicks.count
            )
        }

        let userPct = Double(totalUser + totalNice) / Double(sumAll) * 100.0
        let sysPct = Double(totalSystem) / Double(sumAll) * 100.0
        let idlePct = Double(totalIdle) / Double(sumAll) * 100.0
        let totalPct = min(max(userPct + sysPct, 0), 100)

        return CPUMetrics(
            totalUsage: totalPct,
            userUsage: min(max(userPct, 0), 100),
            systemUsage: min(max(sysPct, 0), 100),
            idleUsage: min(max(idlePct, 0), 100),
            perCoreUsage: perCore,
            coreCount: currentTicks.count
        )
    }

    private func readCurrentTicks() -> [CoreTicks]? {
        var cpuCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &cpuInfoCount
        )

        guard kr == KERN_SUCCESS, let info = cpuInfo else {
            return nil
        }

        defer {
            let size = vm_size_t(cpuInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let stride = Int(CPU_STATE_MAX)
        var result: [CoreTicks] = []
        result.reserveCapacity(Int(cpuCount))

        for core in 0..<Int(cpuCount) {
            let base = core * stride
            let user = UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            let nice = UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            result.append(CoreTicks(user: user, system: system, idle: idle, nice: nice))
        }

        return result
    }
}
