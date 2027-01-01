import Foundation
import Observation

// MARK: - HUD Appearance, Behavior & Layout Enums

public enum HUDMaterialStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case liquidGlass = "liquidGlass"
    case classicMaterial = "classicMaterial"
    case solid = "solid"

    public var id: String { rawValue }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .liquidGlass: return lang == .zhHans ? "液态玻璃" : "Liquid Glass"
        case .classicMaterial: return lang == .zhHans ? "经典毛玻璃" : "Classic Material"
        case .solid: return lang == .zhHans ? "纯色高对比" : "Solid Surface"
        }
    }
}

public enum HUDOpenAnimationStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case drop = "drop"
    case fade = "fade"
    case slide = "slide"
    case quick = "quick"
    case none = "none"

    public var id: String { rawValue }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .drop: return lang == .zhHans ? "柔和下落" : "Drop"
        case .fade: return lang == .zhHans ? "轻盈淡入" : "Fade"
        case .slide: return lang == .zhHans ? "顺滑展开" : "Slide"
        case .quick: return lang == .zhHans ? "极速弹出" : "Quick"
        case .none: return lang == .zhHans ? "无动画" : "None"
        }
    }
}

public enum HUDModuleID: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case hardwareMetrics = "hardwareMetrics"
    case thermalAndFan = "thermalAndFan"
    case moleQuickClean = "moleQuickClean"
    case quickActions = "quickActions"
    case audioControl = "audioControl"
    case networkAndBluetooth = "networkAndBluetooth"
    case powerAndBattery = "powerAndBattery"

    public var id: String { rawValue }

    public static let defaultOrder: [HUDModuleID] = [
        .hardwareMetrics,
        .thermalAndFan,
        .moleQuickClean,
        .quickActions,
        .audioControl,
        .networkAndBluetooth,
        .powerAndBattery
    ]

    public var systemImage: String {
        switch self {
        case .hardwareMetrics: return "cpu"
        case .thermalAndFan: return "fanblades.fill"
        case .moleQuickClean: return "sparkles"
        case .quickActions: return "square.grid.2x2.fill"
        case .audioControl: return "speaker.wave.2.fill"
        case .networkAndBluetooth: return "wifi"
        case .powerAndBattery: return "bolt.batteryblock.fill"
        }
    }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .hardwareMetrics: return lang == .zhHans ? "硬件性能与进程" : "Hardware & Processes"
        case .thermalAndFan: return lang == .zhHans ? "温度与风扇控制" : "Thermal & Fan Control"
        case .moleQuickClean: return lang == .zhHans ? "Mole 快速清理" : "Mole Quick Clean"
        case .quickActions: return lang == .zhHans ? "快捷操作网格" : "Quick Actions"
        case .audioControl: return lang == .zhHans ? "音频输出与输入" : "Audio Control"
        case .networkAndBluetooth: return lang == .zhHans ? "网络与蓝牙" : "Network & Bluetooth"
        case .powerAndBattery: return lang == .zhHans ? "电池与电源" : "Power & Battery"
        }
    }
}

public enum HUDQuickActionID: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case keepScreenAwake = "keepScreenAwake"
    case keepSystemAwake = "keepSystemAwake"
    case cleanScreen = "cleanScreen"
    case cleanKeyboard = "cleanKeyboard"
    case darkMode = "darkMode"
    case lockScreen = "lockScreen"
    case screenSaver = "screenSaver"
    case nightShift = "nightShift"
    case lowPowerMode = "lowPowerMode"
    case openWorkbench = "openWorkbench"

    public var id: String { rawValue }

    public static let defaultOrder: [HUDQuickActionID] = [
        .keepScreenAwake,
        .keepSystemAwake,
        .cleanScreen,
        .cleanKeyboard,
        .darkMode,
        .lockScreen,
        .nightShift,
        .lowPowerMode,
        .screenSaver,
        .openWorkbench
    ]

    public static let defaultEnabled: Set<HUDQuickActionID> = Set([
        .keepScreenAwake,
        .keepSystemAwake,
        .cleanScreen,
        .cleanKeyboard,
        .darkMode,
        .lockScreen,
        .nightShift,
        .openWorkbench
    ])

    public var systemImage: String {
        switch self {
        case .keepScreenAwake: return "sun.max.fill"
        case .keepSystemAwake: return "cup.and.saucer.fill"
        case .cleanScreen: return "sparkles.rectangle.stack"
        case .cleanKeyboard: return "keyboard.badge.eye"
        case .darkMode: return "moon.stars.fill"
        case .lockScreen: return "lock.fill"
        case .screenSaver: return "photo.on.rectangle.angled"
        case .nightShift: return "sunset.fill"
        case .lowPowerMode: return "battery.25percent"
        case .openWorkbench: return "macwindow"
        }
    }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .keepScreenAwake: return lang == .zhHans ? "屏幕常亮" : "Keep Screen On"
        case .keepSystemAwake: return lang == .zhHans ? "系统唤醒" : "Keep Awake"
        case .cleanScreen: return lang == .zhHans ? "清洁屏幕" : "Clean Screen"
        case .cleanKeyboard: return lang == .zhHans ? "清洁键盘" : "Clean Keyboard"
        case .darkMode: return lang == .zhHans ? "深色模式" : "Dark Mode"
        case .lockScreen: return lang == .zhHans ? "立即锁屏" : "Lock Screen"
        case .screenSaver: return lang == .zhHans ? "启动屏保" : "Screen Saver"
        case .nightShift: return lang == .zhHans ? "夜览护眼" : "Night Shift"
        case .lowPowerMode: return lang == .zhHans ? "低电量模式" : "Low Power"
        case .openWorkbench: return lang == .zhHans ? "主工作台" : "Workbench"
        }
    }
}

