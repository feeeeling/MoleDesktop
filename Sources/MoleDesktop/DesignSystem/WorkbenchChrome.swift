import SwiftUI
import MoleDesktopCore

/// Physical-pixel-aligned hairline divider (`onSurface @ 14%`, `(max(1, round(dpr * 0.75))) / dpr`).
public struct HairlineDivider: View {
    public enum Emphasis: Sendable { case subtle, strong }

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    private let axis: Axis
    private let emphasis: Emphasis

    public init(_ axis: Axis = .horizontal, emphasis: Emphasis = .subtle) {
        self.axis = axis
        self.emphasis = emphasis
    }

    public var body: some View {
        let scale = max(displayScale, 1.0)
        let calibrated = max(1.0, (scale * 0.75).rounded()) / scale
        let increased = contrast == .increased
        let thickness = increased ? max(1.0, calibrated) : calibrated
        let color: Color = {
            if increased { return theme.controlBorder }
            if hudUsesLiquidGlass {
                return emphasis == .strong
                    ? Color.primary.opacity(theme.isDark ? 0.14 : 0.10)
                    : Color.primary.opacity(theme.isDark ? 0.085 : 0.055)
            }
            return emphasis == .strong ? theme.inkPrimary.opacity(0.20) : theme.hairline
        }()

        Rectangle()
            .fill(color)
            .frame(width: axis == .vertical ? thickness : nil, height: axis == .horizontal ? thickness : nil)
            .accessibilityHidden(true)
    }
}

/// Compact keyboard shortcut keycap hint (e.g. ⌘K, ⌘⌥I).
public struct KeycapHint: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    private let keys: String

    public init(_ keys: String) { self.keys = keys }

    public var body: some View {
        let stroke = contrast == .increased ? 1.0 : max(0.75, 1.0 / max(displayScale, 1.0))
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.keycapRadius, style: .continuous)
        let fill: Color = hudUsesLiquidGlass
            ? Color.primary.opacity(theme.isDark ? 0.07 : 0.048)
            : theme.inset
        let border: Color = hudUsesLiquidGlass
            ? Color.primary.opacity(theme.isDark ? 0.11 : 0.085)
            : theme.controlBorder.opacity(0.65)
        Text(keys)
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(hudUsesLiquidGlass ? theme.inkPrimary.opacity(0.64) : theme.inkSecondary)
            .padding(.horizontal, 5.5)
            .frame(minWidth: 20, minHeight: 19)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(border, lineWidth: stroke))
            .accessibilityHidden(true)
    }
}

/// Semantic tone pairing icon, foreground text, and soft tint (independent of seed hue for status clarity).
public enum WorkbenchStatusTone: Sendable {
    case healthy, caution, danger, neutral, primary

    func foreground(in theme: MeridianPaletteTokens) -> Color {
        switch self {
        case .healthy: return theme.successInk
        case .caution: return theme.warningInk
        case .danger: return theme.dangerInk
        case .neutral: return theme.inkSecondary
        case .primary: return theme.primaryInk
        }
    }

    func background(in theme: MeridianPaletteTokens) -> Color {
        switch self {
        case .healthy: return theme.successSoft
        case .caution: return theme.warningSoft
        case .danger: return theme.dangerSoft
        case .neutral: return theme.inset
        case .primary: return theme.primarySoft
        }
    }
}

/// Status pill combining an SF Symbol icon, concise text, and tonal tint.
public struct SemanticStatusPill: View {
    @Environment(\.meridianTheme) private var theme
    private let text: String
    private let systemImage: String
    private let tone: WorkbenchStatusTone

    public init(_ text: String, systemImage: String, tone: WorkbenchStatusTone) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(tone.foreground(in: theme))
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(tone.background(in: theme), in: Capsule(style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}

/// High-contrast superellipse checkbox meeting WCAG >= 3:1 non-text outline requirements,
/// upgraded with tactile spring bounce, hover rim brighten, and Reduce Motion compliance.
public struct WorkbenchCheckboxToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        CheckboxBody(configuration: configuration)
    }

    private struct CheckboxBody: View {
        let configuration: Configuration

        @Environment(\.meridianTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false
        @State private var boxScale: CGFloat = 1.0

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            let activeHover = isHovered && isEnabled

            Button {
                withAnimation(WorkbenchMotion.press(reduceMotion: reduceMotion)) {
                    configuration.isOn.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    ZStack {
                        shape
                            .fill(configuration.isOn ? theme.primaryFill : (activeHover ? theme.block : theme.card))
                            .frame(width: 15, height: 15)

                        if configuration.isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(theme.onPrimaryFill)
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .scale(scale: 0.55).combined(with: .opacity)
                                )
                            shape
                                .strokeBorder(
                                    activeHover ? Color.white.opacity(0.32) : .clear,
                                    lineWidth: 0.75
                                )
                                .frame(width: 15, height: 15)
                        } else {
                            shape
                                .strokeBorder(
                                    activeHover ? theme.primaryFill.opacity(0.82) : theme.controlBorder,
                                    lineWidth: 1.4
                                )
                                .frame(width: 15, height: 15)
                        }
                    }
                    .scaleEffect(boxScale)
                    .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: configuration.isOn)
                    .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: isHovered)

                    configuration.label
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1.0 : 0.55)
            .onHover { entering in
                isHovered = entering
            }
            .onChange(of: configuration.isOn) { _, _ in
                guard !reduceMotion else { return }
                boxScale = 0.86
                withAnimation(WorkbenchMotion.press(reduceMotion: false)) {
                    boxScale = 1.0
                }
            }
            .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
        }
    }
}

/// Dynamic Meridian surface card wrapper keeping API ergonomics across all workspaces.
public struct WorkbenchSurfaceCard<Content: View>: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.meridianSurfaceLevel) private var parentLevel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let fillOverride: Color?
    private let shadow: PrismShadowStyle
    private let content: Content

    public init(
        padding: CGFloat = 14,
        cornerRadius: CGFloat = MeridianMetrics.cardRadius,
        fill: Color? = nil,
        shadow: PrismShadowStyle = .none,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.fillOverride = fill
        self.shadow = shadow
        self.content = content()
    }

    public var body: some View {
        let resolvedLevel = parentLevel.next
        let bg = fillOverride ?? theme.surfaceColor(for: resolvedLevel)
        let increased = contrast == .increased
        let stroke = increased ? 1.0 : (1.0 / max(displayScale, 1.0))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .padding(padding)
            .background(bg, in: shape)
            .overlay(shape.strokeBorder(increased ? theme.controlBorder : theme.cardOpticalStroke, lineWidth: stroke))
            .prismShadow(shadow)
            .environment(\.meridianSurfaceLevel, resolvedLevel)
    }
}

/// Plain-language empty state with zero raw CLI flags or internal jargon.
public struct WorkbenchEmptyState: View {
    @Environment(\.meridianTheme) private var theme
    private let systemImage: String
    private let title: String
    private let message: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        systemImage: String,
        title: String,
        message: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.block)
                    .frame(width: 52, height: 52)
                Image(systemName: systemImage)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(theme.primaryInk)
            }
            .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(theme.inkPrimary)

            Text(message)
                .workbenchCaption(tint: theme.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(
                    PrismPrimaryButtonStyle(
                        cornerRadius: MeridianMetrics.controlRadius,
                        horizontalPadding: 15,
                        height: 32
                    )
                )
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}
