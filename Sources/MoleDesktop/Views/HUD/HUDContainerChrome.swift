import AppKit
import Observation
import QuartzCore
import SwiftUI
import MoleDesktopCore

// MARK: - HUD Layout Constants & Environment Keys

enum HUDLayoutMetrics {
    static let primaryColumnWidth: CGFloat = HUDPanelPlacementGeometry.defaultPrimaryWidth
    static let detailColumnWidth: CGFloat = HUDPanelPlacementGeometry.defaultDetailWidth
    static let detailDividerWidth: CGFloat = HUDPanelPlacementGeometry.defaultDividerWidth
    static let sideBySideTotalWidth: CGFloat = primaryColumnWidth + detailDividerWidth + detailColumnWidth
    static let minScreenWidthForSideBySide: CGFloat = sideBySideTotalWidth + HUDPanelPlacementGeometry.defaultHorizontalPadding * 2
    static let panelCornerRadius: CGFloat = 16
    static let liquidGlassPanelCornerRadius: CGFloat = 22
    static let maxPanelHeightCap: CGFloat = HUDPanelPlacementGeometry.defaultMaxHeightCap

    static func panelCornerRadius(for material: HUDMaterialStyle) -> CGFloat {
        material == .liquidGlass ? liquidGlassPanelCornerRadius : panelCornerRadius
    }
    static let minPanelHeight: CGFloat = HUDPanelPlacementGeometry.defaultMinHeight
    static let defaultMaxPanelHeight: CGFloat = 680
    static let screenVerticalMargin: CGFloat = HUDPanelPlacementGeometry.defaultScreenVerticalMargin
    static let screenHorizontalPadding: CGFloat = HUDPanelPlacementGeometry.defaultHorizontalPadding
    static let panelTopGap: CGFloat = HUDPanelPlacementGeometry.defaultTopGap
    @MainActor static var hoverOpenDelay: TimeInterval { HUDPreferencesStore.hoverDelaySeconds }
    static let hoverCloseDelay: TimeInterval = 0.28

    /// Unified duration & smooth deceleration curve shared by AppKit `NSPanel.setFrame` and SwiftUI detail reveal.
    static let expansionDuration: TimeInterval = 0.22
    static let collapseDuration: TimeInterval = 0.18
    static var expansionTimingFunction: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
    }

    static func expansionSwiftUIAnimation(expanding: Bool, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .timingCurve(
            0.22,
            1.0,
            0.36,
            1.0,
            duration: expanding ? expansionDuration : collapseDuration
        )
    }

    static func maxPanelHeight(for screenVisibleHeight: CGFloat) -> CGFloat {
        HUDPanelPlacementGeometry.maxPanelHeight(for: screenVisibleHeight)
    }
}

private struct HUDBoldPanelTextKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct HUDPanelSideBySideEdgeKey: EnvironmentKey {
    static let defaultValue: HUDDetailPlacementEdge = .trailing
}

private struct HUDCanFitSideBySideKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

private struct HUDMaxPanelHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = HUDLayoutMetrics.defaultMaxPanelHeight
}

private struct HUDDismissActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct HUDDetailHeaderHostedExternallyKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var hudBoldPanelText: Bool {
        get { self[HUDBoldPanelTextKey.self] }
        set { self[HUDBoldPanelTextKey.self] = newValue }
    }

    var hudPanelSideBySideEdge: HUDDetailPlacementEdge {
        get { self[HUDPanelSideBySideEdgeKey.self] }
        set { self[HUDPanelSideBySideEdgeKey.self] = newValue }
    }

    var hudCanFitSideBySide: Bool {
        get { self[HUDCanFitSideBySideKey.self] }
        set { self[HUDCanFitSideBySideKey.self] = newValue }
    }

    var hudMaxPanelHeight: CGFloat {
        get { self[HUDMaxPanelHeightKey.self] }
        set { self[HUDMaxPanelHeightKey.self] = newValue }
    }

    var hudDismissAction: (() -> Void)? {
        get { self[HUDDismissActionKey.self] }
        set { self[HUDDismissActionKey.self] = newValue }
    }

    var hudDetailHeaderHostedExternally: Bool {
        get { self[HUDDetailHeaderHostedExternallyKey.self] }
        set { self[HUDDetailHeaderHostedExternallyKey.self] = newValue }
    }
}

/// Shared observable presentation state bridged between AppKit `HUDPopoverPanelController` and SwiftUI `MenuBarHUDView`.
@Observable
@MainActor
final class HUDPanelPresentationState {
    var isPresented: Bool = true
    var detailPlacementEdge: HUDDetailPlacementEdge = .trailing
    var canFitSideBySide: Bool = true
    var maxPanelHeight: CGFloat = HUDLayoutMetrics.defaultMaxPanelHeight
    /// Detail page currently mounted inside the SwiftUI tree (retained during collapse frame shrink to avoid empty-gap flicker).
    var presentedDetailPage: HUDDetailPage? = nil
    /// Synchronized reveal state (0 -> 1 on expand, 1 -> 0 on collapse) driven on the exact same timing curve as `NSPanel.setFrame`.
    var isDetailRevealed: Bool = false
}

// MARK: - Native NSVisualEffectView Backdrop

struct HUDVisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let isDark: Bool

    init(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        isDark: Bool
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.isDark = isDark
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        nsView.state = .active
        nsView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}

// MARK: - Native AppKit NSGlassEffectView Backdrop (macOS 26/27 Real Behind-Window Liquid Glass)

#if compiler(>=6.2)
@available(macOS 26.0, *)
struct HUDGlassEffectBackdrop: NSViewRepresentable {
    let cornerRadius: CGFloat
    let isDark: Bool
    let tintColor: NSColor?

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = cornerRadius
        view.tintColor = tintColor
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        let placeholder = NSView()
        placeholder.wantsLayer = true
        placeholder.layer?.isOpaque = false
        placeholder.layer?.backgroundColor = NSColor.clear.cgColor
        view.contentView = placeholder
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        if nsView.style != .regular {
            nsView.style = .regular
        }
        if abs(nsView.cornerRadius - cornerRadius) > 0.01 {
            nsView.cornerRadius = cornerRadius
        }
        nsView.tintColor = tintColor
        nsView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}
