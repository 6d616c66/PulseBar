import Darwin
import Foundation

final class NetworkMonitor: @unchecked Sendable {
    private struct InterfaceCounters {
        let ibytes: UInt64
        let obytes: UInt64
    }

    private var previousCounters: [String: InterfaceCounters] = [:]
    private var lastUptime: TimeInterval = 0
    private var sessionUploaded: UInt64 = 0
    private var sessionDownloaded: UInt64 = 0

    private var cachedIPInfo: (interface: String, ip: String?) = ("—", nil)
    private var lastIPCheckTime: TimeInterval = 0
    private var sysctlBuffer: [UInt8] = []

    init() {
        resetBaseline()
    }

    func resetBaseline() {
        previousCounters = readInterfaceCounters64()
        lastUptime = ProcessInfo.processInfo.systemUptime
    }

    func sample(includeIPInfo: Bool = true, scope: NetworkScopeMode = .allPhysical) -> NetworkMetrics {
        let now = ProcessInfo.processInfo.systemUptime
        let currentCounters = readInterfaceCounters64()

        let needsPrimaryLookup = includeIPInfo || scope == .primaryOnly
        if needsPrimaryLookup && ((now - lastIPCheckTime) >= 10.0 || cachedIPInfo.ip == nil) {
            cachedIPInfo = readPrimaryIPv4Info()
            lastIPCheckTime = now
        }

        let activeNames = currentCounters.keys.sorted()
        let primary = cachedIPInfo.interface != "—"
            ? cachedIPInfo.interface
            : (activeNames.first ?? "—")

        let dt = now - lastUptime
        var deltaDown: UInt64 = 0
        var deltaUp: UInt64 = 0

        if dt > 0.1, !previousCounters.isEmpty {
            for (name, curr) in currentCounters {
                if scope == .primaryOnly && primary != "—" && name != primary {
                    continue
                }
                guard let prev = previousCounters[name] else { continue }
                if curr.ibytes >= prev.ibytes {
                    deltaDown &+= (curr.ibytes - prev.ibytes)
                }
                if curr.obytes >= prev.obytes {
                    deltaUp &+= (curr.obytes - prev.obytes)
                }
            }
        }

        previousCounters = currentCounters
        lastUptime = now

        sessionDownloaded &+= deltaDown
        sessionUploaded &+= deltaUp

        let downSpeed = dt > 0.1 ? Double(deltaDown) / dt : 0
        let upSpeed = dt > 0.1 ? Double(deltaUp) / dt : 0

        return NetworkMetrics(
            uploadBytesPerSec: upSpeed,
            downloadBytesPerSec: downSpeed,
            sessionUploadedBytes: sessionUploaded,
            sessionDownloadedBytes: sessionDownloaded,
            primaryInterface: primary,
            localIPAddress: cachedIPInfo.ip,
            activeInterfaces: activeNames
        )
    }

    /// Reads 64-bit interface byte counters via NET_RT_IFLIST2 (avoids 32-bit 4GB wraparound in getifaddrs).
    private func readInterfaceCounters64() -> [String: InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length: size_t = 0

        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else {
            return [:]
        }

        if sysctlBuffer.count < length {
            sysctlBuffer = [UInt8](repeating: 0, count: length + 512)
        }
        var readLen = sysctlBuffer.count
        guard sysctl(&mib, UInt32(mib.count), &sysctlBuffer, &readLen, nil, 0) == 0 else {
            return [:]
        }

        var result: [String: InterfaceCounters] = [:]
        let sdlDataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) ?? 8

        sysctlBuffer.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0

            while offset + MemoryLayout<if_msghdr>.size <= readLen {
                let header = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr.self).pointee
                let msgLen = Int(header.ifm_msglen)
                guard msgLen > 0, offset + msgLen <= readLen else { break }

                if header.ifm_type == UInt8(RTM_IFINFO2),
                   msgLen >= MemoryLayout<if_msghdr2>.size {
                    let msg2 = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr2.self).pointee
                    let flags = msg2.ifm_flags

                    let isUp = (flags & IFF_UP) != 0
                    let isRunning = (flags & IFF_RUNNING) != 0
                    let isLoopback = (flags & IFF_LOOPBACK) != 0

                    if isUp && isRunning && !isLoopback {
                        let sdlOffset = offset + MemoryLayout<if_msghdr2>.size
                        if sdlOffset + MemoryLayout<sockaddr_dl>.size <= offset + msgLen {
                            let sdl = base.advanced(by: sdlOffset).assumingMemoryBound(to: sockaddr_dl.self).pointee
                            let nameLen = Int(sdl.sdl_nlen)
                            if sdl.sdl_family == UInt8(AF_LINK),
                               nameLen > 0,
                               sdlOffset + sdlDataOffset + nameLen <= offset + msgLen {
                                let namePtr = base.advanced(by: sdlOffset + sdlDataOffset)
                                let nameBytes = UnsafeBufferPointer(
                                    start: namePtr.assumingMemoryBound(to: UInt8.self),
                                    count: nameLen
                                )
                                if let ifName = String(bytes: nameBytes, encoding: .utf8),
                                   Self.shouldTrackInterface(ifName) {
                                    result[ifName] = InterfaceCounters(
                                        ibytes: msg2.ifm_data.ifi_ibytes,
                                        obytes: msg2.ifm_data.ifi_obytes
                                    )
                                }
                            }
                        }
                    }
                }

                offset += msgLen
            }
        }

        return result
    }

    /// Track physical network interfaces (Wi-Fi / Ethernet / Cellular) and exclude tunnels/bridges to avoid double-counting.
    private static func shouldTrackInterface(_ name: String) -> Bool {
        if name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("ppp") {
            return true
        }
        return false
    }

    private func readPrimaryIPv4Info() -> (interface: String, ip: String?) {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return ("—", nil)
        }
        defer { freeifaddrs(ifaddrPtr) }

        var candidates: [(name: String, ip: String)] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  let addr = ptr.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            let name = String(cString: ptr.pointee.ifa_name)
            guard Self.shouldTrackInterface(name) else { continue }

            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            if status == 0 {
                let ip = String(cString: hostBuffer)
                if !ip.hasPrefix("169.254.") {
                    candidates.append((name, ip))
                }
            }
        }

        if let en0 = candidates.first(where: { $0.name == "en0" }) {
            return (en0.name, en0.ip)
        }
        if let firstValid = candidates.sorted(by: { $0.name < $1.name }).first {
            return (firstValid.name, firstValid.ip)
        }
        return ("—", nil)
    }
}
