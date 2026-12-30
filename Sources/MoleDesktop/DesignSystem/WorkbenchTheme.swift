import SwiftUI
import AppKit

/// Dual-mode sRGB semantic palette for Mole Workbench — Quiet Precision (Option D).
/// Body text maintains >= 4.5:1 contrast; icons & control borders maintain >= 3.0:1.
public enum WorkbenchPalette {
    public struct TreemapSwatch: Sendable {
        public let fill: Color
        public let ink: Color

        public init(fill: Color, ink: Color) {
            self.fill = fill
            self.ink = ink
        }
    }

    // MARK: - Surfaces
    public static let canvas = dynamic(light: 0xFFFFFF, dark: 0x202326)
    public static let surface = dynamic(light: 0xF5F7F8, dark: 0x272B2F)
    public static let inset = dynamic(light: 0xEAEFF1, dark: 0x30353A)
    public static let selection = dynamic(light: 0xDCF2E9, dark: 0x183F35)

    // MARK: - Typography & Icons
    public static let ink = dynamic(light: 0x192127, dark: 0xF3F6F7)
    public static let secondary = dynamic(light: 0x414E57, dark: 0xD1D9DE)
    public static let muted = dynamic(light: 0x56636C, dark: 0xACBBC4)

    // MARK: - Brand Emerald & Primary Actions (Dark #0B1F16 on #34C782 = 7.89:1)
    public static let accent = dynamic(light: 0x006649, dark: 0x34C782)
    public static let accentText = dynamic(light: 0x006649, dark: 0x6EE2AC)
    public static let actionFill = dynamic(light: 0x007452, dark: 0x34C782)
    public static let onAction = dynamic(light: 0xFFFFFF, dark: 0x0B1F16)

    // MARK: - Semantic Status & Destructive Coral
    public static let amber = dynamic(light: 0x7F4B04, dark: 0xF6C37C)
    public static let coral = dynamic(light: 0xA12E43, dark: 0xFF9AA6)
    public static let destructiveFill = dynamic(light: 0xB3263E, dark: 0xF26D78)
    public static let onDestructive = dynamic(light: 0xFFFFFF, dark: 0x2A0B10)
    public static let slate = dynamic(light: 0x536774, dark: 0xA3B6C2)

    // MARK: - Soft Tonal Fills
    public static let accentSoft = dynamic(light: 0x006649, dark: 0x34C782, lightAlpha: 0.10, darkAlpha: 0.14)
    public static let amberSoft = dynamic(light: 0x7F4B04, dark: 0xF6C37C, lightAlpha: 0.09, darkAlpha: 0.14)
    public static let coralSoft = dynamic(light: 0xA12E43, dark: 0xFF9AA6, lightAlpha: 0.09, darkAlpha: 0.14)

    // MARK: - Structural Outlines & Hairlines
    public static let outline = dynamic(light: 0x788188, dark: 0x87959F)
    public static let hairlineStrong = dynamic(light: 0x6C747A, dark: 0x93A0A9)
    public static let hairlineSubtle = dynamic(light: 0xDCE2E6, dark: 0x393F46)

    /// Six-step opaque Treemap palette with fixed local ink polarity across Light & Dark.
    /// Step 3 deepened from #657986 (4.53:1) to #586C79 (5.71:1 vs #FFFFFF) for comfortable >= 4.5:1 small-text margin (R3-24).
    public static let treemapSwatches: [TreemapSwatch] = [
        TreemapSwatch(fill: fixed(0x006649), ink: fixed(0xFFFFFF)),
        TreemapSwatch(fill: fixed(0x445967), ink: fixed(0xFFFFFF)),
        TreemapSwatch(fill: fixed(0x586C79), ink: fixed(0xFFFFFF)),
        TreemapSwatch(fill: fixed(0xB1C0C8), ink: fixed(0x192127)),
        TreemapSwatch(fill: fixed(0xCBD5DA), ink: fixed(0x192127)),
        TreemapSwatch(fill: fixed(0xE1E7EB), ink: fixed(0x192127))
    ]

    private static func dynamic(
        light: UInt32,
        dark: UInt32,
        lightAlpha: CGFloat = 1.0,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return nsColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    private static func fixed(_ hex: UInt32, alpha: CGFloat = 1.0) -> Color {
        Color(nsColor: nsColor(hex: hex, alpha: alpha))
    }

    private static func nsColor(hex: UInt32, alpha: CGFloat) -> NSColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

/// Spatial rhythm (4pt grid), window breakpoints, and concentric corner radii.
public enum WorkbenchMetrics {
    public static let grid: CGFloat = 4
    public static let railWidth: CGFloat = 84
    public static let railCompactWidth: CGFloat = 56
    public static let toolbarHeight: CGFloat = 44
    public static let inspectorWidth: CGFloat = 312
    public static let rowCompact: CGFloat = 28
    public static let rowStandard: CGFloat = 32
    public static let stagingBarHeight: CGFloat = 56

    public static let defaultWindowSize = CGSize(width: 1120, height: 740)
    public static let minWindowSize = CGSize(width: 980, height: 640)

    public static let windowRadius: CGFloat = 12
    public static let cardRadius: CGFloat = 10
    public static let controlRadius: CGFloat = 7
    public static let keycapRadius: CGFloat = 4

    public static func concentricRadius(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(0, outer - padding)
    }
}

/// Zero-displacement interaction timing tokens.
public enum WorkbenchMotion {
    public static let hoverEnter: Double = 0.10
    public static let hoverExit: Double = 0.08
    public static let disclosureOpen: Double = 0.16
    public static let disclosureClose: Double = 0.12

    public static func hover(entering: Bool, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: entering ? hoverEnter : hoverExit)
    }

    public static func disclosure(opening: Bool, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: opening ? disclosureOpen : disclosureClose)
    }
}

/// Progressive Chrome material gating for macOS 14–15 with macOS 26+ hook and Reduce Transparency fallback.
public struct WorkbenchChromeBackdrop: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.displayScale) private var displayScale

    public init() {}

    public func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(WorkbenchPalette.surface)
                .overlay(
                    Rectangle()
                        .strokeBorder(WorkbenchPalette.outline, lineWidth: 1.0 / max(displayScale, 1.0))
                        .allowsHitTesting(false)
                )
        } else if #available(macOS 26, *) {
            content.background(.regularMaterial)
        } else {
            content.background(.regularMaterial)
        }
    }
}

public extension View {
    func workbenchChromeBackdrop() -> some View {
        modifier(WorkbenchChromeBackdrop())
    }
}

#Preview("Workbench Theme Swatches") {
    HStack(spacing: 10) {
        Text("Move to Trash")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(WorkbenchPalette.onAction)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(WorkbenchPalette.actionFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        Text("Uninstall App")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(WorkbenchPalette.onDestructive)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(WorkbenchPalette.destructiveFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
    .padding(16)
    .background(WorkbenchPalette.surface)
}
