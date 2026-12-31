import AppKit
import Foundation
import SwiftUI

// MARK: - Theme Configuration Enums

public enum MeridianThemeSeed: String, CaseIterable, Codable, Identifiable, Sendable {
    case emerald
    case cobalt
    case amber
    case teal
    case indigo
    case terracotta

    public var id: String { rawValue }

    public var seedHex: UInt32 {
        switch self {
        case .emerald:    return 0x0D7A5F
        case .cobalt:     return 0x2563EB
        case .amber:      return 0xC87A19
        case .teal:       return 0x0E7490
        case .indigo:     return 0x5B4FE9
        case .terracotta: return 0xC2543D
        }
    }

    public var swatchColor: Color {
        RGBTriplet.fromHex(seedHex).color
    }
}

public enum PrismColorStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case tinted
    case vivid
    case soft
    case monochrome

    public var id: String { rawValue }
}

public enum AppAppearanceMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public enum AppIconVariant: String, CaseIterable, Codable, Identifiable, Sendable {
    case obsidian
    case porcelain

    public var id: String { rawValue }
}

public enum MeridianSurfaceLevel: Int, Sendable, CaseIterable {
    case page = 0
    case card = 1
    case block = 2
    case inset = 3

    /// Auto-stepping child surface depth matching `prism_ui` `SurfaceLevel.next`.
    public var next: MeridianSurfaceLevel {
        switch self {
        case .page: return .card
        case .card: return .block
        case .block, .inset: return .inset
        }
    }

    /// Floating chrome (SafeCollectorBar / Command Palette / HUD) lifts one tier in Dark mode.
    public static func floating(isDark: Bool) -> MeridianSurfaceLevel {
        isDark ? .block : .card
    }
}

public enum PrismGlyphTone: String, CaseIterable, Sendable {
    case connection
    case data
    case settings
    case system
}

// MARK: - OKLCH Perceptual Color Primitives

public struct OKLCH: Sendable, Equatable {
    public var L: Double
    public var C: Double
    public var H: Double

    public init(L: Double, C: Double, H: Double) {
        self.L = L
        self.C = C
        self.H = H
    }
}