#endif

// MARK: - Three-Tier HUD Container Material Chrome

struct HUDContainerSurfaceModifier: ViewModifier {
    let materialStyle: HUDMaterialStyle
    let cornerRadius: CGFloat

    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let onePx = 1.0 / max(displayScale, 1.0)
        let borderWidth: CGFloat = contrast == .increased ? 1.0 : max(0.75, onePx)

        switch materialStyle {
        case .solid:
            content
                .background(theme.page, in: shape)
                .overlay(
                    shape.strokeBorder(
                        contrast == .increased ? theme.controlBorder : theme.controlBorder.opacity(theme.isDark ? 0.52 : 0.42),
                        lineWidth: borderWidth
                    )
                    .allowsHitTesting(false)
                )
                .clipShape(shape)

        case .classicMaterial:
            content
                .background {
                    classicBackdrop(shape: shape)
                }
                .overlay(
                    shape.strokeBorder(
                        contrast == .increased
                            ? theme.controlBorder
                            : (theme.isDark ? Color.white.opacity(0.14) : theme.inkPrimary.opacity(0.10)),
                        lineWidth: borderWidth
                    )
                    .allowsHitTesting(false)
                )
                .clipShape(shape)

        case .liquidGlass:
            liquidGlassContainer(content: content, shape: shape, borderWidth: borderWidth)
        }
    }

    @ViewBuilder
    private func classicBackdrop(shape: RoundedRectangle) -> some View {
        if reduceTransparency || isOffscreenCapture {
            ZStack {
                shape.fill(theme.floating)
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(theme.isDark ? 0.04 : 0.22),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        } else {
            ZStack {
                HUDVisualEffectBackdrop(material: .popover, blendingMode: .behindWindow, isDark: theme.isDark)
                shape.fill(theme.page.opacity(theme.isDark ? 0.56 : 0.64))
            }
            .clipShape(shape)
        }
    }

    @ViewBuilder
    private func liquidGlassContainer(
        content: Content,
        shape: RoundedRectangle,
        borderWidth: CGFloat
    ) -> some View {
        if reduceTransparency {
            content
                .background(theme.page, in: shape)
                .overlay(
                    shape.strokeBorder(
                        contrast == .increased ? theme.controlBorder : theme.controlBorder.opacity(theme.isDark ? 0.56 : 0.45),
                        lineWidth: max(borderWidth, 0.9)
                    )
                    .allowsHitTesting(false)
                )
                .clipShape(shape)
        } else if !isOffscreenCapture {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                // Pure Status-Trio-aligned native Liquid Glass: zero extra tint wash lets behind-window light refract cleanly.
                content
                    .background {
                        HUDGlassEffectBackdrop(
                            cornerRadius: cornerRadius,
                            isDark: theme.isDark,
                            tintColor: nil
                        )
                    }
                    .overlay(liquidGlassRim(shape: shape, borderWidth: borderWidth, nativeGlassHost: true))
                    .clipShape(shape)
            } else {
                refractiveOpticalGlassFallback(content: content, shape: shape, borderWidth: borderWidth, liveVibrancy: true)
            }
            #else
            refractiveOpticalGlassFallback(content: content, shape: shape, borderWidth: borderWidth, liveVibrancy: true)
            #endif
        } else {
            // Offscreen 2x Retina capture over within-window wallpaper: use true translucent
            // optical glass layers that genuinely transmit the behind-panel wallpaper while preserving crisp contrast.
            refractiveOpticalGlassFallback(content: content, shape: shape, borderWidth: borderWidth, liveVibrancy: false)
        }
    }

    private func refractiveOpticalGlassFallback(
        content: Content,
        shape: RoundedRectangle,
        borderWidth: CGFloat,
        liveVibrancy: Bool
    ) -> some View {
        content
            .background {
                ZStack {
                    if liveVibrancy {
                        HUDVisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow, isDark: theme.isDark)
                        shape.fill(theme.page.opacity(theme.isDark ? 0.025 : 0.02))
                    } else {
                        // Offscreen 2x Retina capture: NSView.cacheDisplay rasterizes .ultraThinMaterial
                        // as opaque grey, so composite a single airy optical veil that mirrors pure
                        // native Liquid Glass clarity over vivid bright & dark wallpapers.
                        shape.fill(
                            theme.isDark
                                ? Color(red: 0.05, green: 0.07, blue: 0.10).opacity(0.28)
                                : Color.white.opacity(0.20)
                        )
                    }
                    // Whisper-light specular top highlight (no milky wash)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(theme.isDark ? 0.055 : 0.15),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.42)
                        )
                    )
                }
                .clipShape(shape)
            }
            .overlay(liquidGlassRim(shape: shape, borderWidth: borderWidth, nativeGlassHost: false))
            .clipShape(shape)
    }

    private func liquidGlassRim(
        shape: RoundedRectangle,
        borderWidth: CGFloat,
        nativeGlassHost: Bool
    ) -> some View {
        let outerWidth: CGFloat = contrast == .increased ? 1.0 : (nativeGlassHost ? 0.5 : max(borderWidth, 0.75))
        let rimGradient = LinearGradient(
            colors: nativeGlassHost
                ? [
                    Color.white.opacity(theme.isDark ? 0.11 : 0.24),
                    Color.white.opacity(theme.isDark ? 0.03 : 0.07),
                    Color.clear
                ]
                : [
                    Color.white.opacity(theme.isDark ? 0.18 : 0.48),
                    Color.white.opacity(theme.isDark ? 0.06 : 0.16),
                    (theme.isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.05))
                ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        return ZStack {
            shape.strokeBorder(
                contrast == .increased ? AnyShapeStyle(theme.controlBorder) : AnyShapeStyle(rimGradient),
                lineWidth: outerWidth
            )
            if !nativeGlassHost && contrast != .increased {
                shape
                    .inset(by: outerWidth)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(theme.isDark ? 0.05 : 0.18),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.28)
                        ),
                        lineWidth: 0.5
                    )
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Minimalist HUD Shared Primitives (Status-Trio-Aligned Quiet Restraint)

/// Clean monochrome circular icon plate (Status-Trio-aligned) replacing boxy badges across the HUD.
struct HUDNeutralIconPlate: View {
    let systemImage: String
    var size: CGFloat = 24
    var iconSize: CGFloat = 11
    var tint: Color? = nil
    var circular: Bool = true

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass

    var body: some View {
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
        let corner = max(6, floor(size * 0.28))
        let hairlineStroke = theme.isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.055)

        ZStack {
            if circular {
                Circle()
                    .fill(glass.neutralIconPlate)
                    .overlay(
                        Circle()
                            .strokeBorder(hairlineStroke, lineWidth: 0.5)
                    )
                    .frame(width: size, height: size)
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(glass.neutralIconPlate)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(hairlineStroke, lineWidth: 0.5)
                    )
                    .frame(width: size, height: size)
            }
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(tint ?? theme.inkPrimary.opacity(0.78))
        }
        .accessibilityHidden(true)
    }
}

