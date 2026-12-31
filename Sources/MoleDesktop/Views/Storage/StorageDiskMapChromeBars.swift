import SwiftUI
import AppKit
import MoleDesktopCore

/// Tactile press style for compact chart-mode and breadcrumb controls.
private struct DiskChromePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion || isOffscreenCapture
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.965 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduced), value: configuration.isPressed)
    }
}

/// Interactive breadcrumb item with subtle hover pill highlight and press feedback.
private struct DiskBreadcrumbButton: View {
    let name: String
    let isLast: Bool
    let action: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Button(action: action) {
            ZStack {
                Text(name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .hidden()
                Text(name)
                    .font(.system(size: 11.5, weight: isLast ? .semibold : .medium))
                    .foregroundStyle(isLast ? theme.inkPrimary : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                    .lineLimit(1)
            }
            .padding(.horizontal, 4.5)
            .padding(.vertical, 2)
            .background(
                isHovered && !isLast ? theme.hoverFill : .clear,
                in: shape
            )
            .contentShape(shape)
        }
        .buttonStyle(DiskChromePressStyle())
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                isHovered = hovering
            }
        }
        .onDisappear {
            isHovered = false
        }
    }
}

/// Top path breadcrumb, quick folder presets, Sunburst/Treemap sliding toggle, and Inspector toggle for `⌘3 磁盘 / Disk`.
struct StorageDiskMapChromeBars: View {
    let storage: StorageWorkbenchStore
    @Binding var chartMode: DiskMapChartMode
    let isInspectorPresented: Bool
    let onToggleInspector: () -> Void
    let onPickFolder: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var chartModeNamespace
    @State private var hoveredChartMode: DiskMapChartMode?

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var presets: [(label: String, path: String)] {
        let home = NSHomeDirectory()
        return [
            (l10n.tr("个人主目录", "Home"), home),
            (l10n.tr("资源库", "Library"), "\(home)/Library"),
            (l10n.tr("项目", "Projects"), "\(home)/Projects"),
            (l10n.tr("下载", "Downloads"), "\(home)/Downloads")
        ].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    var body: some View {
        HStack(spacing: 8) {
            // Persistent Left-Anchored Breadcrumb / Scan Status Capsule (0.0pt shift on right controls)
            breadcrumbSlot
                .frame(maxWidth: .infinity, alignment: .leading)

            // Right-Anchored Presets, Folder Picker, Chart Mode Toggle, and Inspector Toggle
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    let activeRoot = storage.pendingAnalyzeRootPath ?? storage.analyzeRootPath
                    ForEach(presets, id: \.path) { preset in
                        let active = activeRoot == preset.path
                        Button { storage.startDiskAnalysis(path: preset.path) } label: {
                            ZStack {
                                Text(preset.label)
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .lineLimit(1)
                                    .hidden()
                                Text(preset.label)
                                    .font(.system(size: 11.2, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(
                            PrismSoftPillButtonStyle(
                                tone: active ? .primary : .neutral,
                                horizontalPadding: 9.5,
                                verticalPadding: 5.5
                            )
                        )
                        .fixedSize()
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }

                    Button(action: onPickFolder) {
                        Label(l10n.tr("选择文件夹…", "Choose Folder…"), systemImage: "folder.badge.plus")
                            .font(.system(size: 11.2, weight: .medium))
                            .lineLimit(1)
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: 14,
                            horizontalPadding: 10,
                            height: 28,
                            surface: .card
                        )
                    )
                    .fixedSize()
                }
                .fixedSize()

                // Sunburst <-> Treemap Sliding Segmented Control
                HStack(spacing: 2) {
                    ForEach(DiskMapChartMode.allCases) { mode in
                        chartModeButton(mode)
                    }
                }
                .padding(2.5)
                .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
                )
                .fixedSize()

                // Inspector Toggle
                Button {
                    withAnimation(WorkbenchMotion.inspectorToggle(reduceMotion: effectiveReduceMotion)) {
                        onToggleInspector()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(
                    PrismIconButtonStyle(
                        size: 28,
                        cornerRadius: MeridianMetrics.controlRadius,
                        isActive: isInspectorPresented
                    )
                )
                .fixedSize()
                .help(isInspectorPresented ? "\(L10n.hideInspector(l10n.resolved)) (⌘⌥I)" : "\(L10n.showInspector(l10n.resolved)) (⌘⌥I)")
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(theme.page)
        .onDisappear {
            hoveredChartMode = nil
        }
    }

    private var breadcrumbSlot: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
        let activePath = storage.pendingAnalyzeRootPath ?? storage.currentAnalyzeNode?.path ?? storage.analyzeRootPath
        let targetName = URL(fileURLWithPath: activePath).lastPathComponent

        return HStack(spacing: 5) {
            if storage.isAnalyzing {
                PrismScanningRing(size: 10, lineWidth: 1.5)
                Text(l10n.tr("正在扫描 \(targetName)…", "Scanning \(targetName)…"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if storage.currentAnalyzeNode != nil, !storage.analyzeBreadcrumbs.isEmpty {
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.primaryInk)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            ForEach(Array(storage.analyzeBreadcrumbs.enumerated()), id: \.element.id) { idx, crumb in
                                if idx > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(theme.inkTertiary)
                                }
                                let isLast = idx == storage.analyzeBreadcrumbs.count - 1
                                DiskBreadcrumbButton(name: crumb.name, isLast: isLast) {
                                    storage.navigateBreadcrumb(to: idx)
                                }
                                .id(crumb.id)
                            }
                        }
                    }
                    .onChange(of: storage.analyzeBreadcrumbs.last?.id) { _, lastID in
                        if let lastID {
                            proxy.scrollTo(lastID, anchor: .trailing)
                        }
                    }
                }
            } else {
                Image(systemName: "internaldrive")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.inkTertiary)
                Text(targetName.isEmpty ? activePath : targetName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .leading)
        .background(theme.card, in: shape)
        .overlay(shape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
        .help(activePath)
    }

    private func chartModeButton(_ mode: DiskMapChartMode) -> some View {
        let active = chartMode == mode
        let isHovered = hoveredChartMode == mode
        let pillShape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        let activeFill = theme.isDark ? theme.inset : theme.card

        return Button {
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                chartMode = mode
            }
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: mode.systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(active ? theme.primaryInk : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                    .frame(width: 12, height: 12)
                ZStack {
                    Text(mode.title(l10n.resolved))
                        .font(.system(size: 11.2, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(mode.title(l10n.resolved))
                        .font(.system(size: 11.2, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.inkPrimary : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background {
                if active {
                    pillShape
                        .fill(activeFill)
                        .overlay(pillShape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                        .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.055), radius: 3, x: 0, y: 1)
                        .matchedGeometryEffect(id: "diskChartModePill", in: chartModeNamespace)
                } else if isHovered {
                    pillShape.fill(theme.hoverFill)
                }
            }
            .contentShape(pillShape)
        }
        .buttonStyle(DiskChromePressStyle())
        .fixedSize()
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                hoveredChartMode = hovering ? mode : (hoveredChartMode == mode ? nil : hoveredChartMode)
            }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