public enum HUDQuickActionTileHeight: String, CaseIterable, Codable, Identifiable, Sendable {
    case compact = "compact"
    case standard = "standard"
    case loose = "loose"

    public var id: String { rawValue }

    public var pointHeight: Double {
        switch self {
        case .compact: return 46
        case .standard: return 56
        case .loose: return 66
        }
    }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .compact: return lang == .zhHans ? "紧凑" : "Compact"
        case .standard: return lang == .zhHans ? "标准" : "Standard"
        case .loose: return lang == .zhHans ? "舒展" : "Loose"
        }
    }
}

public enum TemperatureUnit: String, CaseIterable, Codable, Identifiable, Sendable {
    case celsius = "celsius"
    case fahrenheit = "fahrenheit"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    public func convert(_ celsius: Double) -> Double {
        switch self {
        case .celsius: return celsius
        case .fahrenheit: return celsius * 9.0 / 5.0 + 32.0
        }
    }

    public func format(_ celsius: Double, decimals: Int = 0) -> String {
        let v = convert(celsius)
        if decimals <= 0 {
            return String(format: "%.0f%@", v.rounded(), symbol)
        }
        return String(format: "%.\(decimals)f%@", v, symbol)
    }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .celsius: return lang == .zhHans ? "摄氏度 (°C)" : "Celsius (°C)"
        case .fahrenheit: return lang == .zhHans ? "华氏度 (°F)" : "Fahrenheit (°F)"
        }
    }
}

public enum HUDCadencePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case eco = "eco"
    case balanced = "balanced"
    case responsive = "responsive"

    public var id: String { rawValue }

    /// Foreground polling interval when the floating HUD or Overview is actively visible.
    public var foregroundIntervalSeconds: TimeInterval {
        switch self {
        case .eco: return 2.5
        case .balanced: return 2.0
        case .responsive: return 1.5
        }
    }

    /// Background polling interval when the floating HUD is closed.
    public var backgroundIntervalSeconds: TimeInterval {
        switch self {
        case .eco: return 10.0
        case .balanced: return 6.0
        case .responsive: return 5.0
        }
    }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .eco: return lang == .zhHans ? "节能 (2.5s / 10s)" : "Eco (2.5s / 10s)"
        case .balanced: return lang == .zhHans ? "均衡 (2.0s / 6s)" : "Balanced (2.0s / 6s)"
        case .responsive: return lang == .zhHans ? "灵敏 (1.5s / 5s)" : "Responsive (1.5s / 5s)"
        }
    }
}

// MARK: - Menu Bar Display Configuration & Severity Thresholds

public enum MenuBarMetricSeverity: String, Codable, Sendable, Equatable {
    case normal
    case warning
    case critical
}

public enum MenuBarDisplayLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case legacySingleLine = "legacySingleLine"
    case trioIntegrated = "trioIntegrated"
    case dualLineCompact = "dualLineCompact"
    case thermalAndFan = "thermalAndFan"
    case microRing = "microRing"
    case iconOnly = "iconOnly"

    public var id: String { rawValue }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .legacySingleLine: return lang == .zhHans ? "经典单行指标" : "Classic Single Line"
        case .trioIntegrated: return lang == .zhHans ? "Trio 整合微标" : "Trio Integrated"
        case .dualLineCompact: return lang == .zhHans ? "双行紧凑指标" : "Dual-Line Compact"
        case .thermalAndFan: return lang == .zhHans ? "温度与风扇转速" : "Temp & Fan RPM"
        case .microRing: return lang == .zhHans ? "微环形指标" : "Micro Ring Gauge"
        case .iconOnly: return lang == .zhHans ? "仅显示图标" : "Icon Only"
        }
    }
}