public struct RGBTriplet: Sendable, Equatable, Hashable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0.0), 1.0)
        self.g = min(max(g, 0.0), 1.0)
        self.b = min(max(b, 0.0), 1.0)
    }

    public var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    public var hexString: String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    public static func fromHex(_ hex: UInt32) -> RGBTriplet {
        RGBTriplet(
            r: Double((hex >> 16) & 0xFF) / 255.0,
            g: Double((hex >> 8) & 0xFF) / 255.0,
            b: Double(hex & 0xFF) / 255.0
        )
    }

    public static let pureWhite = RGBTriplet(r: 1, g: 1, b: 1)
    public static let pureBlack = RGBTriplet(r: 0, g: 0, b: 0)

    public var relativeLuminance: Double {
        func lin(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    public func contrastRatio(against other: RGBTriplet) -> Double {
        let l1 = max(relativeLuminance, other.relativeLuminance)
        let l2 = min(relativeLuminance, other.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    public func blended(over background: RGBTriplet, alpha: Double) -> RGBTriplet {
        let a = min(max(alpha, 0.0), 1.0)
        return RGBTriplet(
            r: r * a + background.r * (1.0 - a),
            g: g * a + background.g * (1.0 - a),
            b: b * a + background.b * (1.0 - a)
        )
    }
}

public enum OKLCHMath {
    private static func srgbToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func linearToSRGB(_ c: Double) -> Double {
        let clamped = min(max(c, 0.0), 1.0)
        return clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1.0 / 2.4) - 0.055
    }

    public static func rgbToOKLCH(_ rgb: RGBTriplet) -> OKLCH {
        let lr = srgbToLinear(rgb.r)
        let lg = srgbToLinear(rgb.g)
        let lb = srgbToLinear(rgb.b)
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let C = hypot(a, b)
        var H = atan2(b, a) * 180.0 / .pi
        if H < 0 { H += 360.0 }
        return OKLCH(L: L, C: C, H: H)
    }

    private static func linearRGB(L: Double, C: Double, H: Double) -> (inGamut: Bool, r: Double, g: Double, b: Double) {
        let rad = H * .pi / 180.0
        let a = C * cos(rad)
        let b = C * sin(rad)
        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b
        let l = l_ * l_ * l_
        let m = m_ * m_ * m_
        let s = s_ * s_ * s_
        let lr = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let lg = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let lb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        let ok = (-0.0001...1.0001).contains(lr)
            && (-0.0001...1.0001).contains(lg)
            && (-0.0001...1.0001).contains(lb)
        return (ok, lr, lg, lb)
    }

    /// Converges out-of-gamut chroma smoothly onto the sRGB boundary while preserving L and H.
    public static func toRGB(L: Double, C: Double, H: Double) -> RGBTriplet {
        let clampedL = min(max(L, 0.0), 1.0)
        let normalizedH = ((H.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        var lo = 0.0
        var hi = max(0.0, C)
        var probe = linearRGB(L: clampedL, C: hi, H: normalizedH)
        if !probe.inGamut {
            for _ in 0..<18 {
                let mid = (lo + hi) * 0.5
                if linearRGB(L: clampedL, C: mid, H: normalizedH).inGamut {
                    lo = mid
                } else {
                    hi = mid
                }
            }
            probe = linearRGB(L: clampedL, C: lo, H: normalizedH)
        }
        return RGBTriplet(
            r: linearToSRGB(probe.r),
            g: linearToSRGB(probe.g),
            b: linearToSRGB(probe.b)
        )
    }

    /// Binary-searches OKLCH lightness until contrast against `background` meets `minRatio`.
    public static func ensureContrast(
        L: Double,
        C: Double,
        H: Double,
        against background: RGBTriplet,
        minRatio: Double,
        preferDarker: Bool
    ) -> RGBTriplet {
        let clampedL = min(max(L, 0.0), 1.0)
        let initial = toRGB(L: clampedL, C: C, H: H)
        if initial.contrastRatio(against: background) >= minRatio {
            return initial
        }
        var lo = preferDarker ? 0.0 : clampedL
        var hi = preferDarker ? clampedL : 1.0
        for _ in 0..<24 {
            let mid = (lo + hi) * 0.5
            let candidate = toRGB(L: mid, C: C, H: H)
            if candidate.contrastRatio(against: background) >= minRatio {
                if preferDarker { lo = mid } else { hi = mid }
            } else {
                if preferDarker { hi = mid } else { lo = mid }
            }
        }
        return toRGB(L: preferDarker ? lo : hi, C: C, H: H)
    }
}

// MARK: - Sunburst & Glyph Swatches

public struct SunburstSwatch: Sendable, Equatable {
    public let fillRGB: RGBTriplet
    public let inkRGB: RGBTriplet

    public var fill: Color { fillRGB.color }
    public var ink: Color { inkRGB.color }

    public init(fillRGB: RGBTriplet, inkRGB: RGBTriplet) {
        self.fillRGB = fillRGB
        self.inkRGB = inkRGB
    }
}

public struct GlyphBadgePalette: Sendable, Equatable {
    public let fillRGB: RGBTriplet
    public let inkRGB: RGBTriplet

    public var fill: Color { fillRGB.color }
    public var ink: Color { inkRGB.color }

    public init(fillRGB: RGBTriplet, inkRGB: RGBTriplet) {
        self.fillRGB = fillRGB
        self.inkRGB = inkRGB
    }
}

// MARK: - Generated Meridian × Prism Palette Tokens

public struct MeridianPaletteTokens: Sendable, Equatable {
    public let seed: MeridianThemeSeed
    public let style: PrismColorStyle
    public let isDark: Bool
    public let elevatedSheet: Bool

    // Four-tier SurfaceLevel + Chrome
    public let pageRGB: RGBTriplet
    public let cardRGB: RGBTriplet
    public let blockRGB: RGBTriplet
    public let insetRGB: RGBTriplet
    public let chromeSidebarRGB: RGBTriplet

    // Inks
    public let inkPrimaryRGB: RGBTriplet
    public let inkSecondaryRGB: RGBTriplet
    public let inkTertiaryRGB: RGBTriplet

    // Brand Primary
    public let primaryFillRGB: RGBTriplet
    public let onPrimaryFillRGB: RGBTriplet
    public let primaryInkRGB: RGBTriplet
    public let primarySoftRGB: RGBTriplet
    public let series2RGB: RGBTriplet

    // Structural Outlines
    public let controlBorderRGB: RGBTriplet
    public let selectionFillRGB: RGBTriplet

    // Independent Semantic Status Colors (never shifted by seed hue)
    public let successFillRGB: RGBTriplet
    public let successInkRGB: RGBTriplet
    public let successSoftRGB: RGBTriplet

    public let warningFillRGB: RGBTriplet
    public let warningInkRGB: RGBTriplet
    public let warningSoftRGB: RGBTriplet

    public let dangerFillRGB: RGBTriplet
    public let onDangerFillRGB: RGBTriplet
    public let dangerInkRGB: RGBTriplet
    public let dangerSoftRGB: RGBTriplet

    // 6-slot Sunburst / Treemap harmonized palette
    public let sunburstSwatches: [SunburstSwatch]

    // 4-domain functional glyph badge fills
    public let glyphConnection: GlyphBadgePalette
    public let glyphData: GlyphBadgePalette
    public let glyphSettings: GlyphBadgePalette
    public let glyphSystem: GlyphBadgePalette

    // MARK: SwiftUI Color Accessors

    public var page: Color { pageRGB.color }
    public var card: Color { cardRGB.color }
    public var block: Color { blockRGB.color }
    public var inset: Color { insetRGB.color }
    public var chromeSidebar: Color { chromeSidebarRGB.color }
    public var floatingRGB: RGBTriplet { isDark ? blockRGB : cardRGB }
    public var floating: Color { floatingRGB.color }

    public var inkPrimary: Color { inkPrimaryRGB.color }
    public var inkSecondary: Color { inkSecondaryRGB.color }
    public var inkTertiary: Color { inkTertiaryRGB.color }

    public var primaryFill: Color { primaryFillRGB.color }
    public var onPrimaryFill: Color { onPrimaryFillRGB.color }
    public var primaryInk: Color { primaryInkRGB.color }
    public var primarySoft: Color { primarySoftRGB.color }
    public var series2: Color { series2RGB.color }

    public var controlBorder: Color { controlBorderRGB.color }
    public var selectionFill: Color { selectionFillRGB.color }
    public var hairline: Color { inkPrimary.opacity(0.14) }
    public var cardOpticalStroke: Color { isDark ? Color.white.opacity(0.068) : inkPrimary.opacity(0.058) }
    public var hoverFill: Color { inkPrimary.opacity(0.045) }
    public var sidebarSelectionFill: Color { inkPrimary.opacity(0.085) }

    public var successFill: Color { successFillRGB.color }
    public var successInk: Color { successInkRGB.color }
    public var successSoft: Color { successSoftRGB.color }

    public var warningFill: Color { warningFillRGB.color }
    public var warningInk: Color { warningInkRGB.color }
    public var warningSoft: Color { warningSoftRGB.color }

    public var dangerFill: Color { dangerFillRGB.color }
    public var onDangerFill: Color { onDangerFillRGB.color }
    public var dangerInk: Color { dangerInkRGB.color }
    public var dangerSoft: Color { dangerSoftRGB.color }

    public func surfaceColor(for level: MeridianSurfaceLevel) -> Color {
        surfaceRGB(for: level).color
    }

    public func surfaceRGB(for level: MeridianSurfaceLevel) -> RGBTriplet {
        switch level {
        case .page: return pageRGB
        case .card: return cardRGB
        case .block: return blockRGB
        case .inset: return insetRGB
        }
    }

    public func glyphBadge(for tone: PrismGlyphTone) -> GlyphBadgePalette {
        switch tone {
        case .connection: return glyphConnection
        case .data: return glyphData
        case .settings: return glyphSettings
        case .system: return glyphSystem
        }
    }
}

// MARK: - PrismColorEngine with 64-Slot Thread-Safe Cache

public final class PrismColorEngine: @unchecked Sendable {
    public static let shared = PrismColorEngine()

    private struct CacheKey: Hashable {
        let seed: MeridianThemeSeed
        let style: PrismColorStyle
        let isDark: Bool
        let elevatedSheet: Bool
    }

    private let lock = NSLock()
    private var cache: [CacheKey: MeridianPaletteTokens] = [:]
    private var lruKeys: [CacheKey] = []
    private let capacity = 64

    public init() {}

    public var cachedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    public func clearCache() {
        lock.lock()
        cache.removeAll()
        lruKeys.removeAll()
        lock.unlock()
    }

    public func tokens(
        seed: MeridianThemeSeed = .emerald,
        style: PrismColorStyle = .tinted,
        isDark: Bool = false,
        elevatedSheet: Bool = false
    ) -> MeridianPaletteTokens {
        let key = CacheKey(seed: seed, style: style, isDark: isDark, elevatedSheet: elevatedSheet)
        lock.lock()
        if let existing = cache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let computed = Self.computeTokens(
            seed: seed,
            style: style,
            isDark: isDark,
            elevatedSheet: elevatedSheet
        )

        lock.lock()
        if cache[key] == nil {
            if lruKeys.count >= capacity, let oldest = lruKeys.first {
                lruKeys.removeFirst()
                cache.removeValue(forKey: oldest)
            }
            lruKeys.append(key)
            cache[key] = computed
        }
        lock.unlock()
        return computed
    }

    // MARK: Deterministic OKLCH + WCAG Generation

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(max(v, lo), hi)
    }

    private static func avoidDangerRed(hue: Double, allowRed: Bool) -> Double {
        let h = ((hue.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        guard !allowRed else { return h }
        let dist = min(abs(h - 25.0), 360.0 - abs(h - 25.0))
        return dist < 26.0 ? ((h + 34.0).truncatingRemainder(dividingBy: 360.0)) : h
    }

    private static func computeTokens(
        seed: MeridianThemeSeed,
        style: PrismColorStyle,
        isDark: Bool,
        elevatedSheet: Bool
    ) -> MeridianPaletteTokens {
        let seedOK = OKLCHMath.rgbToOKLCH(RGBTriplet.fromHex(seed.seedHex))

        // 1. Surface hue & chroma per PrismColorStyle
        let surfH: Double
        let surfC: Double
        let cardC: Double
        switch style {
        case .tinted:
            surfH = seedOK.H
            if isDark {
                surfC = clamp(seedOK.C / 10.5, 0.009, 0.014)
                cardC = surfC * 0.90
            } else {
                surfC = clamp(seedOK.C / 9.5, 0.010, 0.015)
                cardC = surfC * 0.50
            }
        case .vivid, .soft:
            if isDark {
                surfH = seedOK.H
                surfC = 0.005
                cardC = 0.005
            } else {
                surfH = 95.0 // Warm archival paper undertone
                surfC = 0.006
                cardC = 0.003
            }
        case .monochrome:
            surfH = 0.0
            surfC = 0.0
            cardC = 0.0
        }

        // 2. Four-tier surface lightness ladder (Light 94/98/94/90 · Dark 6/15/21/27)
        let darkLift = (isDark && elevatedSheet) ? 0.055 : 0.0
        let pageRGB: RGBTriplet
        let cardRGB: RGBTriplet
        let blockRGB: RGBTriplet
        let insetRGB: RGBTriplet
        let chromeSidebarRGB: RGBTriplet

        if isDark {
            pageRGB = OKLCHMath.toRGB(L: 0.185 + darkLift, C: surfC, H: surfH)
            chromeSidebarRGB = OKLCHMath.toRGB(L: 0.215 + darkLift, C: surfC, H: surfH)
            cardRGB = OKLCHMath.toRGB(L: 0.252 + darkLift, C: cardC, H: surfH)
            blockRGB = OKLCHMath.toRGB(L: 0.298 + darkLift, C: surfC, H: surfH)
            insetRGB = OKLCHMath.toRGB(L: 0.342 + darkLift, C: surfC, H: surfH)
        } else {
            pageRGB = OKLCHMath.toRGB(L: 0.958, C: surfC, H: surfH)
            cardRGB = OKLCHMath.toRGB(L: 0.988, C: cardC, H: surfH)
            blockRGB = OKLCHMath.toRGB(L: 0.954, C: surfC, H: surfH)
            insetRGB = OKLCHMath.toRGB(L: 0.925, C: surfC, H: surfH)
            chromeSidebarRGB = OKLCHMath.toRGB(L: 0.932, C: surfC, H: surfH)
        }

        // Worst-case surface for text contrast: `inset` is darkest in light mode and lightest in dark mode.
        let worstTextSurface = insetRGB

        // 3. Inks with hard WCAG AA/AAA guardrails
        let inkC = style == .monochrome ? 0.0 : min(surfC, 0.007)
        let inkPrimaryRGB: RGBTriplet
        let inkSecondaryRGB: RGBTriplet
        let inkTertiaryRGB: RGBTriplet
        if isDark {
            inkPrimaryRGB = OKLCHMath.ensureContrast(
                L: 0.97, C: min(inkC, 0.004), H: surfH,
                against: worstTextSurface, minRatio: 9.5, preferDarker: false
            )
            inkSecondaryRGB = OKLCHMath.ensureContrast(
                L: 0.85, C: inkC, H: surfH,
                against: worstTextSurface, minRatio: 6.5, preferDarker: false
            )
            inkTertiaryRGB = OKLCHMath.ensureContrast(
                L: 0.72, C: inkC, H: surfH,
                against: worstTextSurface, minRatio: 4.70, preferDarker: false
            )
        } else {
            inkPrimaryRGB = OKLCHMath.ensureContrast(
                L: 0.19, C: inkC, H: surfH,
                against: worstTextSurface, minRatio: 12.0, preferDarker: true
            )
            inkSecondaryRGB = OKLCHMath.ensureContrast(
                L: 0.37, C: inkC, H: surfH,
                against: worstTextSurface, minRatio: 7.0, preferDarker: true
            )
            inkTertiaryRGB = OKLCHMath.ensureContrast(
                L: 0.50, C: min(inkC, 0.005), H: surfH,
                against: worstTextSurface, minRatio: 4.70, preferDarker: true
            )
        }

        // 4. Primary Fill, OnPrimaryFill & PrimaryInk
        let effC: Double = {
            switch style {
            case .monochrome: return 0.0
            case .soft: return seedOK.C * 0.58
            case .tinted, .vivid: return seedOK.C
            }
        }()

        let primaryFillRGB: RGBTriplet
        let onPrimaryFillRGB: RGBTriplet
        let primaryInkRGB: RGBTriplet

        if style == .monochrome {
            if isDark {
                primaryFillRGB = RGBTriplet.fromHex(0xE8E8E8)
                onPrimaryFillRGB = RGBTriplet.fromHex(0x0D0D0D)
                primaryInkRGB = RGBTriplet.fromHex(0xE8E8E8)
            } else {
                primaryFillRGB = RGBTriplet.fromHex(0x1B1B1B)
                onPrimaryFillRGB = RGBTriplet.pureWhite
                primaryInkRGB = RGBTriplet.fromHex(0x1B1B1B)
            }
        } else if !isDark {
            let candidate = OKLCHMath.ensureContrast(
                L: min(seedOK.L, 0.54), C: effC, H: seedOK.H,
                against: RGBTriplet.pureWhite, minRatio: 4.70, preferDarker: true
            )
            // Also guarantee >= 3.1:1 against card
            if candidate.contrastRatio(against: cardRGB) >= 3.10 {
                primaryFillRGB = candidate
            } else {
                primaryFillRGB = OKLCHMath.ensureContrast(
                    L: OKLCHMath.rgbToOKLCH(candidate).L, C: effC, H: seedOK.H,
                    against: cardRGB, minRatio: 3.15, preferDarker: true
                )
            }
            onPrimaryFillRGB = RGBTriplet.pureWhite
            primaryInkRGB = OKLCHMath.ensureContrast(
                L: min(seedOK.L, 0.49), C: effC, H: seedOK.H,
                against: worstTextSurface, minRatio: 4.75, preferDarker: true
            )
        } else {
            // Dark mode: prefer deep rich saturated button with white ink only when BOTH
            // contrast(card) >= 3.15 AND contrast(white) >= 4.75 hold (e.g. Emerald / Teal in vivid/tinted).
            // Otherwise lift to luminous tinted fill paired with dark ink (>= 7.0:1), matching prism_ui.
            let deepProbe = OKLCHMath.toRGB(L: clamp(seedOK.L + 0.02, 0.52, 0.57), C: effC, H: seedOK.H)
            if style != .soft
                && deepProbe.contrastRatio(against: cardRGB) >= 3.15
                && deepProbe.contrastRatio(against: RGBTriplet.pureWhite) >= 4.75
            {
                primaryFillRGB = deepProbe
                onPrimaryFillRGB = RGBTriplet.pureWhite
            } else {
                primaryFillRGB = OKLCHMath.ensureContrast(
                    L: 0.76, C: effC * 0.90, H: seedOK.H,
                    against: cardRGB, minRatio: 5.4, preferDarker: false
                )
                onPrimaryFillRGB = OKLCHMath.ensureContrast(
                    L: 0.16, C: effC * 0.35, H: seedOK.H,
                    against: primaryFillRGB, minRatio: 7.0, preferDarker: true
                )
            }
            primaryInkRGB = OKLCHMath.ensureContrast(
                L: 0.77, C: effC * 0.92, H: seedOK.H,
                against: worstTextSurface, minRatio: 4.75, preferDarker: false
            )
        }

        let primarySoftRGB = primaryFillRGB.blended(over: cardRGB, alpha: isDark ? 0.18 : 0.11)
        let selectionFillRGB = primaryFillRGB.blended(over: cardRGB, alpha: isDark ? 0.22 : 0.13)
        let series2RGB: RGBTriplet = (style == .monochrome && isDark)
            ? OKLCHMath.toRGB(L: 0.64, C: 0.0, H: 0.0)
            : primaryFillRGB.blended(over: cardRGB, alpha: 0.45)

        // 5. Explicit Control Border (>= 3.15:1 against card)
        let controlBorderRGB = OKLCHMath.ensureContrast(
            L: isDark ? 0.62 : 0.55, C: surfC, H: surfH,
            against: cardRGB, minRatio: 3.15, preferDarker: !isDark
        )

        // 6. Fixed-Hue Semantic Status Colors (never shifted by seed hue)
        let statusChromaScale = style == .soft ? 0.78 : 1.0

        let successSoftRGB = isDark
            ? OKLCHMath.toRGB(L: 0.27, C: 0.042 * statusChromaScale, H: 152.0)
            : OKLCHMath.toRGB(L: 0.955, C: 0.028 * statusChromaScale, H: 152.0)
        let successFillRGB = OKLCHMath.toRGB(L: isDark ? 0.58 : 0.51, C: 0.118 * statusChromaScale, H: 152.0)
        let successInkRGB = OKLCHMath.ensureContrast(
            L: isDark ? 0.79 : 0.44, C: 0.115 * statusChromaScale, H: 152.0,
            against: successSoftRGB, minRatio: 4.75, preferDarker: !isDark
        )

        // Dynamic warning hue avoidance (P1-2): when seed hue sits within 22° of fixed amber warning (68°),
        // shift warning to tangerine-coral amber (H = 44°, C = 0.145) so blocking badges remain distinct from accent.
        let warningHueDist = min(abs(seedOK.H - 68.0), 360.0 - abs(seedOK.H - 68.0))
        let shiftsWarningHue = (style != .monochrome) && warningHueDist < 22.0
        let warningH = shiftsWarningHue ? 44.0 : 68.0
        let warningFillC = (shiftsWarningHue ? 0.145 : 0.135) * statusChromaScale
        let warningInkC = (shiftsWarningHue ? 0.145 : 0.130) * statusChromaScale
        let warningSoftC = (shiftsWarningHue ? (isDark ? 0.050 : 0.040) : (isDark ? 0.044 : 0.036)) * statusChromaScale

        let warningSoftRGB = isDark
            ? OKLCHMath.toRGB(L: 0.28, C: warningSoftC, H: warningH)
            : OKLCHMath.toRGB(L: 0.955, C: warningSoftC, H: warningH)
        let warningFillRGB = OKLCHMath.toRGB(L: isDark ? 0.72 : 0.59, C: warningFillC, H: warningH)
        let warningInkRGB = OKLCHMath.ensureContrast(
            L: isDark ? 0.80 : 0.46, C: warningInkC, H: warningH,
            against: warningSoftRGB, minRatio: 4.75, preferDarker: !isDark
        )

        let dangerSoftRGB = isDark
            ? OKLCHMath.toRGB(L: 0.27, C: 0.052 * statusChromaScale, H: 26.0)
            : OKLCHMath.toRGB(L: 0.955, C: 0.032 * statusChromaScale, H: 26.0)
        let dangerFillBase = OKLCHMath.ensureContrast(
            L: isDark ? 0.56 : 0.50, C: 0.185 * statusChromaScale, H: 26.0,
            against: RGBTriplet.pureWhite, minRatio: 4.65, preferDarker: true
        )
        let dangerFillRGB: RGBTriplet
        let onDangerFillRGB: RGBTriplet
        if isDark && dangerFillBase.contrastRatio(against: cardRGB) < 3.10 {
            dangerFillRGB = OKLCHMath.ensureContrast(
                L: 0.70, C: 0.165 * statusChromaScale, H: 26.0,
                against: cardRGB, minRatio: 4.5, preferDarker: false
            )
            onDangerFillRGB = OKLCHMath.ensureContrast(
                L: 0.15, C: 0.05, H: 26.0,
                against: dangerFillRGB, minRatio: 7.0, preferDarker: true
            )
        } else {
            dangerFillRGB = dangerFillBase
            onDangerFillRGB = RGBTriplet.pureWhite
        }
        let dangerInkRGB = OKLCHMath.ensureContrast(
            L: isDark ? 0.77 : 0.46, C: 0.165 * statusChromaScale, H: 26.0,
            against: dangerSoftRGB, minRatio: 4.75, preferDarker: !isDark
        )

        // 7. Harmonized 6-Slot Sunburst / Treemap Swatches (every swatch ink >= 4.65:1)
        let sunburstSwatches = computeSunburstSwatches(
            seedOK: seedOK,
            seed: seed,
            style: style,
            isDark: isDark,
            effC: effC
        )

        // 8. Functional Domain Glyph Badges (avoiding danger red)
        let glyphConnection = makeGlyphPalette(hue: seedOK.H, style: style, isDark: isDark, baseC: max(effC, 0.09), neutral: false)
        let glyphData = makeGlyphPalette(hue: avoidDangerRed(hue: seedOK.H + 108.0, allowRed: false), style: style, isDark: isDark, baseC: max(effC * 0.92, 0.085), neutral: false)
        let glyphSettings = makeGlyphPalette(hue: avoidDangerRed(hue: seedOK.H - 60.0, allowRed: false), style: style, isDark: isDark, baseC: max(effC * 0.92, 0.085), neutral: false)
        let glyphSystem = makeGlyphPalette(hue: surfH, style: style, isDark: isDark, baseC: 0.014, neutral: true)

        return MeridianPaletteTokens(
            seed: seed,
            style: style,
            isDark: isDark,
            elevatedSheet: elevatedSheet,
            pageRGB: pageRGB,
            cardRGB: cardRGB,
            blockRGB: blockRGB,
            insetRGB: insetRGB,
            chromeSidebarRGB: chromeSidebarRGB,
            inkPrimaryRGB: inkPrimaryRGB,
            inkSecondaryRGB: inkSecondaryRGB,
            inkTertiaryRGB: inkTertiaryRGB,
            primaryFillRGB: primaryFillRGB,
            onPrimaryFillRGB: onPrimaryFillRGB,
            primaryInkRGB: primaryInkRGB,
            primarySoftRGB: primarySoftRGB,
            series2RGB: series2RGB,
            controlBorderRGB: controlBorderRGB,
            selectionFillRGB: selectionFillRGB,
            successFillRGB: successFillRGB,
            successInkRGB: successInkRGB,
            successSoftRGB: successSoftRGB,
            warningFillRGB: warningFillRGB,
            warningInkRGB: warningInkRGB,
            warningSoftRGB: warningSoftRGB,
            dangerFillRGB: dangerFillRGB,
            onDangerFillRGB: onDangerFillRGB,
            dangerInkRGB: dangerInkRGB,
            dangerSoftRGB: dangerSoftRGB,
            sunburstSwatches: sunburstSwatches,
            glyphConnection: glyphConnection,
            glyphData: glyphData,
            glyphSettings: glyphSettings,
            glyphSystem: glyphSystem
        )
    }

    private static func computeSunburstSwatches(
        seedOK: OKLCH,
        seed: MeridianThemeSeed,
        style: PrismColorStyle,
        isDark: Bool,
        effC: Double
    ) -> [SunburstSwatch] {
        let darkInk = RGBTriplet.fromHex(0x13171A)
        let lightInk = RGBTriplet.pureWhite

        if style == .monochrome {
            let steps: [Double] = isDark
                ? [0.86, 0.75, 0.64, 0.52, 0.43, 0.35]
                : [0.26, 0.37, 0.48, 0.62, 0.74, 0.83]
            return steps.map { l in
                let raw = OKLCHMath.toRGB(L: l, C: 0.0, H: 0.0)
                return verifiedSwatch(raw: raw, L: l, C: 0.0, H: 0.0, lightInk: lightInk, darkInk: darkInk)
            }
        }

        let chromaScale = style == .soft ? 0.68 : 0.92
        let offsets: [Double] = [0.0, 48.0, 112.0, 176.0, 232.0]
        let baseLightness: [Double] = isDark
            ? [0.68, 0.72, 0.65, 0.74, 0.66]
            : [0.51, 0.55, 0.50, 0.57, 0.52]
        let baseC = clamp(effC * chromaScale, 0.065, 0.145)

        var swatches: [SunburstSwatch] = []
        for idx in 0..<5 {
            let h = idx == 0
                ? seedOK.H
                : avoidDangerRed(hue: seedOK.H + offsets[idx], allowRed: seed == .terracotta && idx == 0)
            let c = idx == 0 ? baseC : baseC * 0.86
            let l = baseLightness[idx]
            let raw = OKLCHMath.toRGB(L: l, C: c, H: h)
            swatches.append(verifiedSwatch(raw: raw, L: l, C: c, H: h, lightInk: lightInk, darkInk: darkInk))
        }

        // Slot 5: "Other" neutral mineral slate
        let slateL = isDark ? 0.66 : 0.48
        let slateRaw = OKLCHMath.toRGB(L: slateL, C: 0.015, H: 230.0)
        swatches.append(verifiedSwatch(raw: slateRaw, L: slateL, C: 0.015, H: 230.0, lightInk: lightInk, darkInk: darkInk))
        return swatches
    }

    private static func verifiedSwatch(
        raw: RGBTriplet,
        L: Double,
        C: Double,
        H: Double,
        lightInk: RGBTriplet,
        darkInk: RGBTriplet
    ) -> SunburstSwatch {
        let whiteRatio = lightInk.contrastRatio(against: raw)
        let blackRatio = darkInk.contrastRatio(against: raw)
        if whiteRatio >= blackRatio {
            if whiteRatio >= 4.70 {
                return SunburstSwatch(fillRGB: raw, inkRGB: lightInk)
            }
            let adjusted = OKLCHMath.ensureContrast(L: L, C: C, H: H, against: lightInk, minRatio: 4.75, preferDarker: true)
            return SunburstSwatch(fillRGB: adjusted, inkRGB: lightInk)
        } else {
            if blackRatio >= 4.70 {
                return SunburstSwatch(fillRGB: raw, inkRGB: darkInk)
            }
            let adjusted = OKLCHMath.ensureContrast(L: L, C: C, H: H, against: darkInk, minRatio: 4.75, preferDarker: false)
            return SunburstSwatch(fillRGB: adjusted, inkRGB: darkInk)
        }
    }

    private static func makeGlyphPalette(
        hue: Double,
        style: PrismColorStyle,
        isDark: Bool,
        baseC: Double,
        neutral: Bool
    ) -> GlyphBadgePalette {
        if style == .monochrome || neutral {
            let fill = OKLCHMath.toRGB(L: isDark ? 0.44 : 0.45, C: style == .monochrome ? 0.0 : 0.014, H: hue)
            return GlyphBadgePalette(fillRGB: fill, inkRGB: RGBTriplet.pureWhite)
        }
        let c = clamp(baseC, 0.075, 0.135)
        let fill = OKLCHMath.ensureContrast(
            L: isDark ? 0.56 : 0.52,
            C: c,
            H: hue,
            against: RGBTriplet.pureWhite,
            minRatio: 4.5,
            preferDarker: true
        )
        return GlyphBadgePalette(fillRGB: fill, inkRGB: RGBTriplet.pureWhite)
    }
}
