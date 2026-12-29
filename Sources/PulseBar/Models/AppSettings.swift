import Foundation
import ServiceManagement

enum TemperatureUnit: String, CaseIterable, Identifiable, Sendable {
    case celsius = "°C"
    case fahrenheit = "°F"

    var id: String { rawValue }
}

enum StatusBarStyle: String, CaseIterable, Identifiable, Sendable {
    case enhanced = "仪表增强"
    case minimal = "纯净双行"

    var id: String { rawValue }

    func localized(_ lang: ResolvedLanguage) -> String {
        switch (self, lang) {
        case (.enhanced, .zh): return "仪表增强"
        case (.minimal, .zh): return "纯净双行"
        case (.enhanced, .en): return "Enhanced"
        case (.minimal, .en): return "Minimal"
        }
    }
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
        static let showBattery = "pulsebar.showBattery"
        static let useColorAlerts = "pulsebar.useColorAlerts"
        static let temperatureUnit = "pulsebar.temperatureUnit"
        static let statusBarStyle = "pulsebar.statusBarStyle"
        static let networkSpeedUnit = "pulsebar.networkSpeedUnit"
        static let networkScope = "pulsebar.networkScope"
        static let language = "pulsebar.language"

        // Menu Bar Typography & Custom Color Keys
        static let menuBarFontDesign = "pulsebar.mb.fontDesign"
        static let menuBarNumberFontSize = "pulsebar.mb.numberFontSize"
        static let menuBarNumberFontWeight = "pulsebar.mb.numberFontWeight"
        static let menuBarLabelFontSize = "pulsebar.mb.labelFontSize"
        static let menuBarLabelFontWeight = "pulsebar.mb.labelFontWeight"
        static let menuBarLabelOpacity = "pulsebar.mb.labelOpacity"
        static let menuBarUnitFontSize = "pulsebar.mb.unitFontSize"
        static let menuBarUnitFontWeight = "pulsebar.mb.unitFontWeight"
        static let menuBarColumnSpacing = "pulsebar.mb.columnSpacing"

        static let useCustomNumberColor = "pulsebar.mb.useCustomNumberColor"
        static let customNumberColorHex = "pulsebar.mb.customNumberColorHex"
        static let useCustomLabelColor = "pulsebar.mb.useCustomLabelColor"
        static let customLabelColorHex = "pulsebar.mb.customLabelColorHex"
        static let useCustomUploadColor = "pulsebar.mb.useCustomUploadColor"
        static let customUploadColorHex = "pulsebar.mb.customUploadColorHex"
        static let useCustomDownloadColor = "pulsebar.mb.useCustomDownloadColor"
        static let customDownloadColorHex = "pulsebar.mb.customDownloadColorHex"
        static let useCustomWarningColor = "pulsebar.mb.useCustomWarningColor"
        static let customWarningColorHex = "pulsebar.mb.customWarningColorHex"
        static let useCustomCriticalColor = "pulsebar.mb.useCustomCriticalColor"
        static let customCriticalColorHex = "pulsebar.mb.customCriticalColorHex"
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