public struct MenuBarMetricThresholds: Codable, Sendable, Equatable {
    public var cpuWarningPercent: Double
    public var cpuCriticalPercent: Double
    public var memoryWarningPercent: Double
    public var memoryCriticalPercent: Double
    public var tempWarningCelsius: Double
    public var tempCriticalCelsius: Double

    public init(
        cpuWarningPercent: Double = 70,
        cpuCriticalPercent: Double = 88,
        memoryWarningPercent: Double = 78,
        memoryCriticalPercent: Double = 90,
        tempWarningCelsius: Double = 75,
        tempCriticalCelsius: Double = 90
    ) {
        self.cpuWarningPercent = cpuWarningPercent
        self.cpuCriticalPercent = cpuCriticalPercent
        self.memoryWarningPercent = memoryWarningPercent
        self.memoryCriticalPercent = memoryCriticalPercent
        self.tempWarningCelsius = tempWarningCelsius
        self.tempCriticalCelsius = tempCriticalCelsius
    }

    public func severityForCPU(_ usage: Double) -> MenuBarMetricSeverity {
        if usage >= cpuCriticalPercent { return .critical }
        if usage >= cpuWarningPercent { return .warning }
        return .normal
    }

    public func severityForMemory(_ percent: Double) -> MenuBarMetricSeverity {
        if percent >= memoryCriticalPercent { return .critical }
        if percent >= memoryWarningPercent { return .warning }
        return .normal
    }

    public func severityForTemperature(_ celsius: Double) -> MenuBarMetricSeverity {
        if celsius >= tempCriticalCelsius { return .critical }
        if celsius >= tempWarningCelsius { return .warning }
        return .normal
    }
}

public struct MenuBarDisplayConfig: Codable, Sendable, Equatable {
    public var layout: MenuBarDisplayLayout
    public var legacyStyle: MenuBarMetricStyle
    public var colorizeByThreshold: Bool
    public var showKeepAwakeBadge: Bool
    public var showFanWhenActive: Bool
    public var thresholds: MenuBarMetricThresholds

    public init(
        layout: MenuBarDisplayLayout = .legacySingleLine,
        legacyStyle: MenuBarMetricStyle = .diskFree,
        colorizeByThreshold: Bool = true,
        showKeepAwakeBadge: Bool = true,
        showFanWhenActive: Bool = true,
        thresholds: MenuBarMetricThresholds = MenuBarMetricThresholds()
    ) {
        self.layout = layout
        self.legacyStyle = legacyStyle
        self.colorizeByThreshold = colorizeByThreshold
        self.showKeepAwakeBadge = showKeepAwakeBadge
        self.showFanWhenActive = showFanWhenActive
        self.thresholds = thresholds
    }

    public static func migrating(from legacyStyle: MenuBarMetricStyle) -> MenuBarDisplayConfig {
        MenuBarDisplayConfig(
            layout: legacyStyle == .iconOnly ? .iconOnly : .legacySingleLine,
            legacyStyle: legacyStyle
        )
    }
}

// MARK: - Serializable Preferences Snapshot

