import AppKit
import SwiftUI

/// Renders crisp @2x Retina PNG screenshots of PulseBar's dashboard tabs using clean, anonymized sample data
/// so documentation and README visuals never leak private IP addresses, SSIDs, or work repository names.
@MainActor
enum ScreenshotRenderer {
    static func renderAll(to outputDir: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        let settings = AppSettings()
        settings.language = .zh
        settings.statusBarStyle = .enhanced
        settings.showBattery = true

        let monitor = SystemMonitorManager(settings: settings)
        let (mockSnapshot, mockHistory) = makeMockMonitorState()
        monitor.applyPreviewState(snapshot: mockSnapshot, history: mockHistory)

        let cleaner = makeMockCleaner()
        let doctor = makeMockDoctor()
        let updateChecker = UpdateChecker()
        updateChecker.status = .upToDate(version: AppSettings.currentAppVersion)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)

        let tabs: [(DashboardTab, String)] = [
            (.overview, "overview.png"),
            (.cleaner, "cleaner.png"),
            (.doctor, "doctor.png"),
            (.sensors, "sensors.png")
        ]

        let canvasWidth: CGFloat = 472
        let canvasHeight: CGFloat = 644

        for (tab, filename) in tabs {
            let nav = PopoverNavigationState()
            nav.selectedTab = tab
            let view = PopoverDashboardView(
                monitor: monitor,
                doctor: doctor,
                cleaner: cleaner,
                settings: settings,
                updateChecker: updateChecker,
                navigation: nav,
                onQuit: {}
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(14)
            .frame(width: canvasWidth, height: canvasHeight)
            .background(Color(red: 0.05, green: 0.07, blue: 0.11))
            .preferredColorScheme(.dark)

            let hostingView = NSHostingView(rootView: view)
            hostingView.frame = NSRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
            hostingView.appearance = NSAppearance(named: .darkAqua)

            let window = NSWindow(
                contentRect: NSRect(x: -3000, y: -3000, width: canvasWidth, height: canvasHeight),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
            window.isOpaque = true
            window.contentView = hostingView
            window.orderBack(nil)

            // Let AppKit + SwiftUI complete layout & ScrollView viewport rendering
            hostingView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            hostingView.layoutSubtreeIfNeeded()

            let scale = 2
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(canvasWidth) * scale,
                pixelsHigh: Int(canvasHeight) * scale,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else {
                window.orderOut(nil)
                continue
            }
            rep.size = NSSize(width: canvasWidth, height: canvasHeight)
            hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
            window.orderOut(nil)

            if let pngData = rep.representation(using: .png, properties: [:]) {
                let url = URL(fileURLWithPath: outputDir).appendingPathComponent(filename)
                try pngData.write(to: url)
                print("Rendered \(url.path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
            }
        }
    }

    private static func makeMockMonitorState() -> (MetricsSnapshot, MetricHistory) {
        let cpu = CPUMetrics(
            totalUsage: 28.4,
            userUsage: 19.6,
            systemUsage: 8.8,
            idleUsage: 71.6,
            perCoreUsage: [42, 36, 28, 31, 18, 22, 14, 19],
            coreCount: 8
        )

        let groups = [
            ThermalGroup(category: .cpuPerformance, averageCelsius: 51.4, maxCelsius: 56.2, sensorCount: 4),
            ThermalGroup(category: .cpuEfficiency, averageCelsius: 46.8, maxCelsius: 49.1, sensorCount: 4),
            ThermalGroup(category: .gpu, averageCelsius: 48.2, maxCelsius: 51.0, sensorCount: 2),
            ThermalGroup(category: .ssd, averageCelsius: 39.5, maxCelsius: 41.0, sensorCount: 2),
            ThermalGroup(category: .battery, averageCelsius: 31.2, maxCelsius: 31.8, sensorCount: 2)
        ]

        let temp = TemperatureMetrics(
            cpuCelsius: 51.4,
            cpuMaxCelsius: 56.2,
            source: "Apple Silicon IOHID",
            groups: groups,
            sensors: [
                SensorReading(name: "PMU tdie1", celsius: 56.2, category: .cpuPerformance),
                SensorReading(name: "PMU tdie2", celsius: 52.0, category: .cpuPerformance),
                SensorReading(name: "PMU tdie4", celsius: 48.2, category: .gpu),
                SensorReading(name: "NAND CH0 temp", celsius: 39.5, category: .ssd)
            ]
        )

        let mem = MemoryMetrics(
            totalBytes: 16 * 1_073_741_824,
            usedBytes: UInt64(10.8 * 1_073_741_824),
            appBytes: UInt64(6.4 * 1_073_741_824),
            wiredBytes: UInt64(2.1 * 1_073_741_824),
            compressedBytes: UInt64(2.3 * 1_073_741_824),
            cachedBytes: UInt64(3.2 * 1_073_741_824),
            freeBytes: UInt64(2.0 * 1_073_741_824),
            swapUsedBytes: UInt64(0.4 * 1_073_741_824),
            swapTotalBytes: 2 * 1_073_741_824,
            pressureLevel: .normal
        )

        let disk = DiskMetrics(
            volumeName: "Macintosh HD",
            mountPoint: "/",
            totalBytes: 500_000_000_000,
            usedBytes: 286_000_000_000,
            availableBytes: 214_000_000_000,
            readBytesPerSec: 18_400_000,
            writeBytesPerSec: 6_200_000
        )

        let net = NetworkMetrics(
            uploadBytesPerSec: 420_000,
            downloadBytesPerSec: 6_840_000,
            sessionUploadedBytes: 186_000_000,
            sessionDownloadedBytes: 1_940_000_000,
            primaryInterface: "en0",
            localIPAddress: "192.168.1.24",
            activeInterfaces: ["en0"]
        )

        let battery = BatteryMetrics(
            isPresent: true,
            chargePercent: 86,
            healthPercent: 93.4,
            cycleCount: 142,
            isCharging: true,
            externalConnected: true,
            powerWatts: 28.4,
            adapterWatts: 67,
            timeRemainingMinutes: 38,
            temperatureCelsius: 31.2
        )

        let processes = ProcessMetrics(
            topByCPU: [
                ProcessUsageEntry(pid: 4120, name: "swift-frontend", cpuPercent: 48.2, memoryBytes: 1_240_000_000),
                ProcessUsageEntry(pid: 1892, name: "Xcode", cpuPercent: 18.6, memoryBytes: 2_680_000_000),
                ProcessUsageEntry(pid: 942, name: "WindowServer", cpuPercent: 9.4, memoryBytes: 420_000_000),
                ProcessUsageEntry(pid: 2310, name: "Docker Desktop", cpuPercent: 6.1, memoryBytes: 1_850_000_000),
                ProcessUsageEntry(pid: 3104, name: "Safari", cpuPercent: 4.3, memoryBytes: 910_000_000)
            ],
            topByMemory: [
                ProcessUsageEntry(pid: 1892, name: "Xcode", cpuPercent: 18.6, memoryBytes: 2_680_000_000),
                ProcessUsageEntry(pid: 2310, name: "Docker Desktop", cpuPercent: 6.1, memoryBytes: 1_850_000_000),
                ProcessUsageEntry(pid: 4120, name: "swift-frontend", cpuPercent: 48.2, memoryBytes: 1_240_000_000),
                ProcessUsageEntry(pid: 3104, name: "Safari", cpuPercent: 4.3, memoryBytes: 910_000_000),
                ProcessUsageEntry(pid: 942, name: "WindowServer", cpuPercent: 9.4, memoryBytes: 420_000_000)
            ]
        )

        let sys = SystemInfoMetrics(
            uptime: 4 * 86_400 + 6 * 3_600 + 22 * 60,
            loadAverage1m: 1.84,
            loadAverage5m: 2.12,
            loadAverage15m: 1.95
        )

        let snapshot = MetricsSnapshot(
            timestamp: Date(),
            cpu: cpu,
            temperature: temp,
            memory: mem,
            disk: disk,
            network: net,
            battery: battery,
            processes: processes,
            system: sys
        )

        var history = MetricHistory()
        history.cpu = [18, 22, 20, 26, 32, 29, 25, 34, 38, 31, 27, 24, 30, 33, 28, 26, 29, 28.4]
        history.downloadSpeed = [1.2e6, 2.8e6, 4.1e6, 3.6e6, 5.9e6, 7.2e6, 6.4e6, 4.8e6, 5.2e6, 6.9e6, 7.8e6, 6.84e6]
        history.uploadSpeed = [0.2e6, 0.4e6, 0.3e6, 0.6e6, 0.5e6, 0.8e6, 0.4e6, 0.5e6, 0.7e6, 0.45e6, 0.52e6, 0.42e6]
        return (snapshot, history)
    }

    private static func makeMockCleaner() -> JunkCleanerManager {
        let cleaner = JunkCleanerManager()
        cleaner.phase = .scanned
        cleaner.progress = 100
        cleaner.lastScanDuration = 1.4
        cleaner.workspacePath = "~/Developer/Projects"
        cleaner.dormantDays = 30

        let mockSizes: [JunkCategoryID: (UInt64, Int, String)] = [
            .xcodeBuild: (14_800_000_000, 12, "DerivedData/DemoApp"),
            .xcodeSimulators: (4_200_000_000, 3, "iOS 17.2 Simulator"),
            .frontendDev: (3_600_000_000, 24, "pnpm-store"),
            .androidJvmDev: (5_100_000_000, 18, "gradle/caches"),
            .systemsDev: (2_400_000_000, 16, "Homebrew / Cargo"),
            .dockerCache: (6_800_000_000, 2, "Docker Build Cache"),
            .ideCaches: (1_900_000_000, 9, "JetBrains / VSCode"),
            .browserCaches: (1_100_000_000, 4, "Chrome Cache"),
            .userCaches: (820_000_000, 28, "Third-party Caches"),
            .userLogs: (340_000_000, 19, "Diagnostic Logs")
        ]

        for idx in cleaner.categories.indices {
            let id = cleaner.categories[idx].id
            if let (bytes, count, topName) = mockSizes[id] {
                cleaner.categories[idx].sizeBytes = bytes
                cleaner.categories[idx].itemCount = count
                cleaner.categories[idx].topItems = [
                    JunkSubItem(
                        id: "\(id.rawValue)-1",
                        name: topName,
                        path: "/tmp/\(id.rawValue)",
                        sizeBytes: bytes,
                        isDirectory: true,
                        canSingleDelete: id != .xcodeSimulators && id != .dockerCache
                    )
                ]
            }
        }

        cleaner.dormantArtifacts = [
            DormantBuildArtifact(id: "d1", projectName: "legacy-web-portal", artifactName: "node_modules", path: "/tmp/d1", sizeBytes: 1_420_000_000, daysInactive: 64),
            DormantBuildArtifact(id: "d2", projectName: "rust-cli-sandbox", artifactName: "target", path: "/tmp/d2", sizeBytes: 2_850_000_000, daysInactive: 45)
        ]
        cleaner.statusMessage = "共发现 \(MetricFormatter.decimalBytes(cleaner.totalFoundBytes)) 可释放空间（其中开发缓存 \(MetricFormatter.decimalBytes(cleaner.developerFoundBytes))）"
        return cleaner
    }

    private static func makeMockDoctor() -> NetworkDoctorManager {
        let doctor = NetworkDoctorManager()
        doctor.overallState = .ok
        doctor.overallBadgeText = "全部正常"
        doctor.progress = 100
        doctor.statusMessage = "六项核心网络检查全部通过，HTTPS 与系统根证书状态健康"
        doctor.cards = [
            DoctorCheckCard(key: "wifi", title: "Wi-Fi", icon: "wifi", state: .ok, label: "已连接"),
            DoctorCheckCard(key: "dns", title: "DNS 解析", icon: "network", state: .ok, label: "18 ms"),
            DoctorCheckCard(key: "proxy", title: "系统代理", icon: "arrow.triangle.branch", state: .ok, label: "直连正常"),
            DoctorCheckCard(key: "http", title: "HTTPS 连通", icon: "globe", state: .ok, label: "HTTP 200"),
            DoctorCheckCard(key: "time", title: "系统时间", icon: "clock", state: .ok, label: "偏差 <1s"),
            DoctorCheckCard(key: "cert", title: "根证书", icon: "checkmark.seal", state: .ok, label: "10/10 完整")
        ]
        doctor.logEntries = [
            DoctorLogEntry(text: "== PulseBar Network Doctor · 一键诊断报告 ==", kind: .section),
            DoctorLogEntry(text: "[OK] 主网卡 en0 · IP 192.168.1.24 · 网关可达 (2.1 ms)", kind: .ok),
            DoctorLogEntry(text: "[OK] DNS 解析正常 · apple.com -> 17.253.144.10 (18 ms)", kind: .ok),
            DoctorLogEntry(text: "[OK] 系统 HTTP/HTTPS/SOCKS 代理检查通过，无失效残留", kind: .ok),
            DoctorLogEntry(text: "[OK] TLS 1.3 握手成功 · 10 张官方根证书链全部完整", kind: .ok),
            DoctorLogEntry(text: "[INFO] 诊断完成，未发现需要修复的网络异常。", kind: .info)
        ]
        return doctor
    }
}
