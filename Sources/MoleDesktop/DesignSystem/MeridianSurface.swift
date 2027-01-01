import AppKit
import SwiftUI
import MoleDesktopCore

// MARK: - Concentric Continuous Superellipse Radii & Layout Metrics

public enum MeridianMetrics {
    public static let defaultWindowSize = CGSize(width: 1120, height: 740)
    public static let minWindowSize = CGSize(width: 980, height: 640)
    public static let settingsDefaultSize = CGSize(width: 760, height: 540)
    public static let settingsMinSize = CGSize(width: 740, height: 520)
    public static let settingsSidebarWidth: CGFloat = 200
    public static let topBarHeight: CGFloat = 52
    public static let collectorBarHeight: CGFloat = 58
    public static let collectorBottomInset: CGFloat = 82

    // Concentric Superellipse Corner Radii (Spec §1.1)
    public static let heroCardRadius: CGFloat = 18
    public static let cardRadius: CGFloat = 14
    public static let blockRadius: CGFloat = 10
    public static let controlRadius: CGFloat = 8
    public static let badgeRadius: CGFloat = 7
    public static let keycapRadius: CGFloat = 5
}

// MARK: - Analytical Shadow Presets (Spec §1.2B)

public enum PrismShadowStyle: Sendable {
    case none
    case elevatedCard // e1: Hero dashboard cards
    case floatingDock // dockShadows: SafeCollectorBar, Command Palette, Floating Capsule
}

public struct PrismShadowModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    let style: PrismShadowStyle

    public func body(content: Content) -> some View {
        switch style {
        case .none:
            content
        case .elevatedCard:
            if theme.isDark {
                content
                    .shadow(color: .black.opacity(0.26), radius: 12, x: 0, y: 5)
            } else {
                content
                    .shadow(color: .black.opacity(0.045), radius: 10, x: 0, y: 4)
                    .shadow(color: .black.opacity(0.025), radius: 1.5, x: 0, y: 0.5)
            }
        case .floatingDock:
            if theme.isDark {
                content
                    .shadow(color: .black.opacity(0.32), radius: 18, x: 0, y: 8)
            } else {
                content
                    .shadow(color: .black.opacity(0.08), radius: 16, x: 0, y: 6)
                    .shadow(color: .black.opacity(0.04), radius: 2, x: 0, y: 1)
            }
        }
    }
}

public extension View {
    func prismShadow(_ style: PrismShadowStyle) -> some View {
        modifier(PrismShadowModifier(style: style))
    }
}

// MARK: - Auto-Stepping Surface Containers (Spec §1.2A)

/// Primary borderless luminance-stepped container inspired by `prism_ui`.
/// Automatically steps `meridianSurfaceLevel` to `.next` so nested cards/blocks never collide.
public struct PrismCard<Content: View>: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.meridianSurfaceLevel) private var parentLevel
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let explicitLevel: MeridianSurfaceLevel?
    private let shadow: PrismShadowStyle
    private let fillHeight: Bool
    private let content: Content

    public init(
        padding: CGFloat = 16,
        cornerRadius: CGFloat = MeridianMetrics.cardRadius,
        level: MeridianSurfaceLevel? = nil,
        shadow: PrismShadowStyle = .none,
        fillHeight: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.explicitLevel = level
        self.shadow = shadow
        self.fillHeight = fillHeight
        self.content = content()
    }

    public var body: some View {
        let resolvedLevel = explicitLevel ?? parentLevel.next
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let onePx = 1.0 / max(displayScale, 1.0)
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)

        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background(
                hudUsesLiquidGlass ? glass.cardFill : theme.surfaceColor(for: resolvedLevel),
                in: shape
            )
            .overlay {
                if hudUsesLiquidGlass && contrast != .increased {
                    shape.strokeBorder(glass.cardBorderGradient, lineWidth: max(0.5, onePx))
                } else {
                    shape.strokeBorder(
                        contrast == .increased ? theme.controlBorder : theme.cardOpticalStroke,
                        lineWidth: contrast == .increased ? 1.0 : onePx
                    )
                }
            }
            .prismShadow(shadow)
            .environment(\.meridianSurfaceLevel, resolvedLevel)
    }
}

/// Nested block/well container (`SurfaceLevel.block` or `.next`) for metric wells inside cards.
public struct PrismBlock<Content: View>: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.meridianSurfaceLevel) private var parentLevel
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass

    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let content: Content

    public init(
        padding: CGFloat = 10,
        cornerRadius: CGFloat = MeridianMetrics.blockRadius,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        let level = parentLevel.next
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
        content
            .padding(padding)
            .background(
                hudUsesLiquidGlass ? glass.wellFill : theme.surfaceColor(for: level),
                in: shape
            )
            .environment(\.meridianSurfaceLevel, level)
    }
}

