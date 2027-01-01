import AppKit
import SwiftUI
import MoleDesktopCore

// MARK: - Window-Scoped Single-Active AppKit Hover Sensor

/// Zero-hit-test AppKit tracking sensor covering a full row rectangle.
/// Because the whole row shares one `NSTrackingArea` with `.inVisibleRect`, moving
/// across inline checkboxes or Finder buttons never triggers spurious `mouseExited` flicker,
/// and `updateTrackingAreas` immediately clears stale hover when scrolling moves a row away.
struct PrismRowHoverSensor: NSViewRepresentable {
    let rowID: UUID
    let onWindowChange: (ObjectIdentifier?) -> Void

    func makeNSView(context: Context) -> HoverTrackingNSView {
        HoverTrackingNSView(rowID: rowID, onWindowChange: onWindowChange)
    }

    func updateNSView(_ nsView: HoverTrackingNSView, context: Context) {
        nsView.rowID = rowID
        nsView.onWindowChange = onWindowChange
        nsView.syncWindowIdentityIfNeeded()
    }

    static func dismantleNSView(_ nsView: HoverTrackingNSView, coordinator: ()) {
        nsView.cleanup()
    }

    final class HoverTrackingNSView: NSView {
        var rowID: UUID
        var onWindowChange: ((ObjectIdentifier?) -> Void)?

        private var trackingArea: NSTrackingArea?
        private weak var lastKnownWindow: NSWindow?
        private var lastReportedWindowID: ObjectIdentifier?

        init(rowID: UUID, onWindowChange: @escaping (ObjectIdentifier?) -> Void) {
            self.rowID = rowID
            self.onWindowChange = onWindowChange
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var isOpaque: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea {
                removeTrackingArea(trackingArea)
            }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
            reconcilePointerContainment()
        }

        override func mouseEntered(with event: NSEvent) {
            super.mouseEntered(with: event)
            guard let window, !visibleRect.isEmpty else { return }
            PrismHoverRegistry.shared.setHovered(rowID, in: window)
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            PrismHoverRegistry.shared.clearIfMatching(rowID, in: window ?? lastKnownWindow)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if let currentWindow = window, currentWindow !== newWindow {
                PrismHoverRegistry.shared.clearIfMatching(rowID, in: currentWindow)
            } else if newWindow == nil, let previous = lastKnownWindow {
                PrismHoverRegistry.shared.clearIfMatching(rowID, in: previous)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            lastKnownWindow = window
            syncWindowIdentityIfNeeded()
            reconcilePointerContainment()
        }

        func syncWindowIdentityIfNeeded() {
            let currentID = window.map(ObjectIdentifier.init)
            guard currentID != lastReportedWindowID else { return }
            lastReportedWindowID = currentID
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onWindowChange?(self.window.map(ObjectIdentifier.init))
            }
        }

        func cleanup() {
            if let trackingArea {
                removeTrackingArea(trackingArea)
                self.trackingArea = nil
            }
            PrismHoverRegistry.shared.clearIfMatching(rowID, in: window ?? lastKnownWindow)
            onWindowChange = nil
        }

        private func reconcilePointerContainment() {
            guard let window else {
                if let previous = lastKnownWindow {
                    PrismHoverRegistry.shared.clearIfMatching(rowID, in: previous)
                }
                return
            }
            guard window.isKeyWindow, window.attachedSheet == nil, !visibleRect.isEmpty else {
                PrismHoverRegistry.shared.clearIfMatching(rowID, in: window)
                return
            }
            let windowPoint = window.mouseLocationOutsideOfEventStream
            let localPoint = convert(windowPoint, from: nil)
            if !bounds.contains(localPoint) || !visibleRect.contains(localPoint) {
                PrismHoverRegistry.shared.clearIfMatching(rowID, in: window)
            }
        }
    }
}

// MARK: - Button Surface Token

public enum PrismButtonSurface: Sendable {
    case card
    case block
    case inset

    func fill(in theme: MeridianPaletteTokens) -> Color {
        switch self {
        case .card: return theme.card
        case .block: return theme.block
        case .inset: return theme.inset
        }
    }
}

