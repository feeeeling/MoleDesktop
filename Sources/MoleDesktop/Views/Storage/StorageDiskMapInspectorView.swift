import SwiftUI
import MoleDesktopCore

/// Right-hand Folder Inspector for `⌘3 磁盘 / Disk` with bilingual D3 `ProtectedDirectoryBanner` guidance.
struct StorageDiskMapInspectorView: View {
    let storage: StorageWorkbenchStore
    let parentTotalBytes: Int64
    let onDrillDown: (DiskNode) -> Void
    let onRequestTrash: (DiskNode) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var didCopyPath = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let node = storage.focusedDiskNode {
                        nodeInspector(node)
                    } else {
                        emptyInspector
                    }
                }
                .padding(16)
            }
        }
        .onChange(of: storage.focusedDiskNodePath) { _, _ in
            didCopyPath = false
        }
    }

    private func nodeInspector(_ node: DiskNode) -> some View {
        let guidance = storage.protectionGuidance(for: node.path)
        let share = parentTotalBytes > 0 ? node.fraction(of: parentTotalBytes) : 1.0
        let badge: SemanticStatusPill = {
            if node.isUnreadable {
                return SemanticStatusPill(l10n.tr("无访问权限", "No Access"), systemImage: "lock.slash", tone: .danger)
            }
            if guidance.isProtected {
                return SemanticStatusPill(
                    guidance.kind == .whitelistedRule ? l10n.tr("白名单保护", "Whitelisted") : l10n.tr("受保护目录", "Protected"),
                    systemImage: "lock.fill",
                    tone: .caution
                )
            }
            return SemanticStatusPill(l10n.tr("可移至废纸篓", "Eligible"), systemImage: "checkmark.shield", tone: .healthy)
        }()

        return VStack(alignment: .leading, spacing: 12) {
            WorkbenchInspectorHeader(
                title: node.name,
                subtitle: PathFormatting.abbreviatingHome(node.path),
                subtitleHelp: node.path,
                badge: badge
            )

            if let readErr = node.readState.errorSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        node.isUnreadable ? l10n.tr("目录无法读取", "Directory Unreadable") : l10n.tr("部分子目录受限", "Partial Read"),
                        systemImage: node.isUnreadable ? "lock.slash" : "exclamationmark.triangle.fill"
                    )
                    .workbenchCaption(weight: .semibold, tint: node.isUnreadable ? theme.dangerInk : theme.warningInk)
                    Text(readErr)
                        .workbenchCaption(tint: theme.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    node.isUnreadable ? theme.dangerSoft : theme.warningSoft,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            }

            if guidance.isProtected {
                ProtectedDirectoryBanner(
                    directoryName: node.name,
                    reason: L10n.protectionReason(guidance, l10n.resolved),
                    drillInLabel: l10n.tr("进入子目录排查", "Drill Down into Folder"),
                    onDrillIn: (node.isDirectory && guidance.canDrillDown && !node.isUnreadable) ? { onDrillDown(node) } : nil,
                    onRevealInFinder: nil
                )
            }

            PrismBlock(padding: 12, cornerRadius: MeridianMetrics.blockRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    metaRow(l10n.tr("总计占用", "Total size"), value: node.isUnreadable ? "—" : ByteFormatting.format(node.sizeBytes), isNumeric: true)
                    metaRow(l10n.tr("当前占比", "Share"), value: node.isUnreadable ? "—" : String(format: "%.1f%%", share * 100), isNumeric: true)
                    metaRow(l10n.tr("包含项目", "Items"), value: node.isUnreadable ? "—" : ByteFormatting.formatCount(node.itemCount), isNumeric: true)
                    metaRow(l10n.tr("对象类型", "Type"), value: node.isDirectory ? l10n.tr("文件夹", "Folder") : l10n.tr("文件", "File"))
                }
            }

            VStack(spacing: 8) {
                if node.isDirectory && !guidance.isProtected && !node.isUnreadable && node.path != storage.currentAnalyzeNode?.path {
                    Button { onDrillDown(node) } label: {
                        Label(l10n.tr("进入子目录排查", "Drill Down into Folder"), systemImage: "folder.badge.magnifyingglass")
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: MeridianMetrics.controlRadius,
                            horizontalPadding: 10,
                            height: 31,
                            surface: .card
                        )
                    )
                }

                HStack(spacing: 8) {
                    secondaryButton(L10n.revealInFinder(l10n.resolved), icon: "folder") {
                        StoragePathActions.revealInFinder(node.path)
                    }
                    secondaryButton(
                        didCopyPath ? L10n.copied(l10n.resolved) : L10n.copyPath(l10n.resolved),
                        icon: didCopyPath ? "checkmark" : "doc.on.doc"
                    ) {
                        StoragePathActions.copyPath(node.path)
                        withAnimation(WorkbenchMotion.press(reduceMotion: effectiveReduceMotion)) {
                            didCopyPath = true
                        }
                        Task {
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            withAnimation(WorkbenchMotion.hover(entering: false, reduceMotion: effectiveReduceMotion)) {
                                didCopyPath = false
                            }
                        }
                    }
                }

                if !guidance.isProtected && !node.isUnreadable {
                    Button { onRequestTrash(node) } label: {
                        Label(l10n.tr("移至废纸篓…", "Move to Trash…"), systemImage: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 12, verticalPadding: 7.5))
                }
            }

            WorkbenchDiagnosticsDisclosure {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Path: \(node.path)")
                    Text("Bytes: \(ByteFormatting.formatCount(Int(clamping: node.sizeBytes))) B")
                    Text("Items: \(ByteFormatting.formatCount(node.itemCount))")
                    if let kind = guidance.kind {
                        Text("Guard: \(kind.rawValue)")
                    }
                }
                .workbenchDiagnosticCode()
            }
        }
    }

    private var emptyInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorkbenchInspectorHeader(
                title: l10n.tr("目录安全详情", "Folder Inspector"),
                subtitle: l10n.tr("点击太阳环扇区或右侧目录查看安全护栏与详情。", "Select a folder to inspect space usage and safety boundaries.")
            )
        }
    }

    private func metaRow(_ label: String, value: String, isNumeric: Bool = false) -> some View {
        HStack {
            Text(label).workbenchCaption()
            Spacer(minLength: 8)
            Text(value)
                .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                .monospacedDigit()
                .contentTransition(isNumeric ? .numericText() : .identity)
                .animation(
                    isNumeric ? WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion) : nil,
                    value: value
                )
        }
    }

    private func secondaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.2, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(
            PrismSecondaryButtonStyle(
                cornerRadius: 7,
                horizontalPadding: 6,
                height: 30,
                surface: .block
            )
        )
    }
}
