import SwiftUI
import MoleDesktopCore

/// D2 progressive-disclosure inset-grouped category row upgraded to Meridian × Prism dynamic surfaces.
struct StorageCacheCategoryRow: View {
    let category: CleanCategory
    let categoryColor: Color
    let storage: StorageWorkbenchStore
    let onInspectInDiskMap: (String) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var showAllEntries = false
    @FocusState private var isHeaderFocused: Bool
    @FocusState private var focusedFilePath: String?

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }
    private var isExpanded: Bool { storage.expandedCategoryIDs.contains(category.id) }
    private var isCategoryFocused: Bool { storage.focusedCategoryID == category.id }
    private var hasFiles: Bool { !category.files.isEmpty }
    private var totalItemCount: Int { category.summaryItems.reduce(0) { $0 + ($1.itemCount ?? 0) } }

    private var selectableFiles: [CleanFileEntry] {
        category.files.filter { !storage.protectionGuidance(for: $0.path).isProtected }
    }

    private var selectedSelectableCount: Int {
        selectableFiles.filter(\.isSelected).count
    }

    private enum SelectionTriState { case none, mixed, all }
    private var selectionState: SelectionTriState {
        guard !selectableFiles.isEmpty, selectedSelectableCount > 0 else { return .none }
        return selectedSelectableCount == selectableFiles.count ? .all : .mixed
    }

    private var subtitleText: String {
        if hasFiles {
            let pathsPart = l10n.tr(
                "已选 \(category.selectedFileCount)/\(category.files.count) 条路径",
                "\(category.selectedFileCount)/\(category.files.count) paths checked"
            )
            return totalItemCount > 0
                ? "\(pathsPart) · \(l10n.count(totalItemCount, zhUnit: "项", enSingular: "item"))"
                : pathsPart
        }
        return l10n.count(category.summaryItems.count, zhUnit: "项摘要", enSingular: "summary item")
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            if isExpanded {
                HairlineDivider()
                expandedContent
                    .transition(
                        effectiveReduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top))
                    )
            }
        }
        .clipped()
        .animation(
            WorkbenchMotion.disclosure(opening: isExpanded, reduceMotion: effectiveReduceMotion),
            value: isExpanded
        )
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            if hasFiles {
                triStateCheckbox
            } else {
                Image(systemName: category.hasCleanableContent ? "circle.dashed" : "checkmark.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(category.hasCleanableContent ? theme.primaryInk : theme.inkTertiary)
                    .frame(width: 16, height: 16)
            }

            Circle()
                .fill(categoryColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(localizedCategoryName(category.name))
                    .workbenchBody(weight: .semibold)
                    .lineLimit(1)
                Text(subtitleText)
                    .workbenchCaption()
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .frame(height: 15, alignment: .leading)
            }

            Spacer(minLength: 8)

            Group {
                if category.displayEstimatedBytes > 0 {
                    Text(ByteFormatting.format(category.displayEstimatedBytes))
                        .workbenchMonoMetric(.compact, tint: theme.inkPrimary)
                        .contentTransition(.numericText())
                } else {
                    Text(l10n.tr("已洁净", "Clean")).workbenchCaption()
                }
            }
            .frame(minWidth: 74, alignment: .trailing)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isExpanded ? theme.inkSecondary : theme.inkTertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .animation(
                    WorkbenchMotion.disclosure(opening: isExpanded, reduceMotion: effectiveReduceMotion),
                    value: isExpanded
                )
                .frame(width: 20, height: 20)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .prismHoverRow(
            isSelected: isCategoryFocused && storage.focusedEntryPath == nil,
            cornerRadius: 0,
            baseFill: isExpanded ? theme.block.opacity(0.65) : theme.card
        )
        .focusable()
        .focusEffectDisabled()
        .focused($isHeaderFocused)
        .onChange(of: isHeaderFocused) { _, focused in
            if focused { storage.focusedCategoryID = category.id }
        }
        .onKeyPress(.rightArrow) {
            if !isExpanded {
                withAnimation(WorkbenchMotion.disclosure(opening: true, reduceMotion: effectiveReduceMotion)) {
                    storage.toggleCategoryExpanded(category.id)
                    storage.focusedCategoryID = category.id
                    storage.focusedEntryPath = category.files.first?.path
                }
            }
            return .handled
        }
        .onKeyPress(.leftArrow) {
            if isExpanded {
                withAnimation(WorkbenchMotion.disclosure(opening: false, reduceMotion: effectiveReduceMotion)) {
                    storage.toggleCategoryExpanded(category.id)
                    storage.focusedCategoryID = category.id
                    storage.focusedEntryPath = nil
                }
            }
            return .handled
        }
        .onKeyPress(.space) {
            guard !selectableFiles.isEmpty else { return .ignored }
            toggleCategoryVisibleSelection()
            return .handled
        }
        .onTapGesture {
            isHeaderFocused = true
            withAnimation(WorkbenchMotion.disclosure(opening: !isExpanded, reduceMotion: effectiveReduceMotion)) {
                storage.toggleCategoryExpanded(category.id)
                storage.focusedCategoryID = category.id
                if storage.expandedCategoryIDs.contains(category.id), let firstPath = category.files.first?.path {
                    storage.focusedEntryPath = firstPath
                } else {
                    storage.focusedEntryPath = nil
                }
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

    private func toggleCategoryVisibleSelection() {
        let visiblePaths: Set<String>? = storage.isFilteringCaches ? Set(category.files.map(\.path)) : nil
        withAnimation(WorkbenchMotion.press(reduceMotion: effectiveReduceMotion)) {
            storage.toggleCleanCategory(category.id, selected: selectionState != .all, visiblePaths: visiblePaths)
        }
        storage.focusedCategoryID = category.id
    }

    private var triStateCheckbox: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        let disabled = selectableFiles.isEmpty
        return Button {
            toggleCategoryVisibleSelection()
        } label: {
            ZStack {
                shape
                    .fill(disabled ? theme.inset : (selectionState == .none ? theme.card : theme.primaryFill))
                    .frame(width: 15, height: 15)
                if disabled {
                    Image(systemName: "lock.fill").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.warningInk)
                } else if selectionState == .all {
                    Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.onPrimaryFill)
                } else if selectionState == .mixed {
                    Image(systemName: "minus").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.onPrimaryFill)
                } else {
                    shape.strokeBorder(theme.controlBorder, lineWidth: 1.4).frame(width: 15, height: 15)
                }
            }
            .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !hasFiles && !category.summaryItems.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(category.summaryItems) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.kind == .cleanable ? "sparkles" : (item.kind == .informational ? "info.circle" : "checkmark"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.kind == .cleanable ? theme.primaryInk : theme.inkTertiary)
                            Text(item.title).workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                            Spacer()
                            Text(item.detail).workbenchCaption()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(theme.card)
            }

            if hasFiles {
                let effectiveShowAll = showAllEntries || storage.forceExpandAllEntries || storage.isFilteringCaches
                let limit = effectiveShowAll ? category.files.count : 60
                let shown = Array(category.files.prefix(limit))
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { idx, file in
                        CacheFileEntryRow(
                            file: file,
                            isFocused: storage.focusedEntryPath == file.path,
                            guidance: storage.protectionGuidance(for: file.path),
                            onToggleSelect: {
                                focusedFilePath = file.path
                                storage.toggleCleanFile(categoryID: category.id, fileID: file.id)
                            },
                            onFocus: {
                                focusedFilePath = file.path
                                storage.focusedCategoryID = category.id
                                storage.focusedEntryPath = file.path
                            },
                            onInspectInDiskMap: {
                                onInspectInDiskMap(file.path)
                            },
                            onAddToWhitelist: {
                                storage.addPathToCleanWhitelist(file.path)
                            }
                        )
                        .id(file.path)
                        .focused($focusedFilePath, equals: file.path)
                        .onChange(of: focusedFilePath) { _, newPath in
                            if newPath == file.path {
                                storage.focusedCategoryID = category.id
                                storage.focusedEntryPath = file.path
                            }
                        }
                        if idx < shown.count - 1 {
                            HairlineDivider().padding(.leading, 44)
                        }
                    }
                    if category.files.count > limit {
                        HairlineDivider()
                        HStack {
                            Text(
                                l10n.tr(
                                    "当前展示 \(ByteFormatting.formatCount(limit)) / \(ByteFormatting.formatCount(category.files.count)) 条路径",
                                    "Showing \(ByteFormatting.formatCount(limit)) of \(ByteFormatting.formatCount(category.files.count)) paths"
                                )
                            )
                            .workbenchCaption()
                            Spacer()
                            Button {
                                withAnimation(WorkbenchMotion.disclosure(opening: true, reduceMotion: effectiveReduceMotion)) {
                                    showAllEntries = true
                                }
                            } label: {
                                Text(l10n.tr("展开全部 \(ByteFormatting.formatCount(category.files.count)) 条", "Show All \(ByteFormatting.formatCount(category.files.count))"))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 9, verticalPadding: 3.5))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
    }
}

