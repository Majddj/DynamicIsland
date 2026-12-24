import Foundation
import Observation
import ServiceManagement

enum HeadphoneHUDStyle: String, CaseIterable {
    case threeD = "3D"
    case twoD = "2D"
}

enum DisplayMode: String, CaseIterable {
    case followCursor = "Active Screen"
    case mainDisplay = "Main Display"
    case builtInNotch = "Built-in Notch"
}

enum IslandTheme: String, CaseIterable {
    case custom = "Custom Aura"
    case iphoneBlack = "iPhone Black"
}

enum HUDPlacement: String, CaseIterable {
    case notch = "Under Notch"
    case left = "Left Side"
    case right = "Right Side"
    case bottom = "Bottom"
}

enum VolumeHUDStyle: String, CaseIterable {
    case dynamicIsland = "Dynamic Island"
    case separate = "Separate HUD"
}

@Observable
final class AppSettings {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard
    private let cloud = NSUbiquitousKeyValueStore.default
    private var isApplyingCloudUpdate = false

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: "hasCompletedOnboarding") }
    }

    var showNotchOutline: Bool {
        didSet { saveBool(showNotchOutline, forKey: "showNotchOutline") }
    }

    var enableLiquidGlass: Bool {
        didSet { saveBool(enableLiquidGlass, forKey: "enableLiquidGlass") }
    }

    var islandTheme: IslandTheme {
        didSet { saveString(islandTheme.rawValue, forKey: "islandTheme") }
    }

    var expandOnHover: Bool {
        didSet { saveBool(expandOnHover, forKey: "expandOnHover") }
    }

    /// `"auto"` = show `•••` tab switcher; `"dashboard"`, `"player"`, `"calendar"`, `"shelf"` = pin single tab with no `•••`
    var pinnedExpandedTab: String {
        didSet { saveString(pinnedExpandedTab, forKey: "pinnedExpandedTab") }
    }

    var enableDuoMode: Bool {
        didSet { saveBool(enableDuoMode, forKey: "enableDuoMode") }
    }

    var enableVolumeHUD: Bool {
        didSet { saveBool(enableVolumeHUD, forKey: "enableVolumeHUD") }
    }

    var volumeHUDStyle: VolumeHUDStyle {
        didSet {
            saveString(volumeHUDStyle.rawValue, forKey: "volumeHUDStyle")
            NotificationCenter.default.post(name: .volumeHUDStyleDidChange, object: nil)
        }
    }

    var enableBrightnessHUD: Bool {
        didSet { saveBool(enableBrightnessHUD, forKey: "enableBrightnessHUD") }
    }

    var hudPlacement: HUDPlacement {
        didSet { saveString(hudPlacement.rawValue, forKey: "hudPlacement") }
    }

    var enableBatteryHUD: Bool {
        didSet { saveBool(enableBatteryHUD, forKey: "enableBatteryHUD") }
    }

    var enableBluetoothHUD: Bool {
        didSet { saveBool(enableBluetoothHUD, forKey: "enableBluetoothHUD") }
    }

    var headphoneHUDStyle: HeadphoneHUDStyle {
        didSet { saveString(headphoneHUDStyle.rawValue, forKey: "headphoneHUDStyle") }
    }

    var enableFocusHUD: Bool {
        didSet { saveBool(enableFocusHUD, forKey: "enableFocusHUD") }
    }

    var enableCalendar: Bool {
        didSet { saveBool(enableCalendar, forKey: "enableCalendar") }
    }

    var enableWeather: Bool {
        didSet { saveBool(enableWeather, forKey: "enableWeather") }
    }

    var displayMode: DisplayMode {
        didSet {
            saveString(displayMode.rawValue, forKey: "displayMode")
            NotificationCenter.default.post(name: .displayModeDidChange, object: nil)
        }
    }

    var enableICloudSync: Bool {
        didSet {
            defaults.set(enableICloudSync, forKey: "enableICloudSync")
            if enableICloudSync {
                pushAllToCloud()
            }
        }
    }

    var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: "launchAtLogin")
            updateLoginItem(enabled: launchAtLogin)
        }
    }

    private init() {
        self.hasCompletedOnboarding = defaults.bool(forKey: "hasCompletedOnboarding")
        self.enableICloudSync = defaults.object(forKey: "enableICloudSync") as? Bool ?? true
        self.showNotchOutline = defaults.object(forKey: "showNotchOutline") as? Bool ?? false
        self.enableLiquidGlass = defaults.object(forKey: "enableLiquidGlass") as? Bool ?? false
        self.islandTheme = IslandTheme(rawValue: defaults.string(forKey: "islandTheme") ?? "") ?? .custom
        self.expandOnHover = defaults.object(forKey: "expandOnHover") as? Bool ?? true
        self.pinnedExpandedTab = defaults.string(forKey: "pinnedExpandedTab") ?? "auto"
        self.enableDuoMode = defaults.object(forKey: "enableDuoMode") as? Bool ?? true
        self.enableVolumeHUD = defaults.object(forKey: "enableVolumeHUD") as? Bool ?? true
        self.volumeHUDStyle = VolumeHUDStyle(rawValue: defaults.string(forKey: "volumeHUDStyle") ?? "") ?? .separate
        self.enableBrightnessHUD = defaults.object(forKey: "enableBrightnessHUD") as? Bool ?? true
        self.hudPlacement = HUDPlacement(rawValue: defaults.string(forKey: "hudPlacement") ?? "") ?? .right
        self.enableBatteryHUD = defaults.object(forKey: "enableBatteryHUD") as? Bool ?? true
        self.enableBluetoothHUD = defaults.object(forKey: "enableBluetoothHUD") as? Bool ?? true
        self.headphoneHUDStyle = HeadphoneHUDStyle(rawValue: defaults.string(forKey: "headphoneHUDStyle") ?? "") ?? .threeD
        self.enableFocusHUD = defaults.object(forKey: "enableFocusHUD") as? Bool ?? true
        self.enableCalendar = defaults.object(forKey: "enableCalendar") as? Bool ?? true
        self.enableWeather = defaults.object(forKey: "enableWeather") as? Bool ?? true
        self.displayMode = DisplayMode(rawValue: defaults.string(forKey: "displayMode") ?? "") ?? .mainDisplay
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled) || defaults.bool(forKey: "launchAtLogin")

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cloudDidChange),
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud
        )
        if enableICloudSync {
            cloud.synchronize()
        }
    }

    private func saveBool(_ value: Bool, forKey key: String) {
        defaults.set(value, forKey: key)
        if enableICloudSync && !isApplyingCloudUpdate {
            cloud.set(value, forKey: key)
            cloud.synchronize()
        }
    }

    private func saveString(_ value: String, forKey key: String) {
        defaults.set(value, forKey: key)
        if enableICloudSync && !isApplyingCloudUpdate {
            cloud.set(value, forKey: key)
            cloud.synchronize()
        }
    }

    private func pushAllToCloud() {
        cloud.set(showNotchOutline, forKey: "showNotchOutline")
        cloud.set(enableLiquidGlass, forKey: "enableLiquidGlass")
        cloud.set(expandOnHover, forKey: "expandOnHover")
        cloud.set(enableDuoMode, forKey: "enableDuoMode")
        cloud.set(enableVolumeHUD, forKey: "enableVolumeHUD")
        cloud.set(volumeHUDStyle.rawValue, forKey: "volumeHUDStyle")
        cloud.set(enableBrightnessHUD, forKey: "enableBrightnessHUD")
        cloud.set(hudPlacement.rawValue, forKey: "hudPlacement")
        cloud.set(enableBatteryHUD, forKey: "enableBatteryHUD")
        cloud.set(enableBluetoothHUD, forKey: "enableBluetoothHUD")
        cloud.set(headphoneHUDStyle.rawValue, forKey: "headphoneHUDStyle")
        cloud.set(enableFocusHUD, forKey: "enableFocusHUD")
        cloud.set(enableCalendar, forKey: "enableCalendar")
        cloud.set(enableWeather, forKey: "enableWeather")
        cloud.set(displayMode.rawValue, forKey: "displayMode")
        cloud.synchronize()
    }

    @objc private func cloudDidChange(_ notification: Notification) {
        guard enableICloudSync else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isApplyingCloudUpdate = true
            defer { self.isApplyingCloudUpdate = false }
            if let v = self.cloud.object(forKey: "showNotchOutline") as? Bool { self.showNotchOutline = v }
            if let v = self.cloud.object(forKey: "enableLiquidGlass") as? Bool { self.enableLiquidGlass = v }
            if let v = self.cloud.object(forKey: "expandOnHover") as? Bool { self.expandOnHover = v }
            if let v = self.cloud.object(forKey: "enableDuoMode") as? Bool { self.enableDuoMode = v }
            if let v = self.cloud.object(forKey: "enableVolumeHUD") as? Bool { self.enableVolumeHUD = v }
            if let s = self.cloud.string(forKey: "volumeHUDStyle"), let style = VolumeHUDStyle(rawValue: s) { self.volumeHUDStyle = style }
            if let v = self.cloud.object(forKey: "enableBrightnessHUD") as? Bool { self.enableBrightnessHUD = v }
            if let v = self.cloud.object(forKey: "hudPlacement") as? String, let placement = HUDPlacement(rawValue: v) { self.hudPlacement = placement }
            if let v = self.cloud.object(forKey: "enableBatteryHUD") as? Bool { self.enableBatteryHUD = v }
            if let v = self.cloud.object(forKey: "enableBluetoothHUD") as? Bool { self.enableBluetoothHUD = v }
            if let s = self.cloud.string(forKey: "headphoneHUDStyle"), let style = HeadphoneHUDStyle(rawValue: s) { self.headphoneHUDStyle = style }
            if let v = self.cloud.object(forKey: "enableFocusHUD") as? Bool { self.enableFocusHUD = v }
            if let v = self.cloud.object(forKey: "enableCalendar") as? Bool { self.enableCalendar = v }
            if let v = self.cloud.object(forKey: "enableWeather") as? Bool { self.enableWeather = v }
            if let s = self.cloud.string(forKey: "displayMode"), let mode = DisplayMode(rawValue: s) { self.displayMode = mode }
        }
    }

    private func updateLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration requires running from a signed .app bundle
        }
    }
}

extension Notification.Name {
    static let displayModeDidChange = Notification.Name("DynamicIsland.displayModeDidChange")
    static let screenLockStateDidChange = Notification.Name("DynamicIsland.screenLockStateDidChange")
    static let volumeHUDStyleDidChange = Notification.Name("DynamicIsland.volumeHUDStyleDidChange")
}