public struct HUDPreferencesSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion: Int = 2

    public var schemaVersion: Int
    public var materialStyle: HUDMaterialStyle
    public var boldPanelText: Bool
    public var openAnimationStyle: HUDOpenAnimationStyle

    public var hoverToOpenEnabled: Bool
    public var sideBySideDetailsEnabled: Bool
    public var rememberLastDetailEnabled: Bool

    public var moduleOrder: [HUDModuleID]
    public var enabledModules: [HUDModuleID]

    public var quickActionColumns: Int
    public var quickActionTileHeight: HUDQuickActionTileHeight
    public var quickActionOrder: [HUDQuickActionID]
    public var enabledQuickActions: [HUDQuickActionID]
    public var blockPointerDuringKeyboardClean: Bool

    public var temperatureUnit: TemperatureUnit
    public var cadencePreset: HUDCadencePreset
    public var keepBackgroundTrendHistory: Bool
    public var menuBarConfig: MenuBarDisplayConfig
    public var audioRouting: AudioRoutingPreferences

    public init(
        schemaVersion: Int = HUDPreferencesSnapshot.currentSchemaVersion,
        materialStyle: HUDMaterialStyle = .liquidGlass,
        boldPanelText: Bool = false,
        openAnimationStyle: HUDOpenAnimationStyle = .drop,
        hoverToOpenEnabled: Bool = false,
        sideBySideDetailsEnabled: Bool = true,
        rememberLastDetailEnabled: Bool = true,
        moduleOrder: [HUDModuleID] = HUDModuleID.defaultOrder,
        enabledModules: [HUDModuleID] = HUDModuleID.defaultOrder,
        quickActionColumns: Int = 3,
        quickActionTileHeight: HUDQuickActionTileHeight = .standard,
        quickActionOrder: [HUDQuickActionID] = HUDQuickActionID.defaultOrder,
        enabledQuickActions: [HUDQuickActionID] = HUDQuickActionID.defaultOrder.filter { HUDQuickActionID.defaultEnabled.contains($0) },
        blockPointerDuringKeyboardClean: Bool = false,
        temperatureUnit: TemperatureUnit = .celsius,
        cadencePreset: HUDCadencePreset = .balanced,
        keepBackgroundTrendHistory: Bool = true,
        menuBarConfig: MenuBarDisplayConfig = MenuBarDisplayConfig(),
        audioRouting: AudioRoutingPreferences = .default
    ) {
        self.schemaVersion = schemaVersion
        self.materialStyle = materialStyle
        self.boldPanelText = boldPanelText
        self.openAnimationStyle = openAnimationStyle
        self.hoverToOpenEnabled = hoverToOpenEnabled
        self.sideBySideDetailsEnabled = sideBySideDetailsEnabled
        self.rememberLastDetailEnabled = rememberLastDetailEnabled
        self.moduleOrder = Self.normalizedOrder(moduleOrder, fullSet: HUDModuleID.defaultOrder)
        self.enabledModules = enabledModules.filter { HUDModuleID.defaultOrder.contains($0) }
        self.quickActionColumns = min(4, max(2, quickActionColumns))
        self.quickActionTileHeight = quickActionTileHeight
        self.quickActionOrder = Self.normalizedOrder(quickActionOrder, fullSet: HUDQuickActionID.defaultOrder)
        self.enabledQuickActions = enabledQuickActions.filter { HUDQuickActionID.defaultOrder.contains($0) }
        self.blockPointerDuringKeyboardClean = blockPointerDuringKeyboardClean
        self.temperatureUnit = temperatureUnit
        self.cadencePreset = cadencePreset
        self.keepBackgroundTrendHistory = keepBackgroundTrendHistory
        self.menuBarConfig = menuBarConfig
        self.audioRouting = audioRouting
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case materialStyle
        case boldPanelText
        case openAnimationStyle
        case hoverToOpenEnabled
        case sideBySideDetailsEnabled
        case rememberLastDetailEnabled
        case moduleOrder
        case enabledModules
        case quickActionColumns
        case quickActionTileHeight
        case quickActionOrder
        case enabledQuickActions
        case blockPointerDuringKeyboardClean
        case temperatureUnit
        case cadencePreset
        case keepBackgroundTrendHistory
        case menuBarConfig
        case audioRouting
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = HUDPreferencesSnapshot()
        self.init(
            schemaVersion: try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1,
            materialStyle: try c.decodeIfPresent(HUDMaterialStyle.self, forKey: .materialStyle) ?? def.materialStyle,
            boldPanelText: try c.decodeIfPresent(Bool.self, forKey: .boldPanelText) ?? def.boldPanelText,
            openAnimationStyle: try c.decodeIfPresent(HUDOpenAnimationStyle.self, forKey: .openAnimationStyle) ?? def.openAnimationStyle,
            hoverToOpenEnabled: try c.decodeIfPresent(Bool.self, forKey: .hoverToOpenEnabled) ?? def.hoverToOpenEnabled,
            sideBySideDetailsEnabled: try c.decodeIfPresent(Bool.self, forKey: .sideBySideDetailsEnabled) ?? def.sideBySideDetailsEnabled,
            rememberLastDetailEnabled: try c.decodeIfPresent(Bool.self, forKey: .rememberLastDetailEnabled) ?? def.rememberLastDetailEnabled,
            moduleOrder: try c.decodeIfPresent([HUDModuleID].self, forKey: .moduleOrder) ?? def.moduleOrder,
            enabledModules: try c.decodeIfPresent([HUDModuleID].self, forKey: .enabledModules) ?? def.enabledModules,
            quickActionColumns: try c.decodeIfPresent(Int.self, forKey: .quickActionColumns) ?? def.quickActionColumns,
            quickActionTileHeight: try c.decodeIfPresent(HUDQuickActionTileHeight.self, forKey: .quickActionTileHeight) ?? def.quickActionTileHeight,
            quickActionOrder: try c.decodeIfPresent([HUDQuickActionID].self, forKey: .quickActionOrder) ?? def.quickActionOrder,
            enabledQuickActions: try c.decodeIfPresent([HUDQuickActionID].self, forKey: .enabledQuickActions) ?? def.enabledQuickActions,
            blockPointerDuringKeyboardClean: try c.decodeIfPresent(Bool.self, forKey: .blockPointerDuringKeyboardClean) ?? def.blockPointerDuringKeyboardClean,
            temperatureUnit: try c.decodeIfPresent(TemperatureUnit.self, forKey: .temperatureUnit) ?? def.temperatureUnit,
            cadencePreset: try c.decodeIfPresent(HUDCadencePreset.self, forKey: .cadencePreset) ?? def.cadencePreset,
            keepBackgroundTrendHistory: try c.decodeIfPresent(Bool.self, forKey: .keepBackgroundTrendHistory) ?? def.keepBackgroundTrendHistory,
            menuBarConfig: try c.decodeIfPresent(MenuBarDisplayConfig.self, forKey: .menuBarConfig) ?? def.menuBarConfig,
            audioRouting: try c.decodeIfPresent(AudioRoutingPreferences.self, forKey: .audioRouting) ?? .default
        )
    }

    static func normalizedOrder<T: Hashable>(_ candidate: [T], fullSet: [T]) -> [T] {
        var seen = Set<T>()
        var result: [T] = []
        let allowed = Set(fullSet)
        for item in candidate where allowed.contains(item) && seen.insert(item).inserted {
            result.append(item)
        }
        for fallback in fullSet where seen.insert(fallback).inserted {
            result.append(fallback)
        }
        return result
    }
}

