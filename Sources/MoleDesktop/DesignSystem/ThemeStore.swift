import AppKit
import Foundation
import Observation
import SwiftUI
import MoleDesktopCore

/// Reactive multi-theme state store driving instant hot-switching across Main Window,
/// Settings Window, MenuBar HUD, Command Palette, and all Sheets.
@Observable
@MainActor
public final class ThemeStore {
    private static let seedKey = "mole.v2.themeSeed"
    private static let styleKey = "mole.v2.colorStyle"
    private static let appearanceKey = "mole.v2.appearanceMode"
    private static let frostedGlassKey = "mole.v2.useFrostedGlass"
    private static let filledBadgesKey = "mole.v2.useFilledGlyphBadges"
    private static let appIconKey = "mole.v2.appIconVariant"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let engine: PrismColorEngine

    public var seed: MeridianThemeSeed {
        didSet { defaults.set(seed.rawValue, forKey: Self.seedKey) }
    }

    public var style: PrismColorStyle {
        didSet { defaults.set(style.rawValue, forKey: Self.styleKey) }
    }

    public var appearanceMode: AppAppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: Self.appearanceKey)
            applySystemAppearance()
        }
    }

    public var useFrostedGlass: Bool {
        didSet { defaults.set(useFrostedGlass, forKey: Self.frostedGlassKey) }
    }

    public var useFilledGlyphBadges: Bool {
        didSet { defaults.set(useFilledGlyphBadges, forKey: Self.filledBadgesKey) }
    }

    public var appIconVariant: AppIconVariant {
        didSet {
            defaults.set(appIconVariant.rawValue, forKey: Self.appIconKey)
            applyRuntimeAppIcon()
        }
    }

    public init(defaults: UserDefaults = .standard, engine: PrismColorEngine = .shared) {
        self.defaults = defaults
        self.engine = engine

        let rawSeed = defaults.string(forKey: Self.seedKey) ?? MeridianThemeSeed.emerald.rawValue
        self.seed = MeridianThemeSeed(rawValue: rawSeed) ?? .emerald

        let rawStyle = defaults.string(forKey: Self.styleKey) ?? PrismColorStyle.tinted.rawValue
        self.style = PrismColorStyle(rawValue: rawStyle) ?? .tinted

        let rawApp = defaults.string(forKey: Self.appearanceKey) ?? AppAppearanceMode.system.rawValue
        self.appearanceMode = AppAppearanceMode(rawValue: rawApp) ?? .system

        if defaults.object(forKey: Self.frostedGlassKey) != nil {
            self.useFrostedGlass = defaults.bool(forKey: Self.frostedGlassKey)
        } else {
            self.useFrostedGlass = true
        }

        if defaults.object(forKey: Self.filledBadgesKey) != nil {
            self.useFilledGlyphBadges = defaults.bool(forKey: Self.filledBadgesKey)
        } else {
            self.useFilledGlyphBadges = true
        }

        let rawIcon = defaults.string(forKey: Self.appIconKey) ?? AppIconVariant.obsidian.rawValue
        self.appIconVariant = AppIconVariant(rawValue: rawIcon) ?? .obsidian
    }

    public func tokens(for colorScheme: ColorScheme, elevatedSheet: Bool = false) -> MeridianPaletteTokens {
        let isDark: Bool
        switch appearanceMode {
        case .system: isDark = (colorScheme == .dark)
        case .light: isDark = false
        case .dark: isDark = true
        }
        return engine.tokens(seed: seed, style: style, isDark: isDark, elevatedSheet: elevatedSheet)
    }

    public func resetToDefaults() {
        seed = .emerald
        style = .tinted
        appearanceMode = .system
        useFrostedGlass = true
        useFilledGlyphBadges = true
        appIconVariant = .obsidian
    }

    public func applySystemAppearance() {
        guard let app = NSApp else { return }
        switch appearanceMode {
        case .system:
            app.appearance = nil
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        }
    }

    public func applyRuntimeAppIcon() {
        guard let app = NSApp, let image = Self.loadAppIconImage(for: appIconVariant) else { return }
        app.applicationIconImage = image
    }

    private static var centeredIconCache: [AppIconVariant: NSImage] = [:]

    /// Returns a pixel-accurate optically centered square icon image for in-app UI views
    /// (`MeridianAppIconView`), stripping macOS Dock squircle outer padding and asymmetric drop shadow
    /// without relying on arbitrary `.scaleEffect(...)` hacks.
    public static func loadCenteredAppIconImage(for variant: AppIconVariant) -> NSImage? {
        if let cached = centeredIconCache[variant] {
            return cached
        }
        guard let raw = loadAppIconImage(for: variant) else { return nil }
        let centered = cropToCenteredOpaqueSquare(raw) ?? raw
        centeredIconCache[variant] = centered
        return centered
    }

    private static func cropToCenteredOpaqueSquare(_ image: NSImage) -> NSImage? {
        var proposed = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
            return nil
        }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        // Render into a canonical 8-bit premultiplied RGBA buffer so alpha layout is deterministic.
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let cropRect = ImageAlphaBounds.centeredOpaqueSquareRect(
            width: width,
            height: height,
            alphaAt: { x, y in pixels[y * bytesPerRow + x * 4 + 3] },
            threshold: 128,
            insetPixels: 1
        ) else {
            return nil
        }

        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }
        return NSImage(cgImage: cropped, size: NSSize(width: cropRect.width, height: cropRect.height))
    }

    /// Resolves high-resolution artwork for Obsidian or Porcelain icons across both app bundle and dev workspace.
    public static func loadAppIconImage(for variant: AppIconVariant) -> NSImage? {
        let bundleCandidates: [String] = {
            switch variant {
            case .obsidian:
                return ["app-icon", "AppIcon", "obsidian-icon"]
            case .porcelain:
                return ["app-icon-porcelain", "porcelain-icon"]
            }
        }()

        for name in bundleCandidates {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"),
               let img = NSImage(contentsOf: url), img.isValid {
                return img
            }
            if let url = Bundle.main.url(forResource: name, withExtension: "icns"),
               let img = NSImage(contentsOf: url), img.isValid {
                return img
            }
        }

        let fm = FileManager.default
        let cwd = fm.currentDirectoryPath
        let relPaths: [String] = {
            switch variant {
            case .obsidian:
                return [
                    "docs/assets/app-icon.png",
                    "assets/icons/icon-obsidian-raw.png"
                ]
            case .porcelain:
                return [
                    "assets/icons/app-icon-porcelain.png",
                    "assets/icons/icon-porcelain-raw.png"
                ]
            }
        }()

        var searchRoots = [cwd]
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            var dir = execDir
            for _ in 0..<6 {
                searchRoots.append(dir.path)
                dir = dir.deletingLastPathComponent()
            }
        }
        searchRoots.append("/Users/feeling/Projects/MoleDesktop")

        for root in searchRoots {
            for rel in relPaths {
                let full = (root as NSString).appendingPathComponent(rel)
                if fm.fileExists(atPath: full), let img = NSImage(contentsOfFile: full), img.isValid {
                    return img
                }
            }
        }
        return nil
    }
}