    @Published var showBattery: Bool {
        didSet { defaults.set(showBattery, forKey: Keys.showBattery) }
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

    @Published var networkSpeedUnit: NetworkSpeedUnit {
        didSet { defaults.set(networkSpeedUnit.rawValue, forKey: Keys.networkSpeedUnit) }
    }

    @Published var networkScope: NetworkScopeMode {
        didSet { defaults.set(networkScope.rawValue, forKey: Keys.networkScope) }
    }

    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    // MARK: - Menu Bar Custom Typography & Colors

    @Published var menuBarFontDesign: MenuBarFontDesign {
        didSet { defaults.set(menuBarFontDesign.rawValue, forKey: Keys.menuBarFontDesign) }
    }

    @Published var menuBarNumberFontSize: Double {
        didSet { defaults.set(menuBarNumberFontSize, forKey: Keys.menuBarNumberFontSize) }
    }

    @Published var menuBarNumberFontWeight: MenuBarFontWeight {
        didSet { defaults.set(menuBarNumberFontWeight.rawValue, forKey: Keys.menuBarNumberFontWeight) }
    }

    @Published var menuBarLabelFontSize: Double {
        didSet { defaults.set(menuBarLabelFontSize, forKey: Keys.menuBarLabelFontSize) }
    }

    @Published var menuBarLabelFontWeight: MenuBarFontWeight {
        didSet { defaults.set(menuBarLabelFontWeight.rawValue, forKey: Keys.menuBarLabelFontWeight) }
    }

    @Published var menuBarLabelOpacity: Double {
        didSet { defaults.set(menuBarLabelOpacity, forKey: Keys.menuBarLabelOpacity) }
    }

    @Published var menuBarUnitFontSize: Double {
        didSet { defaults.set(menuBarUnitFontSize, forKey: Keys.menuBarUnitFontSize) }
    }

    @Published var menuBarUnitFontWeight: MenuBarFontWeight {
        didSet { defaults.set(menuBarUnitFontWeight.rawValue, forKey: Keys.menuBarUnitFontWeight) }
    }

    @Published var menuBarColumnSpacing: Double {
        didSet { defaults.set(menuBarColumnSpacing, forKey: Keys.menuBarColumnSpacing) }
    }

    @Published var useCustomNumberColor: Bool {
        didSet { defaults.set(useCustomNumberColor, forKey: Keys.useCustomNumberColor) }
    }

    @Published var customNumberColorHex: String {
        didSet { defaults.set(customNumberColorHex, forKey: Keys.customNumberColorHex) }
    }

    @Published var useCustomLabelColor: Bool {
        didSet { defaults.set(useCustomLabelColor, forKey: Keys.useCustomLabelColor) }
    }

    @Published var customLabelColorHex: String {
        didSet { defaults.set(customLabelColorHex, forKey: Keys.customLabelColorHex) }
    }

    @Published var useCustomUploadColor: Bool {
        didSet { defaults.set(useCustomUploadColor, forKey: Keys.useCustomUploadColor) }
    }

    @Published var customUploadColorHex: String {
        didSet { defaults.set(customUploadColorHex, forKey: Keys.customUploadColorHex) }
    }

    @Published var useCustomDownloadColor: Bool {
        didSet { defaults.set(useCustomDownloadColor, forKey: Keys.useCustomDownloadColor) }
    }

    @Published var customDownloadColorHex: String {
        didSet { defaults.set(customDownloadColorHex, forKey: Keys.customDownloadColorHex) }
    }

    @Published var useCustomWarningColor: Bool {
        didSet { defaults.set(useCustomWarningColor, forKey: Keys.useCustomWarningColor) }
    }

    @Published var customWarningColorHex: String {
        didSet { defaults.set(customWarningColorHex, forKey: Keys.customWarningColorHex) }
    }

    @Published var useCustomCriticalColor: Bool {
        didSet { defaults.set(useCustomCriticalColor, forKey: Keys.useCustomCriticalColor) }
    }

    @Published var customCriticalColorHex: String {
        didSet { defaults.set(customCriticalColorHex, forKey: Keys.customCriticalColorHex) }
    }

    @Published var launchAtLogin: Bool = false
    @Published var launchAtLoginError: String? = nil

    static let availableIntervals: [TimeInterval] = [1.0, 2.0, 3.0, 5.0]

    nonisolated static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2.1"
    }

    var resolvedLanguage: ResolvedLanguage {
        language.resolve()
    }

    var isMenuBarAppearanceCustomized: Bool {
        menuBarFontDesign != MenuBarAppearanceDefaults.fontDesign
            || abs(menuBarNumberFontSize - MenuBarAppearanceDefaults.numberFontSize) > 0.05
            || menuBarNumberFontWeight != MenuBarAppearanceDefaults.numberFontWeight
            || abs(menuBarLabelFontSize - MenuBarAppearanceDefaults.labelFontSize) > 0.05
            || menuBarLabelFontWeight != MenuBarAppearanceDefaults.labelFontWeight
            || abs(menuBarLabelOpacity - MenuBarAppearanceDefaults.labelOpacity) > 0.01
            || abs(menuBarUnitFontSize - MenuBarAppearanceDefaults.unitFontSize) > 0.05
            || menuBarUnitFontWeight != MenuBarAppearanceDefaults.unitFontWeight
            || abs(menuBarColumnSpacing - MenuBarAppearanceDefaults.columnSpacing) > 0.1
            || useCustomNumberColor
            || useCustomLabelColor
            || useCustomUploadColor
            || useCustomDownloadColor
            || useCustomWarningColor
            || useCustomCriticalColor
    }