// MARK: - HUDPreferencesStore (Persistent, Reactive, Bilingual)

@Observable
@MainActor
public final class HUDPreferencesStore {
    public static let storageKey = "mole.v2.hudPreferences.v1"
    public static let legacyMenuBarStyleKey = "MoleDesktop.MenuBarMetricStyle"
    public static let hoverDelaySeconds: TimeInterval = 0.3

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isHydrating = false

    // Panel Appearance
    public var materialStyle: HUDMaterialStyle { didSet { persistIfReady() } }
    public var boldPanelText: Bool { didSet { persistIfReady() } }
    public var openAnimationStyle: HUDOpenAnimationStyle { didSet { persistIfReady() } }

    // Interaction Behavior
    public var hoverToOpenEnabled: Bool { didSet { persistIfReady() } }
    public var sideBySideDetailsEnabled: Bool { didSet { persistIfReady() } }
    public var rememberLastDetailEnabled: Bool { didSet { persistIfReady() } }

    // Module Orchestration
    public var moduleOrder: [HUDModuleID] { didSet { persistIfReady() } }
    public var enabledModules: Set<HUDModuleID> { didSet { persistIfReady() } }

    // Quick Action Grid
    public var quickActionColumns: Int {
        didSet {
            let clamped = min(4, max(2, quickActionColumns))
            if quickActionColumns != clamped {
                quickActionColumns = clamped
                return
            }
            persistIfReady()
        }
    }
    public var quickActionTileHeight: HUDQuickActionTileHeight { didSet { persistIfReady() } }
    public var quickActionOrder: [HUDQuickActionID] { didSet { persistIfReady() } }
    public var enabledQuickActions: Set<HUDQuickActionID> { didSet { persistIfReady() } }
    public var blockPointerDuringKeyboardClean: Bool { didSet { persistIfReady() } }

    // Sensors, Cadence & Menu Bar
    public var temperatureUnit: TemperatureUnit { didSet { persistIfReady() } }
    public var cadencePreset: HUDCadencePreset { didSet { persistIfReady() } }
    public var keepBackgroundTrendHistory: Bool { didSet { persistIfReady() } }
    public var menuBarConfig: MenuBarDisplayConfig {
        didSet {
            if !isHydrating {
                defaults.set(menuBarConfig.legacyStyle.rawValue, forKey: Self.legacyMenuBarStyleKey)
            }
            persistIfReady()
        }
    }
    public var audioRouting: AudioRoutingPreferences { didSet { persistIfReady() } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loadResult = Self.loadInitialSnapshot(from: defaults)
        let loaded = loadResult.snapshot

        self.isHydrating = true
        self.materialStyle = loaded.materialStyle
        self.boldPanelText = loaded.boldPanelText
        self.openAnimationStyle = loaded.openAnimationStyle
        self.hoverToOpenEnabled = loaded.hoverToOpenEnabled
        self.sideBySideDetailsEnabled = loaded.sideBySideDetailsEnabled
        self.rememberLastDetailEnabled = loaded.rememberLastDetailEnabled
        self.moduleOrder = loaded.moduleOrder
        self.enabledModules = Set(loaded.enabledModules)
        self.quickActionColumns = loaded.quickActionColumns
        self.quickActionTileHeight = loaded.quickActionTileHeight
        self.quickActionOrder = loaded.quickActionOrder
        self.enabledQuickActions = Set(loaded.enabledQuickActions)
        self.blockPointerDuringKeyboardClean = loaded.blockPointerDuringKeyboardClean
        self.temperatureUnit = loaded.temperatureUnit
        self.cadencePreset = loaded.cadencePreset
        self.keepBackgroundTrendHistory = loaded.keepBackgroundTrendHistory
        self.menuBarConfig = loaded.menuBarConfig
        self.audioRouting = loaded.audioRouting
        self.isHydrating = false

        if loadResult.shouldPersistBack {
            persistIfReady()
        }
    }