/// Restrained inline status readout: crisp micro dot + clean text (no saturated capsule slab).
struct HUDQuietStatusLabel: View {
    let text: String
    let dotColor: Color
    var textColor: Color? = nil
    var fontSize: CGFloat = 10.2

    @Environment(\.meridianTheme) private var theme

    var body: some View {
        HStack(spacing: 4.5) {
            Circle()
                .fill(dotColor)
                .frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: fontSize, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(textColor ?? theme.inkSecondary)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}

enum HUDGlassButtonEmphasis: Sendable {
    case neutral
    case subtleAccent
    case subtleCaution
    case subtleDanger
}

/// Lightweight, airy glass action button replacing heavy solid emerald/amber blocks across the HUD.
struct HUDGlassActionButtonStyle: ButtonStyle {
    var emphasis: HUDGlassButtonEmphasis = .neutral
    var cornerRadius: CGFloat = 9
    var horizontalPadding: CGFloat = 11
    var height: CGFloat? = 30

    func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            emphasis: emphasis,
            cornerRadius: cornerRadius,
            horizontalPadding: horizontalPadding,
            height: height
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let emphasis: HUDGlassButtonEmphasis
        let cornerRadius: CGFloat
        let horizontalPadding: CGFloat
        let height: CGFloat?

        @Environment(\.meridianTheme) private var theme
        @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var isHovered = false

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled

            let fgColor: Color = {
                guard isEnabled else { return theme.inkTertiary }
                switch emphasis {
                case .neutral: return theme.inkPrimary
                case .subtleAccent: return theme.primaryInk
                case .subtleCaution: return theme.warningInk
                case .subtleDanger: return theme.dangerInk
                }
            }()

            let baseFill: Color = {
                switch emphasis {
                case .neutral:
                    return hudUsesLiquidGlass
                        ? (theme.isDark ? Color.white.opacity(0.065) : Color.white.opacity(0.24))
                        : theme.card
                case .subtleAccent:
                    return theme.primaryFill.opacity(theme.isDark ? 0.16 : 0.11)
                case .subtleCaution:
                    return theme.warningFill.opacity(theme.isDark ? 0.14 : 0.11)
                case .subtleDanger:
                    return theme.dangerFill.opacity(theme.isDark ? 0.16 : 0.11)
                }
            }()

            let strokeColor: Color = {
                if contrast == .increased { return theme.controlBorder }
                switch emphasis {
                case .neutral:
                    return activeHover
                        ? theme.controlBorder.opacity(0.55)
                        : (hudUsesLiquidGlass
                            ? (theme.isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08))
                            : theme.cardOpticalStroke)
                case .subtleAccent:
                    return theme.primaryFill.opacity(activeHover ? 0.45 : 0.28)
                case .subtleCaution:
                    return theme.warningInk.opacity(activeHover ? 0.42 : 0.26)
                case .subtleDanger:
                    return theme.dangerInk.opacity(activeHover ? 0.45 : 0.28)
                }
            }()

            configuration.label
                .foregroundStyle(fgColor)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .padding(.vertical, height == nil ? 5.5 : 0)
                .background {
                    ZStack {
                        shape.fill(baseFill)
                        if activeHover || pressed {
                            shape.fill(
                                pressed
                                    ? theme.inkPrimary.opacity(theme.isDark ? 0.11 : 0.075)
                                    : (hudUsesLiquidGlass
                                        ? Color.white.opacity(theme.isDark ? 0.05 : 0.16)
                                        : theme.hoverFill)
                            )
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        strokeColor,
                        lineWidth: contrast == .increased ? 1.0 : 0.65
                    )
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1.0 : 0.52)
                .scaleEffect(pressed && !suppressMotion ? 0.975 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
                .onHover { isHovered = $0 }
                .onDisappear { isHovered = false }
        }
    }
}

/// Compact capsule variant of `HUDGlassActionButtonStyle` for inline card actions (e.g. Scan, Grant).
struct HUDGlassPillButtonStyle: ButtonStyle {
    var emphasis: HUDGlassButtonEmphasis = .neutral
    var horizontalPadding: CGFloat = 9
    var verticalPadding: CGFloat = 3.5

    func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            emphasis: emphasis,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let emphasis: HUDGlassButtonEmphasis
        let horizontalPadding: CGFloat
        let verticalPadding: CGFloat

        @Environment(\.meridianTheme) private var theme
        @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var isHovered = false

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            let shape = Capsule(style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled

            let fgColor: Color = {
                guard isEnabled else { return theme.inkTertiary }
                switch emphasis {
                case .neutral: return theme.inkPrimary.opacity(0.88)
                case .subtleAccent: return theme.primaryInk
                case .subtleCaution: return theme.warningInk
                case .subtleDanger: return theme.dangerInk
                }
            }()

            let baseFill: Color = {
                switch emphasis {
                case .neutral:
                    return hudUsesLiquidGlass
                        ? (theme.isDark ? Color.white.opacity(0.065) : Color.white.opacity(0.24))
                        : theme.block
                case .subtleAccent:
                    return theme.primaryFill.opacity(theme.isDark ? 0.16 : 0.10)
                case .subtleCaution:
                    return theme.warningFill.opacity(theme.isDark ? 0.14 : 0.10)
                case .subtleDanger:
                    return theme.dangerFill.opacity(theme.isDark ? 0.16 : 0.10)
                }
            }()

            let strokeColor: Color = {
                if contrast == .increased { return theme.controlBorder }
                switch emphasis {
                case .neutral:
                    return hudUsesLiquidGlass
                        ? (theme.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.075))
                        : theme.cardOpticalStroke
                case .subtleAccent:
                    return theme.primaryFill.opacity(0.28)
                case .subtleCaution:
                    return theme.warningInk.opacity(0.26)
                case .subtleDanger:
                    return theme.dangerInk.opacity(0.28)
                }
            }()

