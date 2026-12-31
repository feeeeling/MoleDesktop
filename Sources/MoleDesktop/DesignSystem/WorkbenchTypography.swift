import SwiftUI
import MoleDesktopCore

/// Metric scale levels for monospaced tabular numeric readouts.
public enum WorkbenchMetricScale: Sendable {
    case hero
    case section
    case compact
    case micro

    var fontSize: CGFloat {
        switch self {
        case .hero: return 24
        case .section: return 15.5
        case .compact: return 12.5
        case .micro: return 11
        }
    }

    var weight: Font.Weight {
        switch self {
        case .hero: return .bold
        case .section: return .semibold
        case .compact, .micro: return .semibold
        }
    }

    var design: Font.Design {
        switch self {
        case .hero, .section: return .rounded
        case .compact, .micro: return .default
        }
    }
}

private struct WorkbenchTitleModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    func body(content: Content) -> some View {
        content
            .font(.system(size: 16, weight: .bold))
            .tracking(-0.2)
            .foregroundStyle(theme.inkPrimary)
            .monospacedDigit()
    }
}

private struct WorkbenchSectionModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(theme.inkPrimary)
            .monospacedDigit()
    }
}

private struct WorkbenchBodyModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    let weight: Font.Weight
    let tint: Color?

    func body(content: Content) -> some View {
        content
            .font(.system(size: 12.5, weight: weight))
            .foregroundStyle(tint ?? theme.inkPrimary)
            .monospacedDigit()
    }
}

private struct WorkbenchMonoMetricModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    let scale: WorkbenchMetricScale
    let tint: Color?

    func body(content: Content) -> some View {
        content
            .font(.system(size: scale.fontSize, weight: scale.weight, design: scale.design))
            .monospacedDigit()
            .foregroundStyle(tint ?? theme.inkPrimary)
    }
}

private struct WorkbenchPathModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    let lineLimit: Int?

    func body(content: Content) -> some View {
        content
            .font(.system(size: 11.5, weight: .regular, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(theme.inkTertiary)
            .truncationMode(.middle)
            .lineLimit(lineLimit)
    }
}

private struct WorkbenchCaptionModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    let weight: Font.Weight
    let tint: Color?

    func body(content: Content) -> some View {
        content
            .font(.system(size: 11, weight: weight))
            .monospacedDigit()
            .foregroundStyle(tint ?? theme.inkTertiary)
    }
}

private struct WorkbenchDiagnosticCodeModifier: ViewModifier {
    @Environment(\.meridianTheme) private var theme
    func body(content: Content) -> some View {
        content
            .font(.system(size: 11, weight: .regular, design: .monospaced))
            .foregroundStyle(theme.inkSecondary)
            .textSelection(.enabled)
    }
}

public extension View {
    func workbenchTitle() -> some View {
        modifier(WorkbenchTitleModifier())
    }

    func workbenchSection() -> some View {
        modifier(WorkbenchSectionModifier())
    }

    func workbenchBody(weight: Font.Weight = .regular, tint: Color? = nil) -> some View {
        modifier(WorkbenchBodyModifier(weight: weight, tint: tint))
    }

    func workbenchMonoMetric(_ scale: WorkbenchMetricScale = .compact, tint: Color? = nil) -> some View {
        modifier(WorkbenchMonoMetricModifier(scale: scale, tint: tint))
    }

    func workbenchPath(lineLimit: Int? = 1) -> some View {
        modifier(WorkbenchPathModifier(lineLimit: lineLimit))
    }

    func workbenchCaption(weight: Font.Weight = .regular, tint: Color? = nil) -> some View {
        modifier(WorkbenchCaptionModifier(weight: weight, tint: tint))
    }

    func workbenchDiagnosticCode() -> some View {
        modifier(WorkbenchDiagnosticCodeModifier())
    }
}