// MARK: - SwiftUI Environment Injection

private struct MeridianThemeKey: EnvironmentKey {
    static let defaultValue: MeridianPaletteTokens = PrismColorEngine.shared.tokens(
        seed: .emerald,
        style: .tinted,
        isDark: false,
        elevatedSheet: false
    )
}

private struct MeridianSurfaceLevelKey: EnvironmentKey {
    static let defaultValue: MeridianSurfaceLevel = .page
}

private struct MeridianElevatedSheetKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct MeridianUseFrostedGlassKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

private struct MeridianUseFilledBadgesKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

private struct MeridianIsOffscreenCaptureKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct HUDPanelMaterialStyleKey: EnvironmentKey {
    static let defaultValue: HUDMaterialStyle? = nil
}

private struct HUDUsesLiquidGlassSurfaceKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    var meridianTheme: MeridianPaletteTokens {
        get { self[MeridianThemeKey.self] }
        set { self[MeridianThemeKey.self] = newValue }
    }

    var meridianSurfaceLevel: MeridianSurfaceLevel {
        get { self[MeridianSurfaceLevelKey.self] }
        set { self[MeridianSurfaceLevelKey.self] = newValue }
    }

    var meridianElevatedSheet: Bool {
        get { self[MeridianElevatedSheetKey.self] }
        set { self[MeridianElevatedSheetKey.self] = newValue }
    }

    var meridianUseFrostedGlass: Bool {
        get { self[MeridianUseFrostedGlassKey.self] }
        set { self[MeridianUseFrostedGlassKey.self] = newValue }
    }

    var meridianUseFilledBadges: Bool {
        get { self[MeridianUseFilledBadgesKey.self] }
        set { self[MeridianUseFilledBadgesKey.self] = newValue }
    }

    var meridianIsOffscreenCapture: Bool {
        get { self[MeridianIsOffscreenCaptureKey.self] }
        set { self[MeridianIsOffscreenCaptureKey.self] = newValue }
    }

    /// Non-nil when rendering inside the Floating Control Center HUD hierarchy.
    var hudPanelMaterialStyle: HUDMaterialStyle? {
        get { self[HUDPanelMaterialStyleKey.self] }
        set { self[HUDPanelMaterialStyleKey.self] = newValue }
    }

    /// True when rendering inside the Floating Control Center in Liquid Glass mode
    /// (with system Reduce Transparency disabled). Signals cards, tiles, and tracks to
    /// adopt luminous translucent resting layers instead of opaque solid slabs.
    var hudUsesLiquidGlassSurface: Bool {
        get { self[HUDUsesLiquidGlassSurfaceKey.self] }
        set { self[HUDUsesLiquidGlassSurfaceKey.self] = newValue }
    }
}

/// Calibrated resting-layer surface palette for HUD components when hosted on a native Liquid Glass panel.
/// Follows Apple's macOS 26/27 Liquid Glass & Status Trio restraint: never stack opaque slabs inside glass;
/// prefer single-layer whisper-thin translucency, generous whitespace, and hairline dividers while preserving
/// crisp readability on bright/dark wallpapers and in `contrast == .increased`.
public struct HUDGlassSurfacePalette {
    public let theme: MeridianPaletteTokens
    public let isLiquidGlass: Bool

