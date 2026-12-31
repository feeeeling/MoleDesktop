import SwiftUI
import AppKit
import MoleDesktopCore

/// Legacy-named metrics & motion tokens updated for MoleDesktop v2.0「Meridian × Prism」.
/// All UI views read dynamic colors from `@Environment(\.meridianTheme)` rather than static constants.
public enum WorkbenchMetrics {
    public static let grid: CGFloat = 4
    public static let railWidth: CGFloat = 84
    public static let railCompactWidth: CGFloat = 56
    public static let toolbarHeight: CGFloat = 44
    public static let inspectorWidth: CGFloat = 336
    public static let rowCompact: CGFloat = 32
    public static let rowStandard: CGFloat = 36
    public static let stagingBarHeight: CGFloat = 58

    public static let defaultWindowSize = MeridianMetrics.defaultWindowSize
    public static let minWindowSize = MeridianMetrics.minWindowSize

    public static let windowRadius: CGFloat = 14
    public static let cardRadius: CGFloat = MeridianMetrics.cardRadius
    public static let controlRadius: CGFloat = MeridianMetrics.controlRadius
    public static let keycapRadius: CGFloat = MeridianMetrics.keycapRadius

    public static func concentricRadius(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(0, outer - padding)
    }
}

/// System-wide restrained physical motion & tactile curve tokens.
/// Every animation helper strictly honors `@Environment(\.accessibilityReduceMotion)`.
public enum WorkbenchMotion {
    public static let hoverEnter: Double = 0.085
    public static let hoverExit: Double = 0.12
    public static let disclosureOpen: Double = 0.16
    public static let disclosureClose: Double = 0.12
    public static let indicatorDuration: Double = 0.28
    public static let stageDuration: Double = 0.21
    public static let inspectorDuration: Double = 0.23
    public static let themeCrossfadeDuration: Double = 0.22

    /// Crisp pointer hover feedback: 85ms enter / 120ms exit.
    public static func hover(entering: Bool, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: entering ? hoverEnter : hoverExit)
    }

    /// Tactile button / card / checkbox press rebound.
    public static func press(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72)
    }

    /// Shared spring for segmented rails, top capsules, and `matchedGeometryEffect` sliders.
    public static func tabSlide(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)
    }

    /// Smooth 210ms elastic transition for main workspace stage switches (`⌘1`–`⌘5` / Settings).
    public static func stageTransition(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: stageDuration, dampingFraction: 0.88)
    }

    /// Smooth 230ms slide/expand curve for right-hand details inspector (`⌘⌥I`).
    public static func inspectorToggle(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: inspectorDuration, dampingFraction: 0.86)
    }

    /// Fluid interpolation spring for gauges, bars, core load columns, and rolling figures.
    public static func dataMeter(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.84)
    }

    /// Ink-like crossfade when switching theme seed, color style, frosted glass, or appearance mode.
    public static func themeCrossfade(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: themeCrossfadeDuration)
    }

    /// Crisp floating spring for `⌘K` palette, `SafeCollectorBar`, and feedback banners.
    public static func panelSpring(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)
    }

    /// Disclosure group / accordion expand & collapse.
    public static func disclosure(opening: Bool, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: opening ? disclosureOpen : disclosureClose)
    }
}

/// Backward-compatible dynamic fallback helper for non-View callers (e.g. Canvas helpers that receive theme explicitly).
public enum WorkbenchPalette {
    public typealias TreemapSwatch = SunburstSwatch
}
