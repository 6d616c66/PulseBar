import Darwin
import Foundation

/// Lightweight zero-subprocess process monitor backed by BSD `libproc`.
/// Intended to be polled ONLY while the Overview popover is visible (0% idle cost).
final class ProcessMonitor: @unchecked Sendable {
    private var previousCPUTimeNS: [Int32: UInt64] = [:]
    private var lastSampleUptime: TimeInterval = 0
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64
    private var pidBuffer: [pid_t] = [pid_t](repeating: 0, count: 1024)

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        self.timebaseNumer = UInt64(max(info.numer, 1))
        self.timebaseDenom = UInt64(max(info.denom, 1))
    }

    func resetBaseline() {
        previousCPUTimeNS.removeAll(keepingCapacity: true)
        lastSampleUptime = 0
    }

    func sample(topCount: Int = 5) -> ProcessMetrics {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = lastSampleUptime > 0 ? (now - lastSampleUptime) : 0

        let bytesNeeded = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard bytesNeeded > 0 else { return ProcessMetrics() }

        let estimatedCount = Int(bytesNeeded) / MemoryLayout<pid_t>.stride + 64
        if pidBuffer.count < estimatedCount {
            pidBuffer = [pid_t](repeating: 0, count: estimatedCount)
        }

        let actualBytes = proc_listpids(
            UInt32(PROC_ALL_PIDS),
            0,
            &pidBuffer,
            Int32(pidBuffer.count * MemoryLayout<pid_t>.stride)
        )
        guard actualBytes > 0 else { return ProcessMetrics() }

        let pidCount = Int(actualBytes) / MemoryLayout<pid_t>.stride
        var nextCPUTimeNS: [Int32: UInt64] = [:]
        nextCPUTimeNS.reserveCapacity(pidCount)

        var entries: [ProcessUsageEntry] = []
        entries.reserveCapacity(min(pidCount, 512))

        let taskInfoSize = Int32(MemoryLayout<proc_taskinfo>.stride)
        var nameBuf = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)

        for i in 0..<pidCount {
            let pid = pidBuffer[i]
            guard pid > 0 else { continue }

            var taskInfo = proc_taskinfo()
            let res = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskInfoSize)
            guard res == taskInfoSize else { continue }

            let totalMach = taskInfo.pti_total_user &+ taskInfo.pti_total_system
            let totalNS = (totalMach / timebaseDenom) &* timebaseNumer
            nextCPUTimeNS[pid] = totalNS

            var cpuPct = 0.0
            if dt > 0.1, let prevNS = previousCPUTimeNS[pid], totalNS >= prevNS {
                let deltaSec = Double(totalNS - prevNS) / 1_000_000_000.0
                cpuPct = max(0, (deltaSec / dt) * 100.0)
            }

            let rss = taskInfo.pti_resident_size
            guard cpuPct >= 0.1 || rss >= 8_388_608 else { continue }

            let nameLen = proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            let name = nameLen > 0 ? String(cString: nameBuf) : "PID \(pid)"
            entries.append(
                ProcessUsageEntry(
                    pid: pid,
                    name: name,
                    cpuPercent: cpuPct,
                    memoryBytes: rss
                )
            )
        }

        previousCPUTimeNS = nextCPUTimeNS
        lastSampleUptime = now

        let byCPU = entries
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(topCount)
            .map { $0 }

        let byMem = entries
            .sorted { $0.memoryBytes > $1.memoryBytes }
            .prefix(topCount)
            .map { $0 }

        return ProcessMetrics(topByCPU: byCPU, topByMemory: byMem)
    }

    /// Gracefully sends SIGTERM to a user-space process, refusing critical system PIDs and self.
    static func terminateProcess(pid: Int32) -> Bool {
        guard pid > 100, pid != getpid() else { return false }
        return kill(pid, SIGTERM) == 0
    }
}