    // MARK: - Computed Projections

    public var visibleModules: [HUDModuleID] {
        moduleOrder.filter { enabledModules.contains($0) }
    }

    public var visibleQuickActions: [HUDQuickActionID] {
        quickActionOrder.filter { enabledQuickActions.contains($0) }
    }

    /// Backward-compatible accessor syncing with legacy `MenuBarMetricStyle`.
    public var legacyMenuBarMetricStyle: MenuBarMetricStyle {
        get { menuBarConfig.legacyStyle }
        set {
            var updated = menuBarConfig
            updated.legacyStyle = newValue
            updated.layout = newValue == .iconOnly ? .iconOnly : .legacySingleLine
            menuBarConfig = updated
        }
    }

    public var snapshot: HUDPreferencesSnapshot {
        HUDPreferencesSnapshot(
            schemaVersion: HUDPreferencesSnapshot.currentSchemaVersion,
            materialStyle: materialStyle,
            boldPanelText: boldPanelText,
            openAnimationStyle: openAnimationStyle,
            hoverToOpenEnabled: hoverToOpenEnabled,
            sideBySideDetailsEnabled: sideBySideDetailsEnabled,
            rememberLastDetailEnabled: rememberLastDetailEnabled,
            moduleOrder: moduleOrder,
            enabledModules: moduleOrder.filter { enabledModules.contains($0) },
            quickActionColumns: quickActionColumns,
            quickActionTileHeight: quickActionTileHeight,
            quickActionOrder: quickActionOrder,
            enabledQuickActions: quickActionOrder.filter { enabledQuickActions.contains($0) },
            blockPointerDuringKeyboardClean: blockPointerDuringKeyboardClean,
            temperatureUnit: temperatureUnit,
            cadencePreset: cadencePreset,
            keepBackgroundTrendHistory: keepBackgroundTrendHistory,
            menuBarConfig: menuBarConfig,
            audioRouting: audioRouting
        )
    }

    // MARK: - Module Order & Visibility API

    public func isModuleEnabled(_ id: HUDModuleID) -> Bool {
        enabledModules.contains(id)
    }

    public func setModuleEnabled(_ id: HUDModuleID, _ enabled: Bool) {
        if enabled {
            enabledModules.insert(id)
        } else {
            enabledModules.remove(id)
        }
    }

    public func moveModule(fromOffsets source: IndexSet, toOffset destination: Int) {
        var order = moduleOrder
        order.moveElements(fromOffsets: source, toOffset: destination)
        moduleOrder = HUDPreferencesSnapshot.normalizedOrder(order, fullSet: HUDModuleID.defaultOrder)
    }

    public func moveModule(_ id: HUDModuleID, toIndex index: Int) {
        guard let current = moduleOrder.firstIndex(of: id) else { return }
        var order = moduleOrder
        let item = order.remove(at: current)
        let bounded = min(max(0, index), order.count)
        order.insert(item, at: bounded)
        moduleOrder = order
    }

    public func resetModuleOrder() {
        moduleOrder = HUDModuleID.defaultOrder
        enabledModules = Set(HUDModuleID.defaultOrder)
    }

    // MARK: - Quick Actions Order & Visibility API

    public func isQuickActionEnabled(_ id: HUDQuickActionID) -> Bool {
        enabledQuickActions.contains(id)
    }

    public func setQuickActionEnabled(_ id: HUDQuickActionID, _ enabled: Bool) {
        if enabled {
            enabledQuickActions.insert(id)
        } else {
            enabledQuickActions.remove(id)
        }
    }

