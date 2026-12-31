import SwiftUI
import MoleDesktopCore

/// Right-hand collapsible Path Safety Inspector (`⌘⌥I`) upgraded to Meridian × Prism cards and full `L10n`.
struct StoragePathInspectorView: View {
    let storage: StorageWorkbenchStore
    var onInspectInDiskMap: ((String) -> Void)? = nil

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var didCopyPath = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var focusedCategory: CleanCategory? {
        guard let id = storage.focusedCategoryID else { return storage.visibleCategories.first }
        return storage.cleanResult?.categories.first(where: { $0.id == id })
    }

    private var focusedFile: CleanFileEntry? {
        guard let path = storage.focusedEntryPath else { return nil }
        return storage.cleanResult?.categories.lazy.flatMap(\.files).first(where: { $0.path == path })
    }

    var body: some View {
        PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let file = focusedFile {
                        fileInspector(file)
                    } else if let category = focusedCategory {
                        categoryInspector(category)
                    } else {
                        emptyInspector
                    }
                }
                .padding(16)
            }
        }
    }

    private func fileInspector(_ file: CleanFileEntry) -> some View {
        let guidance = storage.protectionGuidance(for: file.path)
        let isWhitelisted = guidance.kind == .whitelistedRule
        let badge: SemanticStatusPill = guidance.isProtected
            ? SemanticStatusPill(
                isWhitelisted ? l10n.tr("白名单保护", "Whitelisted") : l10n.tr("系统保护", "Protected"),
                systemImage: "lock.fill",
                tone: .caution
            )
            : SemanticStatusPill(
                l10n.tr("可安全清理", "Safe Trash"),
                systemImage: "checkmark.shield.fill",
                tone: .healthy
            )

        return VStack(alignment: .leading, spacing: 12) {
            WorkbenchInspectorHeader(
                title: file.fileName,
                subtitle: PathFormatting.abbreviatedParentDirectory(file.path),
                subtitleHelp: file.path,
                badge: badge
            )

            if guidance.isProtected {
                ProtectedDirectoryBanner(
                    directoryName: file.fileName,
                    reason: L10n.protectionReason(guidance, l10n.resolved),
                    drillInLabel: l10n.tr("在磁盘图谱中查看", "Inspect in Disk Map"),
                    onDrillIn: onInspectInDiskMap.map { jump in { jump(file.path) } },
                    onRevealInFinder: { StoragePathActions.revealInFinder(file.path) }
                )
            }

            PrismBlock(padding: 12, cornerRadius: MeridianMetrics.blockRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    metaRow(l10n.tr("所属分类", "Category"), value: localizedCategoryName(file.category), maxLines: 2)
                    metaRow(l10n.tr("占用体积", "Size"), value: ByteFormatting.format(file.sizeBytes), isNumeric: true)
                    metaRow(
                        l10n.tr("勾选状态", "Selection"),
                        value: guidance.isProtected
                            ? l10n.tr("已锁定保护", "Locked · Protected")
                            : (file.isSelected ? l10n.tr("已勾选移至废纸篓", "Checked for Trash") : l10n.tr("未勾选", "Not checked"))
                    )
                    metaRow(l10n.tr("安全策略", "Safety"), value: safetyDescription(for: guidance))
                }
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    actionButton(L10n.revealInFinder(l10n.resolved), icon: "folder") {
                        StoragePathActions.revealInFinder(file.path)
                    }
                    actionButton(
                        didCopyPath ? L10n.copied(l10n.resolved) : L10n.copyPath(l10n.resolved),
                        icon: didCopyPath ? "checkmark" : "doc.on.doc"
                    ) {
                        StoragePathActions.copyPath(file.path)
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

                if !guidance.isProtected {
                    Button { storage.addPathToCleanWhitelist(file.path) } label: {
                        Label(l10n.tr("加入清理白名单", "Add to Clean Whitelist"), systemImage: "shield.lefthalf.filled")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 12, verticalPadding: 7.5))
                }
            }

            WorkbenchDiagnosticsDisclosure {
                diagnosticsBlock(extraPath: file.path, bytes: file.sizeBytes)
            }
        }
    }

    private func localizedCategoryName(_ raw: String) -> String {
        guard l10n.isChinese else { return raw }
        switch raw {
        case "Xcode DerivedData & Simulators": return "Xcode 构建缓存与模拟器"
        case "User Application Caches": return "用户应用缓存"
        case "Browser & WebKit Caches": return "浏览器与 WebKit 缓存"
        case "Homebrew & Dev Tool Caches": return "Homebrew 与开发工具缓存"
        case "Trash & Old Installers (.dmg/.pkg)": return "旧安装包与磁盘映像 (.dmg/.pkg)"
        case "System Logs & Crash Reports": return "系统日志与崩溃报告"
        default: return raw
        }
    }

    private func safetyDescription(for guidance: ProtectedPathGuidance) -> String {
        guard guidance.isProtected else {
            return l10n.tr("可逆移至废纸篓 · inode 指纹就绪", "Reversible Trash · Inode Ready")
        }
        switch guidance.kind {
        case .whitelistedRule: return l10n.tr("已受白名单保护", "Protected by Whitelist")
        case .alreadyInTrash: return l10n.tr("已位于废纸篓", "Already in Trash")
        default: return l10n.tr("受 macOS 系统保护", "Protected by macOS")
        }
    }

    private func categoryInspector(_ category: CleanCategory) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkbenchInspectorHeader(
                title: category.name,
                subtitle: category.files.isEmpty
                    ? l10n.count(category.summaryItems.count, zhUnit: "项摘要", enSingular: "summary item")
                    : l10n.tr("已选 \(category.selectedFileCount) / \(category.files.count) 条路径", "\(category.selectedFileCount) of \(category.files.count) paths checked")
            )

            PrismBlock(padding: 12, cornerRadius: MeridianMetrics.blockRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    metaRow(l10n.tr("预计体积", "Estimated"), value: ByteFormatting.format(category.displayEstimatedBytes), isNumeric: true)
                    metaRow(l10n.tr("路径数量", "Exact paths"), value: ByteFormatting.formatCount(category.files.count), isNumeric: true)
                    metaRow(l10n.tr("已勾选", "Checked"), value: "\(category.selectedFileCount) (\(ByteFormatting.format(category.selectedFileBytes)))", isNumeric: true)
                }
            }

            Text(l10n.tr("点击左侧任意子路径可核查其完整路径、物理安全边界或一键加入保护白名单。", "Click any file row to inspect its exact path, safety boundary, and whitelist controls."))
                .workbenchCaption()

            WorkbenchDiagnosticsDisclosure {
                diagnosticsBlock(extraPath: nil, bytes: category.displayEstimatedBytes)
            }
        }
    }

    private var emptyInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorkbenchInspectorHeader(
                title: l10n.tr("路径安全详情", "Path Safety Inspector"),
                subtitle: l10n.tr("选择左侧任意类别或路径即可在此核验。", "Select a category or path to inspect before moving to Trash.")
            )
            Text(l10n.tr("点击聚焦行仅更新右侧详情，不会改变您已勾选的清理集合。", "Focusing a row updates this inspector without changing your checked Trash selection."))
                .workbenchCaption()
        }
    }

    private func diagnosticsBlock(extraPath: String?, bytes: Int64) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let extraPath {
                Text("Path: \(extraPath)")
                Text("Bytes: \(ByteFormatting.formatCount(Int(clamping: bytes))) B")
            }
            if !storage.cleanLogs.isEmpty {
                ScrollView {
                    Text(storage.cleanLogs.suffix(40).joined(separator: "\n"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                .padding(8)
                .background(theme.inset, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else {
                Text(l10n.tr("暂无扫描诊断输出。", "No scan diagnostics recorded yet."))
            }
        }
        .workbenchDiagnosticCode()
    }

    private func metaRow(_ label: String, value: String, maxLines: Int = 1, isNumeric: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .workbenchCaption()
                .frame(width: 64, alignment: .leading)
            Spacer(minLength: 4)
            Text(value)
                .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                .monospacedDigit()
                .contentTransition(isNumeric ? .numericText() : .identity)
                .lineLimit(maxLines)
                .truncationMode(.tail)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: maxLines > 1)
                .help(value)
                .animation(
                    isNumeric ? WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion) : nil,
                    value: value
                )
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(
            PrismSecondaryButtonStyle(
                cornerRadius: 7,
                horizontalPadding: 8,
                height: 30,
                surface: .block
            )
        )
    }
}
