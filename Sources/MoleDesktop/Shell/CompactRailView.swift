import SwiftUI
import MoleDesktopCore

/// Scheme D 84pt compact vertical navigation rail (collapses to 56pt icon-only in narrow inspector layouts).
/// Strictly observes navigation + engine availability + `keepAwake.isActive` only — zero 5s telemetry or 1s countdown coupling.
struct CompactRailView: View {
    let navigation: WorkbenchNavigationStore
    let keepAwake: KeepAwakeStore
    let isEngineReady: Bool
    let engineVersion: String
    let isCompact: Bool
    let onOpenSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hoveredDomain: WorkbenchDomain?
    @State private var isHoveringSettings = false

    var body: some View {
        VStack(spacing: 0) {
            brandHeader
                .padding(.top, 10)
                .padding(.bottom, 10)

            VStack(spacing: 4) {
                ForEach(WorkbenchDomain.allCases) { domain in
                    railButton(for: domain)
                }
            }
            .padding(.horizontal, isCompact ? 6 : 8)

            Spacer(minLength: 12)

            HairlineDivider()
                .padding(.horizontal, isCompact ? 8 : 10)
                .padding(.bottom, 8)

            footerControls
                .padding(.horizontal, isCompact ? 6 : 8)
                .padding(.bottom, 10)
        }
        .frame(width: isCompact ? WorkbenchMetrics.railCompactWidth : WorkbenchMetrics.railWidth)
        .frame(maxHeight: .infinity)
        .background(WorkbenchPalette.surface)
    }

    private var brandHeader: some View {
        ZStack {
            RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                .fill(WorkbenchPalette.accentSoft)
                .frame(width: 28, height: 28)
            Image(systemName: "sparkle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WorkbenchPalette.accent)
        }
        .accessibilityLabel("Mole Workbench")
        .help("Mole Workbench")
    }

    private func railButton(for domain: WorkbenchDomain) -> some View {
        let isSelected = navigation.selectedDomain == domain
        let isHovered = hoveredDomain == domain
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        let foreground = isSelected ? WorkbenchPalette.accent : WorkbenchPalette.secondary
        let background: Color = isSelected
            ? WorkbenchPalette.selection
            : (isHovered ? WorkbenchPalette.inset : .clear)

        return Button {
            navigation.selectDomain(domain)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: domain.systemImage)
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 22, height: 20)
                if !isCompact {
                    Text(domain.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: isCompact ? 42 : 52)
            .background(background, in: shape)
            .overlay(
                shape.strokeBorder(
                    (isSelected && contrast == .increased) ? WorkbenchPalette.accent : .clear,
                    lineWidth: 1
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: reduceMotion)) {
                hoveredDomain = hovering ? domain : (hoveredDomain == domain ? nil : hoveredDomain)
            }
        }
        .help("\(domain.title) (\(domain.shortcutDisplay))")
        .accessibilityLabel(domain.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var footerControls: some View {
        VStack(spacing: 8) {
            if keepAwake.isActive {
                HStack(spacing: 4) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 10, weight: .semibold))
                    if !isCompact {
                        Text("Awake")
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(WorkbenchPalette.accentText)
                .padding(.horizontal, isCompact ? 6 : 8)
                .padding(.vertical, 3.5)
                .background(WorkbenchPalette.accentSoft, in: Capsule(style: .continuous))
                .help("Keep Screen On active")
                .accessibilityLabel("Keep Screen On active")
            }

            if !isEngineReady {
                HStack(spacing: 5) {
                    Circle()
                        .fill(WorkbenchPalette.amber)
                        .frame(width: 6, height: 6)
                    if !isCompact {
                        Text("Offline")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(WorkbenchPalette.amber)
                            .lineLimit(1)
                    }
                }
                .help("Engine unavailable")
                .accessibilityLabel("Engine unavailable")
            }

            let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
            Button(action: onOpenSettings) {
                VStack(spacing: 3) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                    if !isCompact {
                        Text("Settings")
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(WorkbenchPalette.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: isCompact ? 34 : 40)
                .background(isHoveringSettings ? WorkbenchPalette.inset : .clear, in: shape)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: reduceMotion)) {
                    isHoveringSettings = hovering
                }
            }
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
        }
    }
}
