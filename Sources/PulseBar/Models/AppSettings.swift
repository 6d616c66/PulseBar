import Foundation
import ServiceManagement

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius = "°C"
    case fahrenheit = "°F"

    var id: String { rawValue }
}

enum StatusBarStyle: String, CaseIterable, Identifiable {
    case enhanced = "仪表增强"
    case minimal = "纯净双行"

    var id: String { rawValue }
}

@MainActor
final class AppSettings: ObservableObject {
    private enum Keys {
        static let refreshInterval = "pulsebar.refreshInterval"
        static let showNetwork = "pulsebar.showNetwork"
        static let showCPU = "pulsebar.showCPU"
        static let showTemperature = "pulsebar.showTemperature"
        static let showMemory = "pulsebar.showMemory"
        static let showDisk = "pulsebar.showDisk"
        static let useColorAlerts = "pulsebar.useColorAlerts"
        static let temperatureUnit = "pulsebar.temperatureUnit"
        static let statusBarStyle = "pulsebar.statusBarStyle"
    }

    private let defaults = UserDefaults.standard

    @Published var refreshInterval: TimeInterval {
        didSet { defaults.set(refreshInterval, forKey: Keys.refreshInterval) }
    }

    @Published var showNetwork: Bool {
        didSet { defaults.set(showNetwork, forKey: Keys.showNetwork) }
    }

    @Published var showCPU: Bool {
        didSet { defaults.set(showCPU, forKey: Keys.showCPU) }
    }

    @Published var showTemperature: Bool {
        didSet { defaults.set(showTemperature, forKey: Keys.showTemperature) }
    }

    @Published var showMemory: Bool {
        didSet { defaults.set(showMemory, forKey: Keys.showMemory) }
    }

    @Published var showDisk: Bool {
        didSet { defaults.set(showDisk, forKey: Keys.showDisk) }
    }

    @Published var useColorAlerts: Bool {
        didSet { defaults.set(useColorAlerts, forKey: Keys.useColorAlerts) }
    }

    @Published var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Keys.temperatureUnit) }
    }

    @Published var statusBarStyle: StatusBarStyle {
        didSet { defaults.set(statusBarStyle.rawValue, forKey: Keys.statusBarStyle) }
    }

    @Published var launchAtLogin: Bool = false
    @Published var launchAtLoginError: String? = nil

    static let availableIntervals: [TimeInterval] = [1.0, 2.0, 3.0, 5.0]

    init() {
        let savedInterval = defaults.double(forKey: Keys.refreshInterval)
        self.refreshInterval = savedInterval > 0 ? savedInterval : 1.0

        self.showNetwork = defaults.object(forKey: Keys.showNetwork) as? Bool ?? true
        self.showCPU = defaults.object(forKey: Keys.showCPU) as? Bool ?? true
        self.showTemperature = defaults.object(forKey: Keys.showTemperature) as? Bool ?? true
        self.showMemory = defaults.object(forKey: Keys.showMemory) as? Bool ?? true
        self.showDisk = defaults.object(forKey: Keys.showDisk) as? Bool ?? true
        self.useColorAlerts = defaults.object(forKey: Keys.useColorAlerts) as? Bool ?? true

        if let rawUnit = defaults.string(forKey: Keys.temperatureUnit),
           let parsed = TemperatureUnit(rawValue: rawUnit) {
            self.temperatureUnit = parsed
        } else {
            self.temperatureUnit = .celsius
        }

        if let rawStyle = defaults.string(forKey: Keys.statusBarStyle),
           let parsedStyle = StatusBarStyle(rawValue: rawStyle) {
            self.statusBarStyle = parsedStyle
        } else {
            self.statusBarStyle = .enhanced
        }

        self.launchAtLogin = Self.currentLaunchAtLoginState()
    }

    var hasAnyVisibleModule: Bool {
        showNetwork || showCPU || showTemperature || showMemory || showDisk
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLogin = false
            launchAtLoginError = "请通过打包后的 PulseBar.app 开启开机自启"
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = Self.currentLaunchAtLoginState()
        } catch {
            launchAtLogin = Self.currentLaunchAtLoginState()
            launchAtLoginError = error.localizedDescription
        }
    }

    func refreshLaunchAtLoginState() {
        launchAtLogin = Self.currentLaunchAtLoginState()
    }

    private static func currentLaunchAtLoginState() -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return false }
        return SMAppService.mainApp.status == .enabled
    }
}
