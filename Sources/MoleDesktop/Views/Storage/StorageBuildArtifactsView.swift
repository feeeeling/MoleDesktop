import SwiftUI
import MoleDesktopCore

/// Clean · Build Artifacts lens with explicit Project Scan Roots banner and floating `SafeCollectorBar`.
struct StorageBuildArtifactsView: View {
    let storage: StorageWorkbenchStore
    let onOpenSettings: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }
    private var selectedItems: [PurgeArtifactEntry] { storage.purgeArtifacts.filter(\.isSelected) }
    private var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.sizeBytes } }

    private var selectableArtifacts: [PurgeArtifactEntry] {
        storage.purgeArtifacts.filter { !storage.protectionGuidance(for: $0.path).isProtected }
    }

    private var allSelectableChecked: Bool {
        !selectableArtifacts.isEmpty && selectableArtifacts.allSatisfy(\.isSelected)
    }

    var body: some View {
        VStack(spacing: 10) {
            scanRootsHeader
                .padding(.horizontal, 20)

            ZStack(alignment: .bottom) {
                if storage.isScanningPurge {
                    VStack(spacing: 12) {
                        PrismScanningRing(size: 32, lineWidth: 2.8)
                        Text(l10n.tr("正在扫描项目构建产物…", "Scanning project build artifacts…"))
                            .workbenchSection()
                        Text(l10n.tr("查找 node_modules、DerivedData、.build、target 等可再生构建目录。", "Inspecting regenerable build folders inside configured scan roots."))
                            .workbenchCaption()
                        Button { storage.cancelPurgeScan() } label: {
                            Text(l10n.tr("停止扫描", "Cancel Scan"))
                                .font(.system(size: 11.8, weight: .semibold))
                        }
                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: MeridianMetrics.controlRadius, horizontalPadding: 12, height: 28, surface: .card))
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if case .failed = storage.purgeLoadState {
                    emptyOrErrorView
                } else if storage.purgeArtifacts.isEmpty {
                    emptyOrErrorView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(
                                    l10n.tr(
                                        "可再生构建目录（\(ByteFormatting.formatCount(storage.purgeArtifacts.count))）",
                                        "Build Artifacts (\(ByteFormatting.formatCount(storage.purgeArtifacts.count)))"
                                    )
                                )
                                .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                                .contentTransition(.numericText())

                                Spacer(minLength: 8)

                                if !selectableArtifacts.isEmpty {
                                    Button {
                                        toggleAllArtifacts(select: !allSelectableChecked)
                                    } label: {
                                        Text(allSelectableChecked ? l10n.tr("清空已选", "Clear") : l10n.tr("全选", "Select All"))
                                            .font(.system(size: 10.8, weight: .semibold))
                                            .lineLimit(1)
                                            .frame(minWidth: 66)
                                    }
                                    .buttonStyle(PrismSoftPillButtonStyle(tone: allSelectableChecked ? .neutral : .primary, horizontalPadding: 8.5, verticalPadding: 3))
                                }
                            }

                            PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius) {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(storage.purgeArtifacts.enumerated()), id: \.element.id) { idx, item in
                                        BuildArtifactItemRow(
                                            item: item,
                                            isProtected: storage.protectionGuidance(for: item.path).isProtected,
                                            onToggle: { storage.togglePurgeArtifact(item.id) }
                                        )
                                        if idx < storage.purgeArtifacts.count - 1 {
                                            HairlineDivider().padding(.leading, 40)
                                        }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, MeridianMetrics.collectorBottomInset)
                    }

                    floatingCollectorBar
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private func toggleAllArtifacts(select: Bool) {
        withAnimation(WorkbenchMotion.press(reduceMotion: effectiveReduceMotion)) {
            for item in selectableArtifacts where item.isSelected != select {
                storage.togglePurgeArtifact(item.id)
            }
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch storage.purgeLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: l10n.tr("构建产物扫描失败", "Build Artifact Scan Failed"),
                message: message,
                actionTitle: L10n.retry(l10n.resolved),
                action: { storage.scanPurgeDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: l10n.tr("已取消构建产物扫描", "Build Artifact Scan Cancelled"),
                message: l10n.tr("扫描已停止，可随时重新扫描已配置的项目目录。", "Scan stopped before completing."),
                actionTitle: l10n.tr("扫描构建产物", "Scan Build Artifacts"),
                action: { storage.scanPurgeDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: l10n.tr("未发现闲置构建目录", "No Large Build Artifacts Found"),
                message: l10n.tr("未配置或未发现闲置构建目录，可前往「设置 ▸ 安全与扫描」添加项目扫描文件夹。", "No idle build folders found. Configure Project Scan Roots in Settings."),
                actionTitle: l10n.tr("前往设置配置目录 →", "Configure Scan Roots →"),
                action: onOpenSettings
            )
        default:
            WorkbenchEmptyState(
                systemImage: "hammer",
                title: l10n.tr("扫描项目构建产物", "Project Build Artifacts"),
                message: l10n.tr("查找各代码仓库中体积庞大的 node_modules、.build、target、DerivedData 与 dist 目录。", "Inspect large regenerable build folders across your configured project scan roots."),
                actionTitle: l10n.tr("开始扫描构建产物", "Scan Build Artifacts"),
                action: { storage.scanPurgeDryRun() }
            )
        }
    }

    private var scanRootsHeader: some View {
        let roots = storage.projectScanRoots
        let rootSummary = roots.isEmpty
            ? l10n.tr("尚未配置项目扫描目录", "No project scan roots configured")
            : roots.prefix(3).map(\.rawPath).joined(separator: " · ") + (roots.count > 3 ? " (+\(roots.count - 3))" : "")

        return PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
            HStack(spacing: 10) {
                PrismGlyphBadge("folder.badge.gearshape", tone: .data, size: 28, iconSize: 13)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(l10n.tr("项目构建产物扫描目录", "Project Scan Roots"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                        if roots.allSatisfy(\.isDefaultFallback) && !roots.isEmpty {
                            SemanticStatusPill(l10n.tr("默认目录", "Default Scope"), systemImage: "folder", tone: .neutral)
                        } else {
                            SemanticStatusPill(
                                l10n.tr("已配置 \(roots.count) 个目录", "Custom · \(roots.count)"),
                                systemImage: "folder.fill",
                                tone: .primary
                            )
                        }
                    }
                    Text(rootSummary).workbenchPath(lineLimit: 1)
                }

                Spacer(minLength: 8)

                Button(action: onOpenSettings) {
                    Label(l10n.tr("编辑扫描目录…", "Edit Scan Roots…"), systemImage: "gearshape")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 10, verticalPadding: 5.5))
            }
        }
    }

    private var floatingCollectorBar: some View {
        let sizeText = ByteFormatting.format(selectedBytes)
        return SafeCollectorBar(
            headline: l10n.tr(
                "已选 \(selectedItems.count) / \(storage.purgeArtifacts.count) 个构建目录 ·",
                "\(selectedItems.count) of \(storage.purgeArtifacts.count) build folders staged ·"
            ),
            sizeText: selectedItems.isEmpty ? "" : sizeText,
            safetySubtitle: l10n.tr("移至废纸篓（重新构建即可恢复，绝不改动源代码）", "Moves regenerable build folders to Trash (source code untouched)"),
            segments: selectedItems.enumerated().map { idx, item in
                (Double(item.sizeBytes), theme.sunburstSwatches[idx % theme.sunburstSwatches.count].fill)
            },
            primaryTitle: selectedItems.isEmpty
                ? l10n.tr("移至废纸篓", "Move to Trash")
                : l10n.tr("移至废纸篓 (\(sizeText))", "Move \(sizeText) to Trash"),
            commitTone: .safeTrash,
            canCommit: !selectedItems.isEmpty && !storage.isExecutingClean && !storage.isPurgePreviewStaleAfterFailure,
            onCommit: { storage.requestPurgeArtifactsTrashConfirmation() }
        ) {
            Button { storage.scanPurgeDryRun() } label: {
                Text(L10n.rescan(l10n.resolved))
                    .font(.system(size: 11.8, weight: .medium))
            }
            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 10, height: 32, surface: .block))
            .disabled(storage.isScanningPurge || storage.isExecutingClean)
        }
    }
}

