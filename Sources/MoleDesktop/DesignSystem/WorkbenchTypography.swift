import SwiftUI

/// Metric scale levels for monospaced tabular numeric readouts.
public enum WorkbenchMetricScale: Sendable {
    case hero
    case section
    case compact
    case micro

    var fontSize: CGFloat {
        switch self {
        case .hero: return 24
        case .section: return 16
        case .compact: return 13
        case .micro: return 11
        }
    }

    var weight: Font.Weight {
        switch self {
        case .hero, .section: return .semibold
        case .compact, .micro: return .medium
        }
    }
}

private struct WorkbenchTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 16, weight: .semibold))
            .tracking(-0.2)
            .foregroundStyle(WorkbenchPalette.ink)
            .monospacedDigit()
    }
}

private struct WorkbenchSectionModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(WorkbenchPalette.ink)
            .monospacedDigit()
    }
}

private struct WorkbenchBodyModifier: ViewModifier {
    let weight: Font.Weight
    let tint: Color

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: weight))
            .foregroundStyle(tint)
            .monospacedDigit()
    }
}

private struct WorkbenchMonoMetricModifier: ViewModifier {
    let scale: WorkbenchMetricScale
    let tint: Color

    func body(content: Content) -> some View {
        content
            .font(.system(size: scale.fontSize, weight: scale.weight))
            .monospacedDigit()
            .foregroundStyle(tint)
    }
}

private struct WorkbenchPathModifier: ViewModifier {
    let lineLimit: Int?

    func body(content: Content) -> some View {
        content
            .font(.system(size: 12, weight: .regular))
            .monospacedDigit()
            .foregroundStyle(WorkbenchPalette.muted)
            .truncationMode(.middle)
            .lineLimit(lineLimit)
    }
}

private struct WorkbenchCaptionModifier: ViewModifier {
    let weight: Font.Weight
    let tint: Color

    func body(content: Content) -> some View {
        content
            .font(.system(size: 11, weight: weight))
            .monospacedDigit()
            .foregroundStyle(tint)
    }
}

public extension View {
    func workbenchTitle() -> some View {
        modifier(WorkbenchTitleModifier())
    }

    func workbenchSection() -> some View {
        modifier(WorkbenchSectionModifier())
    }

    func workbenchBody(weight: Font.Weight = .regular, tint: Color = WorkbenchPalette.ink) -> some View {
        modifier(WorkbenchBodyModifier(weight: weight, tint: tint))
    }

    func workbenchMonoMetric(_ scale: WorkbenchMetricScale = .compact, tint: Color = WorkbenchPalette.ink) -> some View {
        modifier(WorkbenchMonoMetricModifier(scale: scale, tint: tint))
    }

    func workbenchPath(lineLimit: Int? = 1) -> some View {
        modifier(WorkbenchPathModifier(lineLimit: lineLimit))
    }

    func workbenchCaption(weight: Font.Weight = .regular, tint: Color = WorkbenchPalette.muted) -> some View {
        modifier(WorkbenchCaptionModifier(weight: weight, tint: tint))
    }

    /// Monospaced diagnostic text restricted to collapsed Engine Diagnostics disclosures.
    func workbenchDiagnosticCode() -> some View {
        self
            .font(.system(size: 11, weight: .regular, design: .monospaced))
            .foregroundStyle(WorkbenchPalette.secondary)
            .textSelection(.enabled)
    }
}

#Preview("Workbench Typography") {
    VStack(alignment: .leading, spacing: 8) {
        Text("Macintosh HD").workbenchTitle()
        Text("Reclaimable Caches").workbenchSection()
        Text("14.80 GB").workbenchMonoMetric(.hero, tint: WorkbenchPalette.accentText)
        Text("~/Library/Caches/com.spotify.client").workbenchPath()
        Text("6 categories · 1,840 items").workbenchCaption()
    }
    .padding(16)
    .frame(width: 320, alignment: .leading)
    .background(WorkbenchPalette.canvas)
}