    func resetMenuBarAppearance() {
        menuBarFontDesign = MenuBarAppearanceDefaults.fontDesign
        menuBarNumberFontSize = MenuBarAppearanceDefaults.numberFontSize
        menuBarNumberFontWeight = MenuBarAppearanceDefaults.numberFontWeight
        menuBarLabelFontSize = MenuBarAppearanceDefaults.labelFontSize
        menuBarLabelFontWeight = MenuBarAppearanceDefaults.labelFontWeight
        menuBarLabelOpacity = MenuBarAppearanceDefaults.labelOpacity
        menuBarUnitFontSize = MenuBarAppearanceDefaults.unitFontSize
        menuBarUnitFontWeight = MenuBarAppearanceDefaults.unitFontWeight
        menuBarColumnSpacing = MenuBarAppearanceDefaults.columnSpacing
        useCustomNumberColor = false
        customNumberColorHex = MenuBarAppearanceDefaults.numberColorHex
        useCustomLabelColor = false
        customLabelColorHex = MenuBarAppearanceDefaults.labelColorHex
        useCustomUploadColor = false
        customUploadColorHex = MenuBarAppearanceDefaults.uploadColorHex
        useCustomDownloadColor = false
        customDownloadColorHex = MenuBarAppearanceDefaults.downloadColorHex
        useCustomWarningColor = false
        customWarningColorHex = MenuBarAppearanceDefaults.warningColorHex
        useCustomCriticalColor = false
        customCriticalColorHex = MenuBarAppearanceDefaults.criticalColorHex
    }

    func applyMenuBarPreset(_ preset: MenuBarVisualPreset) {
        switch preset {
        case .native:
            resetMenuBarAppearance()
        case .highContrast:
            resetMenuBarAppearance()
            menuBarFontDesign = .system
            menuBarNumberFontSize = 9.5
            menuBarNumberFontWeight = .semibold
            menuBarLabelFontSize = 7.6
            menuBarLabelFontWeight = .semibold
            menuBarLabelOpacity = 0.95
            menuBarUnitFontSize = 7.6
            menuBarUnitFontWeight = .medium
            menuBarColumnSpacing = 10.0
        case .cyberNeon:
            resetMenuBarAppearance()
            menuBarFontDesign = .monospaced
            menuBarNumberFontSize = 9.2
            menuBarNumberFontWeight = .medium
            menuBarLabelFontSize = 7.2
            menuBarLabelFontWeight = .medium
            menuBarLabelOpacity = 0.90
            menuBarUnitFontSize = 7.4
            menuBarUnitFontWeight = .regular
            menuBarColumnSpacing = 9.0
            useCustomNumberColor = true
            customNumberColorHex = "#E8F7FF"
            useCustomLabelColor = true
            customLabelColorHex = "#61E6FF"
            useCustomUploadColor = true
            customUploadColorHex = "#38BDF8"
            useCustomDownloadColor = true
            customDownloadColorHex = "#4ADE80"
            useCustomWarningColor = true
            customWarningColorHex = "#FACC15"
            useCustomCriticalColor = true
            customCriticalColorHex = "#FB7185"
        case .warmRounded:
            resetMenuBarAppearance()
            menuBarFontDesign = .rounded
            menuBarNumberFontSize = 9.5
            menuBarNumberFontWeight = .medium
            menuBarLabelFontSize = 7.5
            menuBarLabelFontWeight = .semibold
            menuBarLabelOpacity = 0.88
            menuBarUnitFontSize = 7.5
            menuBarUnitFontWeight = .regular
            menuBarColumnSpacing = 9.5
            useCustomNumberColor = true
            customNumberColorHex = "#FFF7E6"
            useCustomLabelColor = true
            customLabelColorHex = "#FCD34D"
            useCustomUploadColor = true
            customUploadColorHex = "#FDBA74"
            useCustomDownloadColor = true
            customDownloadColorHex = "#6EE7B7"
            useCustomWarningColor = true
            customWarningColorHex = "#FB923C"
            useCustomCriticalColor = true
            customCriticalColorHex = "#F87171"
        }
    }