/// Isolated build artifact row with `.prismHoverRow` and a stable trailing Reveal-in-Finder button slot.
private struct BuildArtifactItemRow: View {
    let item: PurgeArtifactEntry
    let isProtected: Bool
    let onToggle: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let showTrailing = (isHovered || item.isSelected) && !isOffscreenCapture

        return HStack(spacing: 10) {
            if isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.warningInk)
                    .frame(width: 18, height: 18)
            } else {
                Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in onToggle() }))
                    .labelsHidden()
                    .toggleStyle(WorkbenchCheckboxToggleStyle())
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.projectName).workbenchBody(weight: .semibold).lineLimit(1)
                    SemanticStatusPill(item.artifactName, systemImage: "shippingbox", tone: .caution)
                }
                Text(PathFormatting.abbreviatingHome(item.path))
                    .workbenchPath(lineLimit: 1)
                    .help(item.path)
            }

            Spacer(minLength: 8)

            Text(ByteFormatting.format(item.sizeBytes))
                .workbenchMonoMetric(.compact, tint: theme.inkPrimary)
                .frame(width: 78, alignment: .trailing)

            // Stable trailing action slot (never shifts text/size layout)
            Button { StoragePathActions.revealInFinder(item.path) } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 6))
            .opacity(showTrailing ? 1 : 0)
            .allowsHitTesting(showTrailing)
            .animation(WorkbenchMotion.hover(entering: showTrailing, reduceMotion: effectiveReduceMotion), value: showTrailing)
            .help(L10n.revealInFinder(l10n.resolved))
            .frame(width: 26, height: 26)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9.5)
        .prismHoverRow(
            isSelected: false,
            isChecked: item.isSelected,
            cornerRadius: 0,
            baseFill: theme.card,
            onHoverChanged: { entering in
                isHovered = entering
            }
        )
        .onTapGesture {
            if !isProtected { onToggle() }
        }
    }
}