            configuration.label
                .foregroundStyle(fgColor)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background {
                    ZStack {
                        shape.fill(baseFill)
                        if activeHover || pressed {
                            shape.fill(
                                pressed
                                    ? theme.inkPrimary.opacity(theme.isDark ? 0.10 : 0.07)
                                    : (hudUsesLiquidGlass ? Color.white.opacity(theme.isDark ? 0.05 : 0.16) : theme.hoverFill)
                            )
                        }
                    }
                }
                .overlay(shape.strokeBorder(strokeColor, lineWidth: contrast == .increased ? 1.0 : 0.6))
                .contentShape(shape)
                .opacity(isEnabled ? 1.0 : 0.52)
                .scaleEffect(pressed && !suppressMotion ? 0.965 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
                .onHover { isHovered = $0 }
                .onDisappear { isHovered = false }
        }
    }
}

// MARK: - Open Animation & Panel Typography Modifiers

struct HUDOpenPresentationModifier: ViewModifier {
    let style: HUDOpenAnimationStyle
    let isPresented: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var suppressMotion: Bool {
        reduceMotion || isOffscreenCapture || style == .none
    }

    private var resting: Bool {
        suppressMotion ? true : isPresented
    }

    private var yOffset: CGFloat {
        guard !resting else { return 0 }
        switch style {
        case .drop: return -10
        case .slide: return -16
        case .fade, .quick, .none: return 0
        }
    }

    private var scale: CGFloat {
        guard !resting else { return 1.0 }
        switch style {
        case .drop: return 0.975
        case .quick: return 0.955
        case .fade, .slide, .none: return 1.0
        }
    }

    private var presentationAnimation: Animation? {
        guard !suppressMotion else { return nil }
        switch style {
        case .drop:
            return .spring(response: 0.24, dampingFraction: 0.84)
        case .fade:
            return .easeOut(duration: 0.16)
        case .slide:
            return .spring(response: 0.25, dampingFraction: 0.88)
        case .quick:
            return .spring(response: 0.16, dampingFraction: 0.86)
        case .none:
            return nil
        }
    }

    func body(content: Content) -> some View {
        content
            .opacity(resting ? 1.0 : 0.0)
            .scaleEffect(scale, anchor: .top)
            .offset(y: yOffset)
            .animation(presentationAnimation, value: isPresented)
    }
}

struct HUDPanelTypographyModifier: ViewModifier {
    let bold: Bool

    func body(content: Content) -> some View {
        content
            .fontWeight(bold ? .medium : nil)
            .environment(\.hudBoldPanelText, bold)
    }
}

extension View {
    func hudContainerSurface(
        material: HUDMaterialStyle,
        cornerRadius: CGFloat = HUDLayoutMetrics.panelCornerRadius
    ) -> some View {
        modifier(HUDContainerSurfaceModifier(materialStyle: material, cornerRadius: cornerRadius))
    }

    func hudOpenPresentation(style: HUDOpenAnimationStyle, isPresented: Bool) -> some View {
        modifier(HUDOpenPresentationModifier(style: style, isPresented: isPresented))
    }

    func hudPanelTypography(bold: Bool) -> some View {
        modifier(HUDPanelTypographyModifier(bold: bold))
    }
}

// MARK: - AppKit Floating NSPanel & Menu Bar Hover-to-Open Controller

/// Non-activating floating panel that accepts key focus for controls/Esc without stealing main-window status.
final class HUDFloatingPanel: NSPanel {
    var onDismissRequest: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onDismissRequest?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onDismissRequest?()
            return
        }
        super.keyDown(with: event)
    }
}

/// Transparent NSHostingView subclass guaranteeing clear layer backing inside borderless floating panels
/// so native Liquid Glass corners never exhibit opaque square fringes.
private final class TransparentHUDHostingView<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

/// Zero-hit-test SwiftUI host inside `NSStatusBarButton` so native button clicks & highlights remain intact.
private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    var onFittingWidthChange: ((CGFloat) -> Void)?
    private var lastReportedWidth: CGFloat = 0

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        reportFittingWidthIfNeeded()
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        Task { @MainActor [weak self] in
            self?.reportFittingWidthIfNeeded()
        }
    }

    func reportFittingWidthIfNeeded() {
        let measured = ceil(fittingSize.width)
        guard measured > 0 else { return }
        if abs(measured - lastReportedWidth) >= 1.5 {
            lastReportedWidth = measured
            onFittingWidthChange?(measured)
        }
    }
}

/// Invisible mouse-enter/exit tracker attached to `NSStatusBarButton` or the floating panel container.
private final class HoverTrackingOverlayView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onMouseExited?()
    }
}

private struct HUDMeasuredSizePreferenceKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

/// SwiftUI bridge hosting `MenuBarHUDView` inside `HUDFloatingPanel` with live size & state sync.
private struct HUDPanelRootHostView: View {
    let state: AppState
    let presentation: HUDPanelPresentationState
    let onDismiss: () -> Void
    let onContentSizeChange: (CGSize) -> Void
    let onDetailStateChange: () -> Void
    let onChromeStyleChange: () -> Void

