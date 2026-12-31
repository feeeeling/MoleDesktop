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