// MARK: - 1. Primary Filled Tactile Button Style

/// Primary filled action button with subtle hover lift, micro-specular rim,
/// disabled state awareness, and `0.97` elastic press feedback.
public struct PrismPrimaryButtonStyle: ButtonStyle {
    public let tone: WorkbenchCommitTone
    public let cornerRadius: CGFloat
    public let horizontalPadding: CGFloat
    public let height: CGFloat?

    public init(
        tone: WorkbenchCommitTone = .safeTrash,
        cornerRadius: CGFloat = MeridianMetrics.controlRadius,
        horizontalPadding: CGFloat = 14,
        height: CGFloat? = 32
    ) {
        self.tone = tone
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            tone: tone,
            cornerRadius: cornerRadius,
            horizontalPadding: horizontalPadding,
            height: height
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let tone: WorkbenchCommitTone
        let cornerRadius: CGFloat
        let horizontalPadding: CGFloat
        let height: CGFloat?

        @Environment(\.meridianTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled

            configuration.label
                .foregroundStyle(isEnabled ? tone.foreground(in: theme) : theme.inkTertiary)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .padding(.vertical, height == nil ? 7 : 0)
                .background {
                    ZStack {
                        shape.fill(isEnabled ? tone.fill(in: theme) : theme.inset)
                        if activeHover && !pressed {
                            shape.fill(Color.white.opacity(theme.isDark ? 0.11 : 0.09))
                        } else if pressed {
                            shape.fill(Color.black.opacity(theme.isDark ? 0.12 : 0.10))
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        isEnabled
                            ? Color.white.opacity(activeHover ? 0.34 : 0.20)
                            : .clear,
                        lineWidth: 0.75
                    )
                )
                .contentShape(shape)
                .scaleEffect(pressed && !reduceMotion ? 0.97 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
                .onDisappear {
                    isHovered = false
                }
        }
    }
}

// MARK: - 2. Secondary Surface Tactile Button Style

/// Card/block secondary button with smooth surface brighten, crisp rim hover,
/// and `0.97` elastic press rebound.
public struct PrismSecondaryButtonStyle: ButtonStyle {
    public let cornerRadius: CGFloat
    public let horizontalPadding: CGFloat
    public let height: CGFloat?
    public let surface: PrismButtonSurface

    public init(
        cornerRadius: CGFloat = MeridianMetrics.controlRadius,
        horizontalPadding: CGFloat = 11,
        height: CGFloat? = 30,
        surface: PrismButtonSurface = .card
    ) {
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.height = height
        self.surface = surface
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            cornerRadius: cornerRadius,
            horizontalPadding: horizontalPadding,
            height: height,
            surface: surface
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let horizontalPadding: CGFloat
        let height: CGFloat?
        let surface: PrismButtonSurface

        @Environment(\.meridianTheme) private var theme
        @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled
            let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
            let baseFill: Color = {
                guard hudUsesLiquidGlass else { return surface.fill(in: theme) }
                switch surface {
                case .card: return glass.cardFill
                case .block: return glass.wellFill
                case .inset: return glass.recessedTrackFill
                }
            }()
            let idleStroke = contrast == .increased
                ? theme.controlBorder
                : (hudUsesLiquidGlass ? glass.wellStroke : theme.cardOpticalStroke)
            let hoverStroke = contrast == .increased ? theme.controlBorder : theme.controlBorder.opacity(0.68)

            configuration.label
                .foregroundStyle(isEnabled ? theme.inkPrimary : theme.inkTertiary)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .padding(.vertical, height == nil ? 6 : 0)
                .background {
                    ZStack {
                        shape.fill(baseFill)
                        if activeHover || pressed {
                            shape.fill(
                                pressed
                                    ? theme.inkPrimary.opacity(theme.isDark ? 0.11 : 0.075)
                                    : theme.hoverFill
                            )
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        activeHover ? hoverStroke : idleStroke,
                        lineWidth: contrast == .increased ? 1.0 : 0.75
                    )
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1.0 : 0.56)
                .scaleEffect(pressed && !reduceMotion ? 0.97 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
                .onDisappear {
                    isHovered = false
                }
        }
    }
}

// MARK: - 3. Soft Tonal Pill Button Style

/// Soft tonal capsule action button (e.g. "查看维护 →", KeepAwake pill, sub-actions)
/// with subtle hover saturation boost and `0.965` elastic press rebound.
public struct PrismSoftPillButtonStyle: ButtonStyle {
    public let tone: WorkbenchStatusTone
    public let horizontalPadding: CGFloat
    public let verticalPadding: CGFloat

    public init(
        tone: WorkbenchStatusTone = .primary,
        horizontalPadding: CGFloat = 10,
        verticalPadding: CGFloat = 4.5
    ) {
        self.tone = tone
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            tone: tone,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let tone: WorkbenchStatusTone
        let horizontalPadding: CGFloat
        let verticalPadding: CGFloat

        @Environment(\.meridianTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let shape = Capsule(style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled
            let fg = tone.foreground(in: theme)
            let bg = tone.background(in: theme)

            configuration.label
                .foregroundStyle(isEnabled ? fg : theme.inkTertiary)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background {
                    ZStack {
                        shape.fill(isEnabled ? bg : theme.inset)
                        if activeHover || pressed {
                            shape.fill(fg.opacity(pressed ? 0.14 : (theme.isDark ? 0.10 : 0.075)))
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        activeHover ? fg.opacity(0.28) : .clear,
                        lineWidth: 0.75
                    )
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1.0 : 0.58)
                .scaleEffect(pressed && !reduceMotion ? 0.965 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
                .onDisappear {
                    isHovered = false
                }
        }
    }
}

// MARK: - 4. Toolbar Icon Button Style (28×28)

/// Precision toolbar chrome icon button (`28×28`) with smooth hover reveal
/// and crisp `0.92` elastic press feedback.
public struct PrismIconButtonStyle: ButtonStyle {
    public let size: CGFloat
    public let cornerRadius: CGFloat
    public let isActive: Bool

    public init(
        size: CGFloat = 28,
        cornerRadius: CGFloat = MeridianMetrics.controlRadius,
        isActive: Bool = false
    ) {
        self.size = size
        self.cornerRadius = cornerRadius
        self.isActive = isActive
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            size: size,
            cornerRadius: cornerRadius,
            isActive: isActive
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let size: CGFloat
        let cornerRadius: CGFloat
        let isActive: Bool

        @Environment(\.meridianTheme) private var theme
        @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled
            let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
            let idleBg = hudUsesLiquidGlass ? glass.cardFill : theme.card
            let idleStroke = hudUsesLiquidGlass
                ? (theme.isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.065))
                : theme.cardOpticalStroke

            configuration.label
                .foregroundStyle(
                    !isEnabled
                        ? theme.inkTertiary
                        : (isActive ? theme.primaryInk : (activeHover ? theme.inkPrimary : (hudUsesLiquidGlass ? theme.inkPrimary.opacity(0.78) : theme.inkSecondary)))
                )
                .frame(width: size, height: size)
                .background {
                    ZStack {
                        shape.fill(isActive ? theme.primarySoft : idleBg)
                        if activeHover || pressed {
                            shape.fill(
                                pressed
                                    ? theme.inkPrimary.opacity(theme.isDark ? 0.12 : 0.08)
                                    : (isActive ? theme.primaryFill.opacity(0.08) : theme.hoverFill)
                            )
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        isActive
                            ? theme.primaryFill.opacity(activeHover ? 0.65 : 0.45)
                            : (activeHover
                                ? theme.controlBorder.opacity(0.68)
                                : (contrast == .increased ? theme.controlBorder : idleStroke)),
                        lineWidth: isActive ? 1.0 : (contrast == .increased ? 1.0 : 0.75)
                    )
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1.0 : 0.52)
                .scaleEffect(pressed && !reduceMotion ? 0.92 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
                .onDisappear {
                    isHovered = false
                }
        }
    }
}

// MARK: - 5. Selectable Card Style (Settings Appearance / Style / Icon / Swatch)

/// Tactile selectable option card with delicate optical hover rim,
/// smooth active border transition, and `0.985` elastic press rebound.
public struct PrismSelectableCardStyle: ButtonStyle {
    public let isSelected: Bool
    public let cornerRadius: CGFloat

    public init(isSelected: Bool, cornerRadius: CGFloat = 10) {
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isSelected: isSelected, cornerRadius: cornerRadius)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let isSelected: Bool
        let cornerRadius: CGFloat

        @Environment(\.meridianTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let pressed = configuration.isPressed && isEnabled
            let activeHover = isHovered && isEnabled

            configuration.label
                .background {
                    ZStack {
                        shape.fill(isSelected ? theme.primarySoft.opacity(0.62) : theme.block)
                        if activeHover && !isSelected {
                            shape.fill(theme.hoverFill)
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        isSelected
                            ? theme.primaryFill.opacity(0.80)
                            : (activeHover ? theme.controlBorder.opacity(0.58) : theme.cardOpticalStroke),
                        lineWidth: isSelected ? 1.5 : 0.75
                    )
                )
                .shadow(
                    color: .black.opacity(activeHover && !isSelected ? (theme.isDark ? 0.18 : 0.045) : 0),
                    radius: 6,
                    x: 0,
                    y: 2
                )
                .contentShape(shape)
                .scaleEffect(pressed && !reduceMotion ? 0.985 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: isHovered)
                .animation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion), value: isSelected)
                .onHover { entering in
                    isHovered = entering
                }
                .onDisappear {
                    isHovered = false
                }
        }
    }
}

// MARK: - 6. Zero-Displacement Standard List Row Hover Modifier

/// Standard macOS list row hover, multi-check, and single-selection feedback:
/// composites layers over `baseFill`, renders a 3pt leading accent bar for `isSelected`,
/// suppresses full-bleed border collisions, and shifts tone smoothly with ZERO displacement.
public struct PrismHoverRowModifier: ViewModifier {
    let isSelected: Bool
    let isChecked: Bool
    let isExternallyHovered: Bool
    let cornerRadius: CGFloat
    let baseFill: Color
    let onHoverChanged: ((Bool) -> Void)?

    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var rowID = UUID()
    @State private var hostWindowID: ObjectIdentifier?

    public init(
        isSelected: Bool = false,
        isChecked: Bool = false,
        isExternallyHovered: Bool = false,
        cornerRadius: CGFloat = 8,
        baseFill: Color = .clear,
        onHoverChanged: ((Bool) -> Void)? = nil
    ) {
        self.isSelected = isSelected
        self.isChecked = isChecked
        self.isExternallyHovered = isExternallyHovered
        self.cornerRadius = cornerRadius
        self.baseFill = baseFill
        self.onHoverChanged = onHoverChanged
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isRowHovered = !isOffscreenCapture && PrismHoverRegistry.shared.isHovered(rowID, in: hostWindowID)
        let effectiveHovered = isRowHovered || isExternallyHovered
        let stateTint: Color = {
            if isSelected {
                return theme.primaryFill.opacity(theme.isDark ? 0.22 : 0.13)
            }
            if isChecked {
                return theme.primaryFill.opacity(theme.isDark ? 0.10 : 0.06)
            }
            return .clear
        }()
        let hoverTint: Color = effectiveHovered
            ? (isSelected
                ? theme.inkPrimary.opacity(theme.isDark ? 0.06 : 0.035)
                : theme.hoverFill)
            : .clear

        content
            .background {
                ZStack {
                    shape.fill(baseFill)
                    shape.fill(stateTint)
                    shape.fill(hoverTint)
                    if !isOffscreenCapture {
                        PrismRowHoverSensor(rowID: rowID) { windowID in
                            if hostWindowID != windowID {
                                hostWindowID = windowID
                            }
                        }
                    }
                }
            }
            .overlay {
                if cornerRadius > 0 {
                    shape.strokeBorder(
                        isSelected
                            ? theme.primaryFill.opacity(theme.isDark ? 0.36 : 0.28)
                            : .clear,
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(theme.primaryFill)
                        .frame(width: 3)
                        .padding(.vertical, cornerRadius == 0 ? 6 : 7)
                        .padding(.leading, 2)
                        .allowsHitTesting(false)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .scale(scale: 0.65, anchor: .leading).combined(with: .opacity)
                        )
                }
            }
            .contentShape(shape)
            .animation(WorkbenchMotion.hover(entering: effectiveHovered, reduceMotion: reduceMotion), value: effectiveHovered)
            .animation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion), value: isSelected)
            .animation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion), value: isChecked)
            .onChange(of: isRowHovered) { _, newValue in
                onHoverChanged?(newValue)
            }
            .onDisappear {
                let wasRowHovered = PrismHoverRegistry.shared.isHovered(rowID, in: hostWindowID)
                PrismHoverRegistry.shared.clearIfMatching(rowID, inWindowID: hostWindowID)
                if wasRowHovered {
                    onHoverChanged?(false)
                }
            }
    }
}

