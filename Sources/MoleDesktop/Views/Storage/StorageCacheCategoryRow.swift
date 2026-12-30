import SwiftUI
import MoleDesktopCore

/// D2 progressive-disclosure inset-grouped category row with:
/// - Filter-scoped 3-state parent checkbox (`R3-12`: toggles only currently visible unprotected paths when filtered)
/// - Unified system + whitelist protection model (`R3-11`)
/// - `Show Selected` full-expansion override (`storage.forceExpandAllEntries`)
/// - Keyboard disclosure & Space toggling (`R3-22`)
struct StorageCacheCategoryRow: View {
    let category: CleanCategory
    let storage: StorageWorkbenchStore
    let onInspectInDiskMap: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showAllEntries = false
    @FocusState private var isHeaderFocused: Bool
    @FocusState private var focusedFilePath: String?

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
            let pathsPart = "\(category.selectedFileCount)/\(category.files.count) paths checked"
            return totalItemCount > 0
                ? "\(pathsPart) · \(ByteFormatting.pluralized(totalItemCount, singular: "item"))"
                : pathsPart
        }
        return ByteFormatting.pluralized(category.summaryItems.count, singular: "summary item")
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            if isExpanded {
                HairlineDivider()
                expandedContent
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            if hasFiles {
                triStateCheckbox
            } else {
                Image(systemName: category.hasCleanableContent ? "circle.dashed" : "checkmark.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(category.hasCleanableContent ? WorkbenchPalette.accent : WorkbenchPalette.muted)
                    .frame(width: 16, height: 16)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(category.name).workbenchBody(weight: .semibold).lineLimit(1)
                Text(subtitleText).workbenchCaption()
            }

            Spacer(minLength: 8)

            if category.displayEstimatedBytes > 0 {
                Text(ByteFormatting.format(category.displayEstimatedBytes)).workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
            } else {
                Text("Clean").workbenchCaption()
            }

            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WorkbenchPalette.muted)
                .frame(width: 20, height: 20)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
        .background(isExpanded ? WorkbenchPalette.surface : (isCategoryFocused ? WorkbenchPalette.selection.opacity(0.45) : WorkbenchPalette.canvas))
        .contentShape(Rectangle())
        .focusable()
        .focused($isHeaderFocused)
        .onChange(of: isHeaderFocused) { _, focused in
            if focused {
                storage.focusedCategoryID = category.id
            }
        }
        .onKeyPress(.rightArrow) {
            if !isExpanded {
                withAnimation(WorkbenchMotion.disclosure(opening: true, reduceMotion: reduceMotion)) {
                    storage.toggleCategoryExpanded(category.id)
                }
            }
            return .handled
        }
        .onKeyPress(.leftArrow) {
            if isExpanded {
                withAnimation(WorkbenchMotion.disclosure(opening: false, reduceMotion: reduceMotion)) {
                    storage.toggleCategoryExpanded(category.id)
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
            withAnimation(WorkbenchMotion.disclosure(opening: !isExpanded, reduceMotion: reduceMotion)) {
                storage.toggleCategoryExpanded(category.id)
                storage.focusedCategoryID = category.id
                if storage.expandedCategoryIDs.contains(category.id) {
                    storage.focusedEntryPath = category.files.first?.path
                }
            }
        }
    }

    private func toggleCategoryVisibleSelection() {
        let visiblePaths: Set<String>? = storage.isFilteringCaches ? Set(category.files.map(\.path)) : nil
        storage.toggleCleanCategory(category.id, selected: selectionState != .all, visiblePaths: visiblePaths)
        storage.focusedCategoryID = category.id
    }

    private var triStateCheckbox: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        let disabled = selectableFiles.isEmpty
        return Button {
            toggleCategoryVisibleSelection()
        } label: {
            ZStack {
                shape
                    .fill(disabled ? WorkbenchPalette.inset : (selectionState == .none ? WorkbenchPalette.canvas : WorkbenchPalette.accent))
                    .frame(width: 14, height: 14)
                if disabled {
                    Image(systemName: "lock.fill").font(.system(size: 8.5, weight: .bold)).foregroundStyle(WorkbenchPalette.amber)
                } else if selectionState == .all {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(WorkbenchPalette.onAction)
                } else if selectionState == .mixed {
                    Image(systemName: "minus").font(.system(size: 9, weight: .bold)).foregroundStyle(WorkbenchPalette.onAction)
                } else {
                    shape.strokeBorder(WorkbenchPalette.outline, lineWidth: 1.5).frame(width: 14, height: 14)
                }
            }
            .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(storage.isFilteringCaches
              ? "Toggle visible matching paths in \(category.name)"
              : (selectionState == .all ? "Deselect all in \(category.name)" : "Select all in \(category.name)"))
        .accessibilityLabel(selectionState == .all ? "Deselect \(category.name)" : "Select \(category.name)")
        .accessibilityValue(selectionState == .all ? "Checked" : (selectionState == .mixed ? "Partially checked" : "Unchecked"))
    }

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !hasFiles && !category.summaryItems.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(category.summaryItems) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.kind == .cleanable ? "sparkles" : (item.kind == .informational ? "info.circle" : "checkmark"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.kind == .cleanable ? WorkbenchPalette.accent : WorkbenchPalette.muted)
                            Text(item.title).workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                            Spacer()
                            Text(item.detail).workbenchCaption()
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(WorkbenchPalette.canvas)
            }

            if hasFiles {
                // R3-12: Bypass the 60-item cap while filtering or showing selected so parent checkbox scope
                // matches 100% of disclosed paths with zero hidden modifications.
                let effectiveShowAll = showAllEntries || storage.forceExpandAllEntries || storage.isFilteringCaches
                let limit = effectiveShowAll ? category.files.count : 60
                let shown = Array(category.files.prefix(limit))
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { idx, file in
                        fileRow(file)
                            .id(file.path)
                        if idx < shown.count - 1 { HairlineDivider().padding(.leading, 40) }
                    }
                    if category.files.count > limit {
                        HairlineDivider()
                        HStack {
                            Text("Showing \(ByteFormatting.formatCount(limit)) of \(ByteFormatting.formatCount(category.files.count)) exact paths").workbenchCaption()
                            Spacer()
                            Button("Show All \(ByteFormatting.formatCount(category.files.count))") { showAllEntries = true }
                                .buttonStyle(.plain)
                                .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.accentText)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                    }
                }
            }
        }
    }

    private func fileRow(_ file: CleanFileEntry) -> some View {
        let isFocused = storage.focusedEntryPath == file.path
        let guidance = storage.protectionGuidance(for: file.path)
        let isProtected = guidance.isProtected
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)

        return HStack(spacing: 9) {
            Button {
                guard !isProtected else { return }
                storage.toggleCleanFile(categoryID: category.id, fileID: file.id)
            } label: {
                if isProtected {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.amber)
                        .frame(width: 18, height: 18)
                } else {
                    ZStack {
                        shape
                            .fill(file.isSelected ? WorkbenchPalette.accent : WorkbenchPalette.canvas)
                            .frame(width: 14, height: 14)
                        if file.isSelected {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(WorkbenchPalette.onAction)
                        } else {
                            shape.strokeBorder(WorkbenchPalette.outline, lineWidth: 1.5).frame(width: 14, height: 14)
                        }
                    }
                    .frame(width: 18, height: 18)
                }
            }
            .buttonStyle(.plain)
            .disabled(isProtected)
            .help(isProtected ? guidance.reason : "Toggle selection for Trash")
            .accessibilityLabel(isProtected ? "\(file.fileName) protected" : "Select \(file.fileName)")
            .accessibilityValue(isProtected ? "Protected" : (file.isSelected ? "Checked" : "Unchecked"))

            VStack(alignment: .leading, spacing: 1) {
                Text(file.fileName).workbenchBody(weight: .medium).lineLimit(1)
                Text(file.path).workbenchPath(lineLimit: 1)
            }
            Spacer(minLength: 8)
            Text(ByteFormatting.format(file.sizeBytes))
                .workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, 26)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .frame(minHeight: WorkbenchMetrics.rowCompact)
        .background(isFocused ? WorkbenchPalette.selection : WorkbenchPalette.canvas)
        .contentShape(Rectangle())
        .focusable()
        .focused($focusedFilePath, equals: file.path)
        .onChange(of: focusedFilePath) { _, newPath in
            if newPath == file.path {
                storage.focusedCategoryID = category.id
                storage.focusedEntryPath = file.path
            }
        }
        .onKeyPress(.space) {
            guard !isProtected else { return .ignored }
            storage.toggleCleanFile(categoryID: category.id, fileID: file.id)
            return .handled
        }
        .onTapGesture {
            storage.focusedCategoryID = category.id
            storage.focusedEntryPath = file.path
        }
        .contextMenu {
            Button("Reveal in Finder") { StoragePathActions.revealInFinder(file.path) }
            Button("Copy Path") { StoragePathActions.copyPath(file.path) }
            Button("Inspect in Disk Map") { onInspectInDiskMap(file.path) }
            if !isProtected {
                Divider()
                Button("Add to Clean Protection Whitelist") { storage.addPathToCleanWhitelist(file.path) }
            }
        }
    }
}