    var body: some View {
        MenuBarHUDView(
            state: state,
            previewDetailPage: nil,
            presentation: presentation,
            lifecycleManagedExternally: true
        )
        .environment(\.hudPanelSideBySideEdge, presentation.detailPlacementEdge)
        .environment(\.hudCanFitSideBySide, presentation.canFitSideBySide)
        .environment(\.hudMaxPanelHeight, presentation.maxPanelHeight)
        .environment(\.hudDismissAction, onDismiss)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .preference(key: HUDMeasuredSizePreferenceKey.self, value: proxy.size)
            }
        )
        .onPreferenceChange(HUDMeasuredSizePreferenceKey.self) { size in
            onContentSizeChange(size)
        }
        .onChange(of: state.hudTelemetry.activeDetailPage) { _, _ in
            onDetailStateChange()
        }
        .onChange(of: state.hudPreferences.sideBySideDetailsEnabled) { _, _ in
            onDetailStateChange()
        }
        .onChange(of: state.hudPreferences.visibleModules) { _, _ in
            onContentSizeChange(.zero)
        }
        .onChange(of: state.hudPreferences.materialStyle) { _, _ in
            onChromeStyleChange()
        }
        .onChange(of: state.theme.appearanceMode) { _, _ in
            onChromeStyleChange()
        }
    }
}

private struct HUDStatusItemWidthPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct HUDStatusItemLabelWrapper: View {
    let state: AppState
    let onWidthChange: (CGFloat) -> Void

    var body: some View {
        HUDMenuBarLabelView(state: state)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: HUDStatusItemWidthPreferenceKey.self, value: proxy.size.width)
                }
            )
            .onPreferenceChange(HUDStatusItemWidthPreferenceKey.self) { width in
                if width > 0 {
                    onWidthChange(width)
                }
            }
            .onChange(of: state.hudPreferences.menuBarConfig.layout) { _, _ in
                onWidthChange(0)
            }
    }
}

/// AppKit status-item + floating-panel controller powering:
/// - Multi-layout `HUDMenuBarLabelView` embedded inside `NSStatusItem`
/// - Optional 0.3s hover-to-open (`hudPreferences.hoverToOpenEnabled`) with smooth 0.28s debounced close
/// - Hovering into the panel keeps it open; clicking the menu bar icon always toggles immediately
/// - Smooth side-by-side expansion (anchored to right edge -> expands leftward; room on right -> expands rightward)
/// - Exact foreground/background consumer registration on `hudTelemetry` + immediate sensor/control refresh on open
@MainActor
final class HUDPopoverPanelController: NSObject {
    private let state: AppState
    private let presentation = HUDPanelPresentationState()

    private var statusItem: NSStatusItem?
    private var labelHostView: PassThroughHostingView<HUDStatusItemLabelWrapper>?
    private var buttonHoverView: HoverTrackingOverlayView?

    private var panel: HUDFloatingPanel?
    private var panelHostingView: TransparentHUDHostingView<HUDPanelRootHostView>?
    private var panelHoverView: HoverTrackingOverlayView?

    private var isVisible = false
    private var openedByHover = false
    private var isPointerInButton = false
    private var isPointerInPanel = false

    private var hoverOpenTask: Task<Void, Never>?
    private var hoverCloseTask: Task<Void, Never>?
    private var sizeSyncTask: Task<Void, Never>?
    private var idlePanelReleaseTask: Task<Void, Never>?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var lastMeasuredContentSize: CGSize = CGSize(width: HUDLayoutMetrics.primaryColumnWidth, height: 540)
    private var isAnimatingWidthTransition = false
    private var widthTransitionToken = UUID()

    init(state: AppState) {
        self.state = state
        super.init()
        installStatusItem()
    }

    func teardown() {
        cancelTimers()
        if isVisible {
            hide(animated: false)
        }
        removeEventMonitors()
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
        panel?.orderOut(nil)
        panel = nil
        panelHostingView = nil
        panelHoverView = nil
        labelHostView = nil
        buttonHoverView = nil
    }

    // MARK: - Status Item Installation

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = item

        guard let button = item.button else { return }
        button.title = ""
        button.image = nil
        button.target = self
        button.action = #selector(handleStatusButtonAction(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityLabel("MoleDesktop Control Center")