/// Isolated cache file row with `.prismHoverRow` and a stable trailing Reveal-in-Finder action slot
/// that fades in cleanly on hover/selection without shifting neighboring text or size columns.
private struct CacheFileEntryRow: View {
    let file: CleanFileEntry
    let isFocused: Bool
    let guidance: ProtectedPathGuidance
    let onToggleSelect: () -> Void
    let onFocus: () -> Void
    let onInspectInDiskMap: () -> Void
    let onAddToWhitelist: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }
    private var isProtected: Bool { guidance.isProtected }

    var body: some View {
        let showTrailingAction = (isHovered || isFocused) && !isOffscreenCapture

        return HStack(spacing: 9) {
            if isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.warningInk)
                    .frame(width: 18, height: 18)
                    .help(L10n.protectionReason(guidance, l10n.resolved))
            } else {
                Toggle("", isOn: Binding(get: { file.isSelected }, set: { _ in onToggleSelect() }))
                    .labelsHidden()
                    .toggleStyle(WorkbenchCheckboxToggleStyle())
                    .help(l10n.tr("勾选移至废纸篓", "Toggle selection for Trash"))
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(file.fileName).workbenchBody(weight: .medium).lineLimit(1)
                Text(PathFormatting.abbreviatingHome(file.path))
                    .workbenchPath(lineLimit: 1)
                    .help(file.path)
            }

            Spacer(minLength: 8)

            Text(ByteFormatting.format(file.sizeBytes))
                .workbenchMonoMetric(.compact, tint: theme.inkPrimary)
                .fixedSize()

            // Stable trailing action slot (never shifts text/size layout)
            Button {
                StoragePathActions.revealInFinder(file.path)
            } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(PrismIconButtonStyle(size: 24, cornerRadius: 6))
            .opacity(showTrailingAction ? 1 : 0)
            .allowsHitTesting(showTrailingAction)
            .animation(WorkbenchMotion.hover(entering: showTrailingAction, reduceMotion: effectiveReduceMotion), value: showTrailingAction)
            .help(L10n.revealInFinder(l10n.resolved))
            .frame(width: 24, height: 24)
        }
        .padding(.leading, 30)
        .padding(.trailing, 12)
        .padding(.vertical, 6.5)
        .frame(minHeight: 36)
        .prismHoverRow(
            isSelected: isFocused,
            isChecked: file.isSelected && !isProtected,
            cornerRadius: 0,
            baseFill: theme.card,
            onHoverChanged: { entering in
                isHovered = entering
            }
        )
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            guard !isProtected else { return .ignored }
            onToggleSelect()
            return .handled
        }
        .onTapGesture {
            onFocus()
        }
        .contextMenu {
            Button(L10n.revealInFinder(l10n.resolved)) { StoragePathActions.revealInFinder(file.path) }
            Button(L10n.copyPath(l10n.resolved)) { StoragePathActions.copyPath(file.path) }
            Button(l10n.tr("在磁盘图谱中查看", "Inspect in Disk Map")) { onInspectInDiskMap() }
            if !isProtected {
                Divider()
                Button(l10n.tr("加入清理白名单", "Add to Clean Whitelist")) { onAddToWhitelist() }
            }
        }
    }
}