    public init(theme: MeridianPaletteTokens, isLiquidGlass: Bool) {
        self.theme = theme
        self.isLiquidGlass = isLiquidGlass
    }

    /// Primary module card surface resting on the Liquid Glass panel.
    /// Ultra-light single-layer wash (0.04 dark / 0.14 light) so desktop wallpaper light breathes through cleanly.
    public var cardFill: Color {
        guard isLiquidGlass else { return theme.card }
        return theme.isDark ? Color.white.opacity(0.04) : Color.white.opacity(0.14)
    }

    /// Whisper-thin top-bright optical rim for module cards on Liquid Glass.
    public var cardBorderGradient: LinearGradient {
        if theme.isDark {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.095),
                    Color.white.opacity(0.038),
                    Color.white.opacity(0.015)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.42),
                    Color.white.opacity(0.14),
                    Color.black.opacity(0.035)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    /// Lightweight nested tile or interactive row fill inside a module card.
    /// Kept intentionally sheer to prevent multi-layer milky/muddy buildup.
    public var wellFill: Color {
        guard isLiquidGlass else { return theme.block }
        return theme.isDark ? Color.white.opacity(0.032) : Color.white.opacity(0.095)
    }

    /// Delicate optical hairline around nested controls on Liquid Glass.
    public var wellStroke: Color {
        guard isLiquidGlass else { return theme.cardOpticalStroke }
        return theme.isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.045)
    }

    /// Crisp internal hairline separator preferred over nested boxes.
    public var hairlineSeparator: Color {
        guard isLiquidGlass else { return theme.hairline }
        return theme.isDark ? Color.white.opacity(0.075) : Color.black.opacity(0.06)
    }

    /// Neutral monochrome icon resting plate (replaces saturated colored glyph badges inside HUD).
    public var neutralIconPlate: Color {
        guard isLiquidGlass else { return theme.inset.opacity(0.85) }
        return theme.isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.045)
    }

    /// Recessed track for segmented controls, pill switchers, and capsule sliders.
    public var recessedTrackFill: Color {
        guard isLiquidGlass else { return theme.block }
        return theme.isDark ? Color.black.opacity(0.15) : Color.black.opacity(0.048)
    }

    /// Unfilled track for gauges, micro rings, and capacity bars.
    public var meterTrackFill: Color {
        guard isLiquidGlass else { return theme.inset }
        return theme.isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.075)
    }

    /// Elevated thumb/chip surface (e.g., active segment thumb, compact chip).
    public var elevatedChipFill: Color {
        guard isLiquidGlass else { return theme.card.opacity(0.82) }
        return theme.isDark ? Color.white.opacity(0.085) : Color.white.opacity(0.28)
    }

    /// Secondary label color calibrated for calm hierarchy and crisp readability over refracted wallpapers.
    public var bareGlassSecondaryInk: Color {
        guard isLiquidGlass else { return theme.inkTertiary }
        return theme.isDark ? theme.inkPrimary.opacity(0.68) : theme.inkPrimary.opacity(0.66)
    }
}

/// Root bridge modifier attached to Main Window, Settings Window, MenuBar HUD, and every Sheet.
/// Ensures real-time hot-switching of theme seed, color style, appearance mode, and bilingual locale.
public struct MeridianRootThemeBridge: ViewModifier {
    let themeStore: ThemeStore
    let l10n: LocalizationStore
    let elevatedSheet: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(themeStore: ThemeStore, l10n: LocalizationStore, elevatedSheet: Bool = false) {
        self.themeStore = themeStore
        self.l10n = l10n
        self.elevatedSheet = elevatedSheet
    }

    public func body(content: Content) -> some View {
        let tokens = themeStore.tokens(for: colorScheme, elevatedSheet: elevatedSheet)
        let crossfade = WorkbenchMotion.themeCrossfade(reduceMotion: reduceMotion)
        content
            .environment(themeStore)
            .environment(l10n)
            .environment(\.meridianTheme, tokens)
            .environment(\.meridianSurfaceLevel, .page)
            .environment(\.meridianElevatedSheet, elevatedSheet)
            .environment(\.meridianUseFrostedGlass, themeStore.useFrostedGlass)
            .environment(\.meridianUseFilledBadges, themeStore.useFilledGlyphBadges)
            .environment(\.locale, l10n.resolved.locale)
            .preferredColorScheme(themeStore.appearanceMode.preferredColorScheme)
            .animation(crossfade, value: themeStore.seed)
            .animation(crossfade, value: themeStore.style)
            .animation(crossfade, value: themeStore.useFrostedGlass)
            .animation(crossfade, value: themeStore.appearanceMode)
    }
}

public extension View {
    func meridianRootTheme(
        themeStore: ThemeStore,
        l10n: LocalizationStore,
        elevatedSheet: Bool = false
    ) -> some View {
        modifier(MeridianRootThemeBridge(themeStore: themeStore, l10n: l10n, elevatedSheet: elevatedSheet))
    }
}