        let labelView = HUDStatusItemLabelWrapper(state: state) { [weak self] width in
            guard let self else { return }
            if width > 0 {
                self.updateStatusItemLength(contentWidth: width)
            } else {
                Task { @MainActor [weak self] in
                    self?.labelHostView?.reportFittingWidthIfNeeded()
                }
            }
        }
        let host = PassThroughHostingView(rootView: labelView)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.onFittingWidthChange = { [weak self] width in
            self?.updateStatusItemLength(contentWidth: width)
        }
        button.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            host.topAnchor.constraint(equalTo: button.topAnchor),
            host.bottomAnchor.constraint(equalTo: button.bottomAnchor)
        ])
        self.labelHostView = host

        let hoverTracker = HoverTrackingOverlayView()
        hoverTracker.translatesAutoresizingMaskIntoConstraints = false
        hoverTracker.onMouseEntered = { [weak self] in
            self?.handleStatusButtonMouseEntered()
        }
        hoverTracker.onMouseExited = { [weak self] in
            self?.handleStatusButtonMouseExited()
        }
        button.addSubview(hoverTracker)
        NSLayoutConstraint.activate([
            hoverTracker.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            hoverTracker.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            hoverTracker.topAnchor.constraint(equalTo: button.topAnchor),
            hoverTracker.bottomAnchor.constraint(equalTo: button.bottomAnchor)
        ])
        self.buttonHoverView = hoverTracker

        Task { @MainActor [weak self] in
            self?.labelHostView?.reportFittingWidthIfNeeded()
        }
    }

    private func updateStatusItemLength(contentWidth: CGFloat) {
        guard let statusItem else { return }
        let clamped = max(28, ceil(contentWidth) + 12)
        if abs(statusItem.length - clamped) >= 1.5 || statusItem.length == NSStatusItem.variableLength {
            statusItem.length = clamped
        }
    }

    // MARK: - Status Button Click & Context Menu

    @objc
    private func handleStatusButtonAction(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            cancelTimers()
            if isVisible {
                hide(animated: false)
            }
            presentContextMenu(for: sender)
            return
        }

        // Left-click always toggles immediately, regardless of hover mode
        cancelTimers()
        if isVisible {
            hide(animated: true)
        } else {
            openedByHover = false
            show()
        }
    }

    private func presentContextMenu(for button: NSStatusBarButton) {
        let lang = state.l10n.resolved
        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: lang == .zhHans ? "打开主工作台" : "Open MoleDesktop",
            action: #selector(contextMenuOpenWorkbench),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let settingsItem = NSMenuItem(
            title: L10n.settingsEllipsis(lang),
            action: #selector(contextMenuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: lang == .zhHans ? "退出 Mole" : "Quit Mole",
            action: #selector(contextMenuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func contextMenuOpenWorkbench() {
        state.openMainWindow()
    }

    @objc private func contextMenuOpenSettings() {
        state.openSettings()
    }

    @objc private func contextMenuQuit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Hover 0.3s Expand & Debounced Close

    private func handleStatusButtonMouseEntered() {
        isPointerInButton = true
        hoverCloseTask?.cancel()
        hoverCloseTask = nil

        guard state.hudPreferences.hoverToOpenEnabled else { return }
        guard !isVisible else { return }

        hoverOpenTask?.cancel()
        hoverOpenTask = Task { @MainActor [weak self] in
            let delayNanos = UInt64(HUDLayoutMetrics.hoverOpenDelay * 1_000_000_000.0)
            try? await Task.sleep(nanoseconds: delayNanos)
            guard !Task.isCancelled, let self else { return }
            guard self.state.hudPreferences.hoverToOpenEnabled else { return }
            guard !self.isVisible else { return }
            guard self.isPointerInsideStatusButtonScreenRect() else { return }
            self.openedByHover = true
            self.show()
        }
    }

    private func handleStatusButtonMouseExited() {
        isPointerInButton = false
        hoverOpenTask?.cancel()
        hoverOpenTask = nil

        if isVisible && openedByHover {
            scheduleHoverCloseCheck()
        }
    }

    private func handlePanelMouseEntered() {
        isPointerInPanel = true
        hoverCloseTask?.cancel()
        hoverCloseTask = nil
    }

    private func handlePanelMouseExited() {
        isPointerInPanel = false
        if isVisible && openedByHover {
            scheduleHoverCloseCheck()
        }
    }

    private func scheduleHoverCloseCheck() {
        hoverCloseTask?.cancel()
        hoverCloseTask = Task { @MainActor [weak self] in
            let delayNanos = UInt64(HUDLayoutMetrics.hoverCloseDelay * 1_000_000_000.0)
            try? await Task.sleep(nanoseconds: delayNanos)
            guard !Task.isCancelled, let self else { return }
            guard self.isVisible && self.openedByHover else { return }
            // Keep open while dragging sliders, presenting attached sheets/popovers, or if pointer returned
            if NSEvent.pressedMouseButtons != 0 { return }
            if let panel = self.panel, panel.attachedSheet != nil || !(panel.childWindows?.isEmpty ?? true) {
                return
            }
            if self.isPointerInButton || self.isPointerInPanel { return }
            if self.isPointerInsideStatusButtonScreenRect() || self.isPointerInsidePanelScreenRect() {
                return
            }
            self.hide(animated: true)
        }
    }

    private func isPointerInsideStatusButtonScreenRect() -> Bool {
        guard let rect = statusButtonScreenRect() else { return false }
        let loc = NSEvent.mouseLocation
        return rect.insetBy(dx: -4, dy: -6).contains(loc)
    }

    private func isPointerInsidePanelScreenRect() -> Bool {
        guard let panel else { return false }
        let loc = NSEvent.mouseLocation
        return panel.frame.insetBy(dx: -6, dy: -8).contains(loc)
    }

    private func statusButtonScreenRect() -> NSRect? {
        guard let button = statusItem?.button, let buttonWindow = button.window else { return nil }
        let rectInWindow = button.convert(button.bounds, to: nil)
        return buttonWindow.convertToScreen(rectInWindow)
    }

    // MARK: - Show / Hide Floating Panel

    func show() {
        guard !isVisible else { return }
        idlePanelReleaseTask?.cancel()
        idlePanelReleaseTask = nil
        ensurePanelCreated()
        guard let panel else { return }

        isVisible = true
        statusItem?.button?.highlight(true)
        state.telemetry.setHUDVisible(true)

        // Register foreground telemetry consumer & refresh system controls + thermal sensors immediately
        state.hudTelemetry.registerForegroundConsumer("menubar-hud")
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.state.systemControls.refreshAll()
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.state.thermalFan.refreshNow()
        }

        // Compute screen bounds, side-by-side placement edge, and target frame before ordering front
        isAnimatingWidthTransition = false
        widthTransitionToken = UUID()
        syncPanelAppearanceAndShadow()
        let initialPage = state.hudTelemetry.activeDetailPage
        let initialPlacement = computePlacement(
            desiredHeight: lastMeasuredContentSize.height,
            isExpanded: initialPage != nil
        )
        presentation.maxPanelHeight = HUDLayoutMetrics.maxPanelHeight(
            for: (currentAnchorScreen()?.visibleFrame.height ?? 900)
        )
        presentation.canFitSideBySide = initialPlacement.canFitSideBySide
        presentation.detailPlacementEdge = initialPlacement.detailEdge
        presentation.presentedDetailPage = initialPage
        presentation.isDetailRevealed = (initialPage != nil)

        panel.setFrame(initialPlacement.frame, display: false)
        panel.invalidateShadow()

        let shouldAnimateOpen = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && state.hudPreferences.openAnimationStyle != .none
        if shouldAnimateOpen {
            presentation.isPresented = false
        } else {
            presentation.isPresented = true
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
        if !openedByHover {
            panel.makeKey()
        }

        if shouldAnimateOpen {
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                self.presentation.isPresented = true
            }
        }

        installEventMonitors()
        schedulePanelFrameSync(animated: false)
    }

    func hide(animated: Bool) {
        guard isVisible else { return }
        isVisible = false
        openedByHover = false
        isPointerInPanel = false
        cancelTimers()
        removeEventMonitors()
        statusItem?.button?.highlight(false)

        // Drop telemetry back to background cadence
        state.hudTelemetry.unregisterForegroundConsumer("menubar-hud")
        state.telemetry.setHUDVisible(false)
        scheduleIdlePanelRelease()

        guard let panel else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion && state.hudPreferences.openAnimationStyle != .none {
            presentation.isPresented = false
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, !self.isVisible else { return }
                    self.panel?.orderOut(nil)
                    self.panel?.alphaValue = 1.0
                }
            })
        } else {
            panel.orderOut(nil)
            panel.alphaValue = 1.0
        }
    }

    // MARK: - Panel Construction & Dynamic Geometry

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let floating = HUDFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: HUDLayoutMetrics.primaryColumnWidth, height: 540),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        floating.isFloatingPanel = true
        floating.level = .popUpMenu
        floating.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        floating.isOpaque = false
        floating.backgroundColor = .clear
        floating.hasShadow = true
        floating.hidesOnDeactivate = false
        floating.isMovable = false
        floating.isMovableByWindowBackground = false
        floating.onDismissRequest = { [weak self] in
            self?.hide(animated: true)
        }

        let containerView = NSView(frame: floating.contentLayoutRect)
        containerView.wantsLayer = true
        containerView.layer?.isOpaque = false
        containerView.layer?.backgroundColor = NSColor.clear.cgColor

        let rootView = HUDPanelRootHostView(
            state: state,
            presentation: presentation,
            onDismiss: { [weak self] in
                self?.hide(animated: true)
            },
            onContentSizeChange: { [weak self] newSize in
                guard let self else { return }
                if newSize.height > 60 {
                    self.lastMeasuredContentSize = CGSize(
                        width: max(HUDLayoutMetrics.primaryColumnWidth, newSize.width),
                        height: newSize.height
                    )
                }
                guard !self.isAnimatingWidthTransition else { return }
                self.schedulePanelFrameSync(animated: true)
            },
            onDetailStateChange: { [weak self] in
                self?.handleDetailStateChange()
            },
            onChromeStyleChange: { [weak self] in
                self?.syncPanelAppearanceAndShadow()
            }
        )
        let host = TransparentHUDHostingView(rootView: rootView)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.wantsLayer = true
        host.layer?.isOpaque = false
        host.layer?.backgroundColor = NSColor.clear.cgColor
        containerView.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            host.topAnchor.constraint(equalTo: containerView.topAnchor),
            host.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
        ])

        let hoverTracker = HoverTrackingOverlayView()
        hoverTracker.translatesAutoresizingMaskIntoConstraints = false
        hoverTracker.onMouseEntered = { [weak self] in
            self?.handlePanelMouseEntered()
        }
        hoverTracker.onMouseExited = { [weak self] in
            self?.handlePanelMouseExited()
        }
        containerView.addSubview(hoverTracker)
        NSLayoutConstraint.activate([
            hoverTracker.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            hoverTracker.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            hoverTracker.topAnchor.constraint(equalTo: containerView.topAnchor),
            hoverTracker.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
        ])

        floating.contentView = containerView
        self.panel = floating
        self.panelHostingView = host
        self.panelHoverView = hoverTracker
        syncPanelAppearanceAndShadow()
    }

    private func syncPanelAppearanceAndShadow() {
        guard let panel else { return }
        switch state.theme.appearanceMode {
        case .system:
            panel.appearance = nil
        case .light:
            panel.appearance = NSAppearance(named: .aqua)
        case .dark:
            panel.appearance = NSAppearance(named: .darkAqua)
        }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.invalidateShadow()
    }

    private func currentAnchorScreen() -> NSScreen? {
        if let screen = statusItem?.button?.window?.screen {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func computePlacement(
        desiredHeight: CGFloat,
        isExpanded: Bool
    ) -> HUDPanelPlacementResult {
        let screen = currentAnchorScreen()
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return HUDPanelPlacementGeometry.compute(
            visibleFrame: visibleFrame,
            anchorRect: statusButtonScreenRect(),
            desiredHeight: desiredHeight,
            isExpanded: isExpanded,
            sideBySideEnabled: state.hudPreferences.sideBySideDetailsEnabled,
            primaryWidth: HUDLayoutMetrics.primaryColumnWidth,
            detailWidth: HUDLayoutMetrics.detailColumnWidth,
            dividerWidth: HUDLayoutMetrics.detailDividerWidth,
            horizontalPadding: HUDLayoutMetrics.screenHorizontalPadding,
            topGap: HUDLayoutMetrics.panelTopGap,
            minHeight: HUDLayoutMetrics.minPanelHeight,
            maxHeightCap: HUDLayoutMetrics.maxPanelHeightCap
        )
    }

    private func handleDetailStateChange() {
        guard isVisible, let panel else { return }
        sizeSyncTask?.cancel()
        sizeSyncTask = nil

        let targetPage = state.hudTelemetry.activeDetailPage
        let screenVisibleHeight = currentAnchorScreen()?.visibleFrame.height ?? 900
        presentation.maxPanelHeight = HUDLayoutMetrics.maxPanelHeight(for: screenVisibleHeight)

        // Lock height to current panel height during horizontal width transitions so the panel
        // expands cleanly along X without simultaneous vertical bounce.
        let stableHeight = panel.frame.height >= HUDLayoutMetrics.minPanelHeight
            ? panel.frame.height
            : lastMeasuredContentSize.height
        let placement = computePlacement(desiredHeight: stableHeight, isExpanded: targetPage != nil)
        presentation.canFitSideBySide = placement.canFitSideBySide

        let wasSideBySide = panel.frame.width > HUDLayoutMetrics.primaryColumnWidth + 20
        let willBeSideBySide = placement.isSideBySideExpanded
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !wasSideBySide && willBeSideBySide {
            // Expanding from single column -> side-by-side:
            // Lock edge alignment & mount detail view at opacity 0 in a zero-animation transaction first,
            // then drive NSPanel frame + SwiftUI reveal together on the exact same curve & duration.
            var setupTx = Transaction()
            setupTx.disablesAnimations = true
            withTransaction(setupTx) {
                presentation.detailPlacementEdge = placement.detailEdge
                presentation.presentedDetailPage = targetPage
                presentation.isDetailRevealed = reduceMotion
            }

            if reduceMotion {
                isAnimatingWidthTransition = false
                widthTransitionToken = UUID()
                panel.setFrame(placement.frame, display: true)
                panel.invalidateShadow()
                return
            }

            let token = UUID()
            widthTransitionToken = token
            isAnimatingWidthTransition = true

            withAnimation(HUDLayoutMetrics.expansionSwiftUIAnimation(expanding: true, reduceMotion: false)) {
                presentation.isDetailRevealed = true
            }

            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = HUDLayoutMetrics.expansionDuration
                ctx.timingFunction = HUDLayoutMetrics.expansionTimingFunction
                ctx.allowsImplicitAnimation = true
                panel.animator().setFrame(placement.frame, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.widthTransitionToken == token else { return }
                    self.isAnimatingWidthTransition = false
                    self.panel?.invalidateShadow()
                }
            })
        } else if wasSideBySide && !willBeSideBySide {
            // Collapsing from side-by-side -> single column:
            // Keep the detail pane mounted while fading it out in lockstep with NSPanel shrinking so no blank slab flashes.
            if reduceMotion {
                isAnimatingWidthTransition = false
                widthTransitionToken = UUID()
                var snapTx = Transaction()
                snapTx.disablesAnimations = true
                withTransaction(snapTx) {
                    presentation.isDetailRevealed = (targetPage != nil)
                    presentation.presentedDetailPage = targetPage
                }
                panel.setFrame(placement.frame, display: true)
                panel.invalidateShadow()
                return
            }

            let token = UUID()
            widthTransitionToken = token
            isAnimatingWidthTransition = true

            withAnimation(HUDLayoutMetrics.expansionSwiftUIAnimation(expanding: false, reduceMotion: false)) {
                presentation.isDetailRevealed = false
            }

            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = HUDLayoutMetrics.collapseDuration
                ctx.timingFunction = HUDLayoutMetrics.expansionTimingFunction
                ctx.allowsImplicitAnimation = true
                panel.animator().setFrame(placement.frame, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.widthTransitionToken == token else { return }
                    self.isAnimatingWidthTransition = false
                    let latestPage = self.state.hudTelemetry.activeDetailPage
                    var finishTx = Transaction()
                    finishTx.disablesAnimations = true
                    withTransaction(finishTx) {
                        self.presentation.presentedDetailPage = latestPage
                        self.presentation.isDetailRevealed = (latestPage != nil)
                    }
                    self.panel?.invalidateShadow()
                }
            })
        } else if wasSideBySide && willBeSideBySide {
            // Switching between two detail pages while already expanded: keep frame steady, crossfade content cleanly.
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                presentation.presentedDetailPage = targetPage
                presentation.isDetailRevealed = true
            }
        } else {
            // Inline single-column mode (narrow screen or side-by-side disabled)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                presentation.presentedDetailPage = targetPage
                presentation.isDetailRevealed = (targetPage != nil)
            }
            schedulePanelFrameSync(animated: true)
        }
    }

    private func schedulePanelFrameSync(animated: Bool) {
        guard !isAnimatingWidthTransition else { return }
        sizeSyncTask?.cancel()
        sizeSyncTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, self.isVisible, !self.isAnimatingWidthTransition else { return }
            self.syncPanelFrame(animated: animated)
        }
    }

    private func syncPanelFrame(animated: Bool) {
        guard isVisible, let panel, !isAnimatingWidthTransition else { return }
        let screenVisibleHeight = currentAnchorScreen()?.visibleFrame.height ?? 900
        presentation.maxPanelHeight = HUDLayoutMetrics.maxPanelHeight(for: screenVisibleHeight)

        let isExpanded = state.hudTelemetry.activeDetailPage != nil
        let measuredH = panelHostingView?.fittingSize.height ?? lastMeasuredContentSize.height
        let effectiveHeight = measuredH > 60 ? measuredH : lastMeasuredContentSize.height
        let placement = computePlacement(desiredHeight: effectiveHeight, isExpanded: isExpanded)
        presentation.canFitSideBySide = placement.canFitSideBySide
        if !isExpanded {
            presentation.detailPlacementEdge = placement.detailEdge
        }

        let target = placement.frame
        let current = panel.frame
        let deltaW = abs(current.width - target.width)
        let deltaH = abs(current.height - target.height)
        let deltaX = abs(current.origin.x - target.origin.x)
        let deltaY = abs(current.origin.y - target.origin.y)
        guard deltaW >= 1 || deltaH >= 2 || deltaX >= 1 || deltaY >= 2 else { return }

        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldAnimate {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = HUDLayoutMetrics.expansionDuration
                ctx.timingFunction = HUDLayoutMetrics.expansionTimingFunction
                panel.animator().setFrame(target, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.panel?.invalidateShadow()
                }
            })
        } else {
            panel.setFrame(target, display: true)
            panel.invalidateShadow()
        }
    }

    // MARK: - Event Monitors & Timer Cleanup

    private func installEventMonitors() {
        removeEventMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                if !self.isPointerInsidePanelScreenRect() && !self.isPointerInsideStatusButtonScreenRect() {
                    self.hide(animated: true)
                }
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let clickedWindow = event.window
            if clickedWindow === self.panel || clickedWindow === self.statusItem?.button?.window {
                // If user interacts with panel opened by hover, make panel key so text fields/Esc work cleanly
                if clickedWindow === self.panel, self.panel?.isKeyWindow == false {
                    self.panel?.makeKey()
                }
                return event
            }
            // Ignore clicks inside any child popover/menu owned by the panel
            if let panel = self.panel,
               let clickedWindow,
               panel.childWindows?.contains(where: { $0 === clickedWindow }) == true
            {
                return event
            }
            self.hide(animated: true)
            return event
        }
    }

    private func removeEventMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    private func cancelTimers() {
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        hoverCloseTask?.cancel()
        hoverCloseTask = nil
        sizeSyncTask?.cancel()
        sizeSyncTask = nil
        idlePanelReleaseTask?.cancel()
        idlePanelReleaseTask = nil
    }

    /// Releases the hidden SwiftUI/CoreAnimation backing store after 45s of HUD inactivity so
    /// offscreen Metal/IOSurface layers do not stay resident in background RSS. Rebuilds cleanly on next open.
    private func scheduleIdlePanelRelease() {
        idlePanelReleaseTask?.cancel()
        idlePanelReleaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, !self.isVisible else { return }
            self.panel?.orderOut(nil)
            self.panel?.contentView = nil
            self.panel = nil
            self.panelHostingView = nil
            self.panelHoverView = nil
        }
    }
}