    public func moveQuickAction(fromOffsets source: IndexSet, toOffset destination: Int) {
        var order = quickActionOrder
        order.moveElements(fromOffsets: source, toOffset: destination)
        quickActionOrder = HUDPreferencesSnapshot.normalizedOrder(order, fullSet: HUDQuickActionID.defaultOrder)
    }

    public func moveQuickAction(_ id: HUDQuickActionID, toIndex index: Int) {
        guard let current = quickActionOrder.firstIndex(of: id) else { return }
        var order = quickActionOrder
        let item = order.remove(at: current)
        let bounded = min(max(0, index), order.count)
        order.insert(item, at: bounded)
        quickActionOrder = order
    }

    public func resetQuickActions() {
        quickActionOrder = HUDQuickActionID.defaultOrder
        enabledQuickActions = HUDQuickActionID.defaultEnabled
        quickActionColumns = 3
        quickActionTileHeight = .standard
    }

    public func resetAllToDefaults() {
        let def = HUDPreferencesSnapshot()
        isHydrating = true
        materialStyle = def.materialStyle
        boldPanelText = def.boldPanelText
        openAnimationStyle = def.openAnimationStyle
        hoverToOpenEnabled = def.hoverToOpenEnabled
        sideBySideDetailsEnabled = def.sideBySideDetailsEnabled
        rememberLastDetailEnabled = def.rememberLastDetailEnabled
        moduleOrder = def.moduleOrder
        enabledModules = Set(def.enabledModules)
        quickActionColumns = def.quickActionColumns
        quickActionTileHeight = def.quickActionTileHeight
        quickActionOrder = def.quickActionOrder
        enabledQuickActions = Set(def.enabledQuickActions)
        blockPointerDuringKeyboardClean = def.blockPointerDuringKeyboardClean
        temperatureUnit = def.temperatureUnit
        cadencePreset = def.cadencePreset
        keepBackgroundTrendHistory = def.keepBackgroundTrendHistory
        menuBarConfig = def.menuBarConfig
        audioRouting = def.audioRouting
        isHydrating = false
        persistIfReady()
    }

    // MARK: - Persistence

    private func persistIfReady() {
        guard !isHydrating else { return }
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    private static func loadInitialSnapshot(from defaults: UserDefaults) -> (snapshot: HUDPreferencesSnapshot, shouldPersistBack: Bool) {
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(HUDPreferencesSnapshot.self, from: data)
        {
            var resolvedMaterial = decoded.materialStyle
            var resolvedSchema = decoded.schemaVersion
            var needsPersist = false

            // One-time idempotent migration (schema v1 -> v2):
            // Upgrade untouched v1 default `.classicMaterial` to native `.liquidGlass`.
            // Once upgraded to schemaVersion >= 2, explicit user choices (.classicMaterial / .solid) are strictly preserved.
            if decoded.schemaVersion < HUDPreferencesSnapshot.currentSchemaVersion {
                if decoded.materialStyle == .classicMaterial {
                    resolvedMaterial = .liquidGlass
                }
                resolvedSchema = HUDPreferencesSnapshot.currentSchemaVersion
                needsPersist = true
            }

            let normalized = HUDPreferencesSnapshot(
                schemaVersion: resolvedSchema,
                materialStyle: resolvedMaterial,
                boldPanelText: decoded.boldPanelText,
                openAnimationStyle: decoded.openAnimationStyle,
                hoverToOpenEnabled: decoded.hoverToOpenEnabled,
                sideBySideDetailsEnabled: decoded.sideBySideDetailsEnabled,
                rememberLastDetailEnabled: decoded.rememberLastDetailEnabled,
                moduleOrder: decoded.moduleOrder,
                enabledModules: decoded.enabledModules,
                quickActionColumns: decoded.quickActionColumns,
                quickActionTileHeight: decoded.quickActionTileHeight,
                quickActionOrder: decoded.quickActionOrder,
                enabledQuickActions: decoded.enabledQuickActions,
                blockPointerDuringKeyboardClean: decoded.blockPointerDuringKeyboardClean,
                temperatureUnit: decoded.temperatureUnit,
                cadencePreset: decoded.cadencePreset,
                keepBackgroundTrendHistory: decoded.keepBackgroundTrendHistory,
                menuBarConfig: decoded.menuBarConfig,
                audioRouting: decoded.audioRouting
            )
            return (normalized, needsPersist)
        }

        // First launch on v1.2.0+: migrate legacy MenuBarMetricStyle seamlessly & persist schema v2 defaults
        let legacyStyle = defaults.string(forKey: legacyMenuBarStyleKey)
            .flatMap(MenuBarMetricStyle.init(rawValue:)) ?? .diskFree
        let initial = HUDPreferencesSnapshot(
            schemaVersion: HUDPreferencesSnapshot.currentSchemaVersion,
            materialStyle: .liquidGlass,
            menuBarConfig: MenuBarDisplayConfig.migrating(from: legacyStyle)
        )
        return (initial, true)
    }
}

// MARK: - Pure Menu Bar 5-Layout Display Formatter

public struct MenuBarRenderedDisplay: Sendable, Equatable {
    public let topLine: String
    public let bottomLine: String?
    public let severity: MenuBarMetricSeverity