public extension View {
    func prismHoverRow(
        isSelected: Bool = false,
        isChecked: Bool = false,
        isExternallyHovered: Bool = false,
        cornerRadius: CGFloat = 8,
        baseFill: Color = .clear,
        onHoverChanged: ((Bool) -> Void)? = nil
    ) -> some View {
        modifier(PrismHoverRowModifier(
            isSelected: isSelected,
            isChecked: isChecked,
            isExternallyHovered: isExternallyHovered,
            cornerRadius: cornerRadius,
            baseFill: baseFill,
            onHoverChanged: onHoverChanged
        ))
    }
}

// MARK: - 7. Restrained Activity & Scanning Indicators

/// Precision breathing status dot with delicate expanding halo (strictly static under Reduce Motion).
public struct PrismPulseIndicator: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    private let color: Color?
    private let size: CGFloat
    private let isActive: Bool

    public init(color: Color? = nil, size: CGFloat = 6.5, isActive: Bool = true) {
        self.color = color
        self.size = size
        self.isActive = isActive
    }

    public var body: some View {
        let dotColor = color ?? theme.successFill
        ZStack {
            if isActive && !reduceMotion {
                Circle()
                    .stroke(dotColor.opacity(isPulsing ? 0.0 : 0.45), lineWidth: 1.2)
                    .frame(width: size, height: size)
                    .scaleEffect(isPulsing ? 2.1 : 1.0)
                    .animation(
                        .easeOut(duration: 1.7).repeatForever(autoreverses: false),
                        value: isPulsing
                    )
            }
            Circle()
                .fill(dotColor)
                .frame(width: size, height: size)
        }
        .frame(width: size * 1.45, height: size * 1.45)
        .onAppear {
            if isActive && !reduceMotion {
                isPulsing = true
            }
        }
        .onChange(of: isActive) { _, active in
            isPulsing = active && !reduceMotion
        }
        .onChange(of: reduceMotion) { _, reduced in
            isPulsing = isActive && !reduced
        }
        .accessibilityHidden(true)
    }
}