    init() {
        let savedInterval = defaults.double(forKey: Keys.refreshInterval)
        self.refreshInterval = savedInterval > 0 ? savedInterval : 1.0

        self.showNetwork = defaults.object(forKey: Keys.showNetwork) as? Bool ?? true
        self.showCPU = defaults.object(forKey: Keys.showCPU) as? Bool ?? true
        self.showTemperature = defaults.object(forKey: Keys.showTemperature) as? Bool ?? true
        self.showMemory = defaults.object(forKey: Keys.showMemory) as? Bool ?? true
        self.showDisk = defaults.object(forKey: Keys.showDisk) as? Bool ?? true
        self.showBattery = defaults.object(forKey: Keys.showBattery) as? Bool ?? false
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

        if let rawNetUnit = defaults.string(forKey: Keys.networkSpeedUnit),
           let parsedNetUnit = NetworkSpeedUnit(rawValue: rawNetUnit) {
            self.networkSpeedUnit = parsedNetUnit
        } else {
            self.networkSpeedUnit = .bytesPerSecond
        }

        if let rawScope = defaults.string(forKey: Keys.networkScope),
           let parsedScope = NetworkScopeMode(rawValue: rawScope) {
            self.networkScope = parsedScope
        } else {
            self.networkScope = .allPhysical
        }

        if let rawLang = defaults.string(forKey: Keys.language),
           let parsedLang = AppLanguage(rawValue: rawLang) {
            self.language = parsedLang
        } else {
            self.language = .system
        }

        // Typography & Custom Color Defaults
        self.menuBarFontDesign = defaults.string(forKey: Keys.menuBarFontDesign)
            .flatMap(MenuBarFontDesign.init(rawValue:)) ?? MenuBarAppearanceDefaults.fontDesign

        let numSize = defaults.double(forKey: Keys.menuBarNumberFontSize)
        self.menuBarNumberFontSize = numSize > 0 ? min(max(numSize, 8.0), 11.5) : MenuBarAppearanceDefaults.numberFontSize

        self.menuBarNumberFontWeight = defaults.string(forKey: Keys.menuBarNumberFontWeight)
            .flatMap(MenuBarFontWeight.init(rawValue:)) ?? MenuBarAppearanceDefaults.numberFontWeight

        let lblSize = defaults.double(forKey: Keys.menuBarLabelFontSize)
        self.menuBarLabelFontSize = lblSize > 0 ? min(max(lblSize, 6.5), 9.5) : MenuBarAppearanceDefaults.labelFontSize

        self.menuBarLabelFontWeight = defaults.string(forKey: Keys.menuBarLabelFontWeight)
            .flatMap(MenuBarFontWeight.init(rawValue:)) ?? MenuBarAppearanceDefaults.labelFontWeight

        let lblOp = defaults.object(forKey: Keys.menuBarLabelOpacity) as? Double
        self.menuBarLabelOpacity = lblOp.map { min(max($0, 0.4), 1.0) } ?? MenuBarAppearanceDefaults.labelOpacity

        let unitSize = defaults.double(forKey: Keys.menuBarUnitFontSize)
        self.menuBarUnitFontSize = unitSize > 0 ? min(max(unitSize, 6.5), 9.5) : MenuBarAppearanceDefaults.unitFontSize

        self.menuBarUnitFontWeight = defaults.string(forKey: Keys.menuBarUnitFontWeight)
            .flatMap(MenuBarFontWeight.init(rawValue:)) ?? MenuBarAppearanceDefaults.unitFontWeight

        let colGap = defaults.double(forKey: Keys.menuBarColumnSpacing)
        self.menuBarColumnSpacing = colGap > 0 ? min(max(colGap, 5.0), 14.0) : MenuBarAppearanceDefaults.columnSpacing

        self.useCustomNumberColor = defaults.object(forKey: Keys.useCustomNumberColor) as? Bool ?? false
        self.customNumberColorHex = defaults.string(forKey: Keys.customNumberColorHex) ?? MenuBarAppearanceDefaults.numberColorHex

        self.useCustomLabelColor = defaults.object(forKey: Keys.useCustomLabelColor) as? Bool ?? false
        self.customLabelColorHex = defaults.string(forKey: Keys.customLabelColorHex) ?? MenuBarAppearanceDefaults.labelColorHex

        self.useCustomUploadColor = defaults.object(forKey: Keys.useCustomUploadColor) as? Bool ?? false
        self.customUploadColorHex = defaults.string(forKey: Keys.customUploadColorHex) ?? MenuBarAppearanceDefaults.uploadColorHex

        self.useCustomDownloadColor = defaults.object(forKey: Keys.useCustomDownloadColor) as? Bool ?? false
        self.customDownloadColorHex = defaults.string(forKey: Keys.customDownloadColorHex) ?? MenuBarAppearanceDefaults.downloadColorHex

        self.useCustomWarningColor = defaults.object(forKey: Keys.useCustomWarningColor) as? Bool ?? false
        self.customWarningColorHex = defaults.string(forKey: Keys.customWarningColorHex) ?? MenuBarAppearanceDefaults.warningColorHex

        self.useCustomCriticalColor = defaults.object(forKey: Keys.useCustomCriticalColor) as? Bool ?? false
        self.customCriticalColorHex = defaults.string(forKey: Keys.customCriticalColorHex) ?? MenuBarAppearanceDefaults.criticalColorHex

        self.launchAtLogin = Self.currentLaunchAtLoginState()
    }

    var hasAnyVisibleModule: Bool {
        showNetwork || showCPU || showTemperature || showMemory || showDisk || showBattery
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLogin = false
            launchAtLoginError = L10n.t(
                "请通过打包后的 PulseBar.app 开启开机自启",
                "Please open from packaged PulseBar.app to enable Launch at Login",
                lang: resolvedLanguage
            )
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