    public init(topLine: String, bottomLine: String?, severity: MenuBarMetricSeverity) {
        self.topLine = topLine
        self.bottomLine = bottomLine
        self.severity = severity
    }
}

public enum MenuBarDisplayFormatter {
    public static func render(
        snapshot: StatusSnapshot,
        config: MenuBarDisplayConfig,
        thermal: ThermalAndFanSnapshot,
        unit: TemperatureUnit
    ) -> MenuBarRenderedDisplay {
        let cpu = snapshot.cpu.usage
        let ram = snapshot.memory.usedPercent
        let peakTemp = thermal.peakCPUTempC ?? thermal.peakOverallTempC ?? snapshot.thermal?.cpuTemp

        let cpuSev = config.thresholds.severityForCPU(cpu)
        let ramSev = config.thresholds.severityForMemory(ram)
        let tempSev = peakTemp.map { config.thresholds.severityForTemperature($0) } ?? .normal
        let maxSeverity: MenuBarMetricSeverity = {
            guard config.colorizeByThreshold else { return .normal }
            if cpuSev == .critical || ramSev == .critical || tempSev == .critical { return .critical }
            if cpuSev == .warning || ramSev == .warning || tempSev == .warning { return .warning }
            return .normal
        }()

        switch config.layout {
        case .iconOnly:
            return MenuBarRenderedDisplay(topLine: "", bottomLine: nil, severity: maxSeverity)

        case .legacySingleLine:
            let cpuInt = Int(cpu.rounded())
            let ramInt = Int(ram.rounded())
            let freeStr = snapshot.primaryDisk.map { ByteFormatting.formatCompactGB($0.free) } ?? "—"
            let text: String
            switch config.legacyStyle {
            case .diskFree: text = freeStr
            case .cpuAndMemory: text = "CPU \(cpuInt)% · RAM \(ramInt)%"
            case .compactAll: text = "\(cpuInt)% · \(ramInt)% · \(freeStr)"
            case .iconOnly: text = ""
            }
            return MenuBarRenderedDisplay(topLine: text, bottomLine: nil, severity: maxSeverity)

        case .trioIntegrated:
            let cpuInt = Int(cpu.rounded())
            let ramInt = Int(ram.rounded())
            let freeStr = snapshot.primaryDisk.map { ByteFormatting.formatCompactGB($0.free) } ?? "—"
            let secondary = peakTemp.map { unit.format($0, decimals: 0) } ?? freeStr
            return MenuBarRenderedDisplay(
                topLine: "CPU \(cpuInt)% · RAM \(ramInt)%",
                bottomLine: secondary,
                severity: maxSeverity
            )

        case .dualLineCompact:
            return MenuBarRenderedDisplay(
                topLine: String(format: "CPU %2.0f%%", cpu),
                bottomLine: String(format: "RAM %2.0f%%", ram),
                severity: maxSeverity
            )

        case .thermalAndFan:
            let tempStr = peakTemp.map { unit.format($0, decimals: 0) } ?? "—"
            if config.showFanWhenActive, let rpm = thermal.fans.first?.currentRPM, rpm > 0 {
                return MenuBarRenderedDisplay(
                    topLine: tempStr,
                    bottomLine: "\(Int(rpm.rounded())) RPM",
                    severity: maxSeverity
                )
            }
            return MenuBarRenderedDisplay(topLine: tempStr, bottomLine: nil, severity: maxSeverity)

        case .microRing:
            return MenuBarRenderedDisplay(
                topLine: String(format: "%.0f%%", cpu),
                bottomLine: nil,
                severity: maxSeverity
            )
        }
    }
}

private extension Array {
    mutating func moveElements(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().compactMap { idx -> Element? in
            guard indices.contains(idx) else { return nil }
            return self[idx]
        }
        guard !moving.isEmpty else { return }
        let removedBeforeDest = source.filter { $0 < destination }.count
        for idx in source.sorted(by: >) where indices.contains(idx) {
            remove(at: idx)
        }
        let target = Swift.min(Swift.max(0, destination - removedBeforeDest), count)
        insert(contentsOf: moving, at: target)
    }
}