// MARK: - Strict Whitelisted Frosted Glass Surface (Spec §1.1 Item 7)

/// Allowed strictly on the 4 whitelisted chrome surfaces:
/// 1. Settings Sidebar  2. Top Capsule Rail & Bottom SafeCollectorBar  3. ⌘K Palette  4. MenuBar HUD.
/// Automatically degrades 100% to opaque `SurfaceLevel.floating` when Reduce Transparency or user toggle disables glass.
public struct PrismGlassSurface: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.meridianUseFrostedGlass) private var useFrostedGlass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    let cornerRadius: CGFloat
    let tintOpacity: Double
    let rimColor: Color?

    public init(cornerRadius: CGFloat, tintOpacity: Double = 0.78, rimColor: Color? = nil) {
        self.cornerRadius = cornerRadius
        self.tintOpacity = tintOpacity
        self.rimColor = rimColor
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let strokeColor = contrast == .increased
            ? theme.controlBorder
            : (rimColor ?? (theme.isDark ? Color.white.opacity(0.11) : theme.inkPrimary.opacity(0.09)))
        let strokeWidth: CGFloat = contrast == .increased ? 1.0 : max(0.67, 1.0 / max(displayScale, 1.0))

        if reduceTransparency || !useFrostedGlass {
            content
                .background(theme.floating, in: shape)
                .overlay(shape.strokeBorder(strokeColor, lineWidth: strokeWidth))
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(theme.floating.opacity(tintOpacity), in: shape)
                .overlay(shape.strokeBorder(strokeColor, lineWidth: strokeWidth))
        }
    }
}

public extension View {
    func prismGlassSurface(
        cornerRadius: CGFloat,
        tintOpacity: Double = 0.78,
        rimColor: Color? = nil
    ) -> some View {
        modifier(PrismGlassSurface(cornerRadius: cornerRadius, tintOpacity: tintOpacity, rimColor: rimColor))
    }
}

// MARK: - Native NSVisualEffectView Sidebar Backdrop (Settings Left Pane)

public struct SidebarVisualEffectView: NSViewRepresentable {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.meridianUseFrostedGlass) private var useFrostedGlass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init() {}

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if reduceTransparency || !useFrostedGlass {
            nsView.state = .inactive
            nsView.wantsLayer = true
            nsView.layer?.backgroundColor = theme.chromeSidebarRGB.nsColor.cgColor
        } else {
            nsView.state = .followsWindowActiveState
            nsView.material = .sidebar
            nsView.blendingMode = .behindWindow
            nsView.wantsLayer = true
            nsView.layer?.backgroundColor = theme.chromeSidebarRGB.nsColor.withAlphaComponent(theme.isDark ? 0.42 : 0.48).cgColor
        }
    }
}

// MARK: - Functional Domain Glyph Badge (Spec §1.1 Item 6)

public struct PrismGlyphBadge: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.meridianUseFilledBadges) private var useFilledBadges

    private let systemImage: String
    private let tone: PrismGlyphTone
    private let size: CGFloat
    private let iconSize: CGFloat?

    public init(
        _ systemImage: String,
        tone: PrismGlyphTone = .connection,
        size: CGFloat = 26,
        iconSize: CGFloat? = nil
    ) {
        self.systemImage = systemImage
        self.tone = tone
        self.size = size
        self.iconSize = iconSize
    }

    public var body: some View {
        let palette = theme.glyphBadge(for: tone)
        let corner = max(5, floor(size * 0.25))
        let symbolSize = iconSize ?? floor(size * 0.50)

        if useFilledBadges {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(palette.fill)
                    .frame(width: size, height: size)
                Image(systemName: systemImage)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(palette.ink)
            }
        } else {
            Image(systemName: systemImage)
                .font(.system(size: symbolSize + 1.5, weight: .medium))
                .foregroundStyle(theme.inkSecondary)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - High-Resolution App Icon View (Obsidian / Porcelain with Graceful Fallback)

public struct MeridianAppIconView: View {
    @Environment(\.meridianTheme) private var theme

    private let variant: AppIconVariant
    private let size: CGFloat
    private let cornerRadius: CGFloat?

    public init(variant: AppIconVariant = .obsidian, size: CGFloat = 48, cornerRadius: CGFloat? = nil) {
        self.variant = variant
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let radius = cornerRadius ?? floor(size * 0.2237)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if let image = ThemeStore.loadCenteredAppIconImage(for: variant) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
                )
                .shadow(
                    color: .black.opacity(theme.isDark ? 0.28 : 0.10),
                    radius: max(1.5, size * 0.075),
                    x: 0,
                    y: max(0.75, size * 0.03)
                )
        } else {
            ZStack {
                shape
                    .fill(theme.primaryFill)
                    .frame(width: size, height: size)
                Image(systemName: "dial.medium.fill")
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(theme.onPrimaryFill)
            }
        }
    }
}
