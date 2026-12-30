import SwiftUI

/// True 1-physical-pixel divider calibrated via displayScale and Increase Contrast.
public struct HairlineDivider: View {
    public enum Emphasis: Sendable { case subtle, strong }

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    private let axis: Axis
    private let emphasis: Emphasis

    public init(_ axis: Axis = .horizontal, emphasis: Emphasis = .subtle) {
        self.axis = axis
        self.emphasis = emphasis
    }

    public var body: some View {
        let onePx = 1.0 / max(displayScale, 1.0)
        let increased = contrast == .increased
        let thickness = increased ? max(1.0, onePx) : onePx
        let color = (increased || emphasis == .strong) ? WorkbenchPalette.hairlineStrong : WorkbenchPalette.hairlineSubtle
        Rectangle()
            .fill(color)
            .frame(width: axis == .vertical ? thickness : nil, height: axis == .horizontal ? thickness : nil)
            .accessibilityHidden(true)
    }
}

/// Compact keyboard shortcut keycap hint (e.g. ⌘K, ⌘⌥I).
/// Uses full `WorkbenchPalette.outline` stroke so Light & Dark non-text contrast exceeds WCAG >= 3.0:1 (R3-23).
public struct KeycapHint: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    private let keys: String

    public init(_ keys: String) { self.keys = keys }

    public var body: some View {
        let stroke = contrast == .increased ? 1.0 : max(1.0, 1.0 / max(displayScale, 1.0))
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.keycapRadius, style: .continuous)
        Text(keys)
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(WorkbenchPalette.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(WorkbenchPalette.inset, in: shape)
            .overlay(shape.strokeBorder(WorkbenchPalette.outline, lineWidth: stroke))
            .accessibilityHidden(true)
    }
}

/// Semantic tone pairing icon, foreground text, and soft tint (never color-only).
public enum WorkbenchStatusTone: Sendable {
    case healthy, caution, danger, neutral

    var foreground: Color {
        switch self {
        case .healthy: WorkbenchPalette.accentText
        case .caution: WorkbenchPalette.amber
        case .danger: WorkbenchPalette.coral
        case .neutral: WorkbenchPalette.secondary
        }
    }
    var background: Color {
        switch self {
        case .healthy: WorkbenchPalette.accentSoft
        case .caution: WorkbenchPalette.amberSoft
        case .danger: WorkbenchPalette.coralSoft
        case .neutral: WorkbenchPalette.inset
        }
    }
}

/// Status pill combining an SF Symbol icon, concise text, and tonal tint.
public struct SemanticStatusPill: View {
    private let text: String
    private let systemImage: String
    private let tone: WorkbenchStatusTone

    public init(_ text: String, systemImage: String, tone: WorkbenchStatusTone) {
        self.text = text; self.systemImage = systemImage; self.tone = tone
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).font(.system(size: 10.5, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .medium)).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tone.background, in: Capsule(style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}

/// High-contrast dual-mode checkbox style meeting WCAG >= 3:1 non-text outline requirements.
public struct WorkbenchCheckboxToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    shape
                        .fill(configuration.isOn ? WorkbenchPalette.accent : WorkbenchPalette.canvas)
                        .frame(width: 14, height: 14)
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(WorkbenchPalette.onAction)
                    } else {
                        shape
                            .strokeBorder(WorkbenchPalette.outline, lineWidth: 1.5)
                            .frame(width: 14, height: 14)
                    }
                }
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
    }
}

/// Quiet solid workspace container with calibrated 1px border.
public struct WorkbenchSurfaceCard<Content: View>: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let fill: Color
    private let content: Content

    public init(
        padding: CGFloat = 14,
        cornerRadius: CGFloat = WorkbenchMetrics.cardRadius,
        fill: Color = WorkbenchPalette.surface,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding; self.cornerRadius = cornerRadius
        self.fill = fill; self.content = content()
    }

    public var body: some View {
        let increased = contrast == .increased
        let stroke = increased ? 1.0 : (1.0 / max(displayScale, 1.0))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(increased ? WorkbenchPalette.outline : WorkbenchPalette.hairlineSubtle, lineWidth: stroke))
    }
}

/// Plain-language empty state with zero raw CLI flags or internal jargon.
public struct WorkbenchEmptyState: View {
    private let systemImage: String
    private let title: String
    private let message: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(systemImage: String, title: String, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.systemImage = systemImage; self.title = title; self.message = message
        self.actionTitle = actionTitle; self.action = action
    }

    public var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(WorkbenchPalette.muted)
                .accessibilityHidden(true)
            Text(title).workbenchSection()
            Text(message).workbenchCaption().multilineTextAlignment(.center).frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.onAction)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(WorkbenchPalette.actionFill, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

/// Global right-side utility cluster shared by all 4 workbench domains (`⌘K` + optional `⌘⌥I` inspector toggle).
public struct WorkbenchGlobalToolbarCluster: View {
    private let onOpenPalette: () -> Void
    private let showInspectorToggle: Bool
    private let isInspectorPresented: Bool
    private let onToggleInspector: (() -> Void)?

    public init(
        onOpenPalette: @escaping () -> Void,
        showInspectorToggle: Bool = false,
        isInspectorPresented: Bool = false,
        onToggleInspector: (() -> Void)? = nil
    ) {
        self.onOpenPalette = onOpenPalette
        self.showInspectorToggle = showInspectorToggle
        self.isInspectorPresented = isInspectorPresented
        self.onToggleInspector = onToggleInspector
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        HStack(spacing: 6) {
            Button(action: onOpenPalette) {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10.5, weight: .medium))
                    KeycapHint("⌘K")
                }
                .foregroundStyle(WorkbenchPalette.secondary)
                .padding(.horizontal, 7).frame(height: 28)
                .background(WorkbenchPalette.inset, in: shape)
            }
            .buttonStyle(.plain)
            .help("Open Command Palette (⌘K)")
            .accessibilityLabel("Open Command Palette")

            if showInspectorToggle, let onToggleInspector {
                Button(action: onToggleInspector) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isInspectorPresented ? WorkbenchPalette.accent : WorkbenchPalette.secondary)
                        .frame(width: 28, height: 28)
                        .background(isInspectorPresented ? WorkbenchPalette.selection : WorkbenchPalette.inset, in: shape)
                }
                .buttonStyle(.plain)
                .help(isInspectorPresented ? "Hide Inspector (⌘⌥I)" : "Show Inspector (⌘⌥I)")
                .accessibilityLabel(isInspectorPresented ? "Hide Inspector" : "Show Inspector")
                .accessibilityValue(isInspectorPresented ? "Shown" : "Hidden")
            }
        }
    }
}

#Preview("Workbench Chrome") {
    VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 8) {
            KeycapHint("⌘K")
            SemanticStatusPill("Healthy", systemImage: "checkmark.circle.fill", tone: .healthy)
            SemanticStatusPill("1 Orphaned", systemImage: "exclamationmark.triangle.fill", tone: .caution)
        }
        HairlineDivider()
        WorkbenchSurfaceCard {
            WorkbenchEmptyState(systemImage: "sparkles", title: "No reclaimable items found", message: "Your caches are already clean.", actionTitle: "Scan Again", action: {})
                .frame(height: 130)
        }
    }
    .padding(16).frame(width: 380).background(WorkbenchPalette.canvas)
}