/// Precision open-arc scanning indicator replacing generic default spinners
/// (calm static precision ring under Reduce Motion).
public struct PrismScanningRing: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRotating = false

    private let size: CGFloat
    private let lineWidth: CGFloat
    private let tint: Color?

    public init(size: CGFloat = 22, lineWidth: CGFloat = 2.2, tint: Color? = nil) {
        self.size = size
        self.lineWidth = lineWidth
        self.tint = tint
    }

    public var body: some View {
        let ringColor = tint ?? theme.primaryFill
        ZStack {
            Circle()
                .stroke(theme.inset, lineWidth: lineWidth)
            Circle()
                .trim(from: 0.06, to: 0.72)
                .stroke(
                    AngularGradient(
                        colors: [ringColor.opacity(0.18), ringColor],
                        center: .center,
                        startAngle: .degrees(20),
                        endAngle: .degrees(260)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(reduceMotion ? -90 : (isRotating ? 270 : -90)))
                .animation(
                    reduceMotion ? nil : .linear(duration: 0.95).repeatForever(autoreverses: false),
                    value: isRotating
                )
        }
        .frame(width: size, height: size)
        .onAppear {
            if !reduceMotion {
                isRotating = true
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            isRotating = !reduced
        }
        .accessibilityHidden(true)
    }
}
