import SwiftUI
import MoleDesktopCore

/// Storage · Caches workspace implementing D2 progressive disclosure, 4-state transparency,
/// Cmd+F / Esc filter focus, dedicated Deep Clean progress state (`R3-07`), explicit `LoadState` matrix (`R3-19`),
/// WCAG >= 3:1 search outline (`R3-23`), inline Path Inspector, and Trash-First / Deep Clean isolation.
struct StorageCachesWorkspace: View {
    let storage: StorageWorkbenchStore
    let navigation: WorkbenchNavigationStore

    @FocusState private var isSearchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 0) {
            if storage.isExecutingDeepClean {
                deepCleanProgressView
            } else if storage.isScanningClean {
                scanningCachesView
            } else if case .failed = storage.cleanLoadState {
                emptyOrErrorStateView
            } else if let result = storage.cleanResult {
                if case .partial(let partialDetail) = storage.cleanLoadState {
                    HStack(spacing: 8) {
                        SemanticStatusPill("Partial Preview", systemImage: "exclamationmark.triangle.fill", tone: .caution)
                        Text(partialDetail)
                            .workbenchCaption(tint: WorkbenchPalette.ink)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        Button("Rescan") { storage.scanCleanDryRun() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(WorkbenchPalette.amberSoft)
                    HairlineDivider()
                }
                GeometryReader { proxy in
                    let showInlineInspector = navigation.effectiveInspectorPresented && proxy.size.width >= 660
                    let inspectorWidth = min(304, max(254, proxy.size.width * 0.32))
                    HStack(spacing: 0) {
                        cachesListPane(result: result).frame(maxWidth: .infinity, maxHeight: .infinity)
                        if showInlineInspector {
                            HairlineDivider(.vertical)
                            StoragePathInspectorView(
                                storage: storage,
                                onInspectInDiskMap: { path in
                                    let targetDir = directoryForDiskMapJump(path)
                                    navigation.apply(route: .storage(.diskMap))
                                    storage.startDiskAnalysis(path: targetDir)
                                }
                            )
                            .frame(width: inspectorWidth)
                        }
                    }
                }
                stagingBar
            } else {
                emptyOrErrorStateView
            }
        }
        .onChange(of: navigation.searchFocusTrigger) { _, _ in
            if navigation.selectedDomain == .storage && navigation.storageTab == .caches {
                isSearchFocused = true
            }
        }
    }

    private var scanningCachesView: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            Text("Scanning reclaimable caches…").workbenchSection()
            Text("Read-only preview. No files are modified during scanning.").workbenchCaption()
            if let lastLine = storage.cleanLogs.last, !lastLine.isEmpty {
                Text(lastLine).workbenchPath(lineLimit: 1).frame(maxWidth: 420)
            }
            Button("Cancel Scan") { storage.cancelCleanScan() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var deepCleanProgressView: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            SemanticStatusPill("Deep Clean In Progress", systemImage: "flame.fill", tone: .danger)
            Text("Running full automated cache & log cleanup…").workbenchSection()
            Text("Honoring Clean Protection Whitelist. Do not close MoleDesktop until finished or cancelled.")
                .workbenchCaption()
            if let lastLine = storage.cleanLogs.last, !lastLine.isEmpty {
                Text(lastLine).workbenchPath(lineLimit: 1).frame(maxWidth: 440)
            }
            Button("Cancel Deep Clean") { storage.cancelDeepClean() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyOrErrorStateView: some View {
        switch storage.cleanLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Cache Preview Scan Failed",
                message: message,
                actionTitle: "Retry Scan",
                action: { storage.scanCleanDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Cache Preview Cancelled",
                message: "No files were modified. Run a preview scan whenever you are ready to inspect reclaimable caches.",
                actionTitle: "Run Preview Scan",
                action: { storage.scanCleanDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: "No Reclaimable Caches Found",
                message: "Your user caches, logs, and developer caches are already clean.",
                actionTitle: "Rescan",
                action: { storage.scanCleanDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "sparkles",
                title: "Preview Reclaimable Caches",
                message: "Run a read-only preview scan to inspect user caches, logs, and developer caches. Nothing is modified until you review and confirm.",
                actionTitle: "Run Preview Scan",
                action: { storage.scanCleanDryRun() }
            )
        }
    }

    private func cachesListPane(result: CleanScanResult) -> some View {
        @Bindable var store = storage
        let visible = storage.visibleCategories
        let allExpanded = !visible.isEmpty && visible.allSatisfy { storage.expandedCategoryIDs.contains($0.id) }
        let searchShape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        let searchBorderColor = isSearchFocused ? WorkbenchPalette.accent : WorkbenchPalette.outline
        let searchBorderWidth: CGFloat = isSearchFocused ? 2 : (contrast == .increased ? 1.5 : 1)

        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    SemanticStatusPill("Read-Only Preview", systemImage: "checkmark.shield", tone: .healthy)
                    Text("Estimated reclaimable: \(ByteFormatting.format(result.potentialSpaceBytes)) · \(ByteFormatting.formatCount(result.totalItemCount)) items")
                        .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                        .lineLimit(1)
                    Spacer()
                    if let wlError = storage.cleanWhitelistOutcome.failureError {
                        SemanticStatusPill("Whitelist Unreadable", systemImage: "xmark.octagon.fill", tone: .danger)
                            .help(wlError.errorDescription ?? "Clean protection whitelist could not be read.")
                    }
                }

                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(WorkbenchPalette.muted)
                        TextField("Filter categories or paths…", text: $store.searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(WorkbenchPalette.ink)
                            .focused($isSearchFocused)
                            .onKeyPress(.escape) {
                                if !storage.searchQuery.isEmpty {
                                    storage.searchQuery = ""
                                }
                                isSearchFocused = false
                                return .handled
                            }
                        if !storage.searchQuery.isEmpty {
                            Button {
                                storage.searchQuery = ""
                                isSearchFocused = false
                            } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(WorkbenchPalette.muted)
                            }
                            .buttonStyle(.plain)
                            .help("Clear filter (Esc)")
                            .accessibilityLabel("Clear filter")
                        } else {
                            KeycapHint("⌘F")
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(WorkbenchPalette.canvas, in: searchShape)
                    .overlay(searchShape.strokeBorder(searchBorderColor, lineWidth: searchBorderWidth))

                    Toggle("Reclaimable only", isOn: $store.showReclaimableOnly)
                        .toggleStyle(WorkbenchCheckboxToggleStyle())
                        .font(.system(size: 12))
                        .foregroundStyle(WorkbenchPalette.secondary)
                        .fixedSize()

                    if storage.showSelectedOnly {
                        Button {
                            storage.clearAllCacheFilters()
                        } label: {
                            HStack(spacing: 4) {
                                Text("Selected only")
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.accentText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(WorkbenchPalette.accentSoft, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("Showing only selected paths — click to show all")
                    }

                    Button {
                        withAnimation(WorkbenchMotion.disclosure(opening: !allExpanded, reduceMotion: reduceMotion)) {
                            if allExpanded { storage.expandedCategoryIDs.removeAll() }
                            else { storage.expandedCategoryIDs = Set(visible.map(\.id)) }
                        }
                    } label: {
                        Text(allExpanded ? "Collapse All" : "Expand All")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(WorkbenchPalette.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(visible.isEmpty)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(WorkbenchPalette.surface)

            HairlineDivider()

            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if visible.isEmpty {
                            WorkbenchSurfaceCard(padding: 16, fill: WorkbenchPalette.surface) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(storage.isFilteringCaches ? "No matching categories or paths" : "No reclaimable items found").workbenchSection()
                                        Text(storage.isFilteringCaches
                                             ? "Clear your search query or disable Reclaimable only to inspect all items."
                                             : "Run Rescan to check for newly accumulated caches.")
                                            .workbenchCaption()
                                    }
                                    Spacer()
                                    if storage.isFilteringCaches {
                                        Button("Clear Filter") { storage.clearAllCacheFilters() }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                    }
                                }
                            }
                        } else {
                            WorkbenchSurfaceCard(padding: 0, fill: WorkbenchPalette.canvas) {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(visible.enumerated()), id: \.element.id) { idx, category in
                                        StorageCacheCategoryRow(
                                            category: category,
                                            storage: storage,
                                            onInspectInDiskMap: { path in
                                                let targetDir = directoryForDiskMapJump(path)
                                                navigation.apply(route: .storage(.diskMap))
                                                storage.startDiskAnalysis(path: targetDir)
                                            }
                                        )
                                        .id(category.id)
                                        if idx < visible.count - 1 {
                                            HairlineDivider()
                                        }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous))
                            }
                        }
                    }
                    .padding(14)
                }
                .background(WorkbenchPalette.canvas)
                .onChange(of: storage.showSelectedScrollToken) { _, _ in
                    let targetID = storage.focusedEntryPath ?? storage.focusedCategoryID
                    if let targetID {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                            scrollProxy.scrollTo(targetID, anchor: .top)
                        }
                    }
                }
            }
        }
        .onChange(of: storage.searchQuery) { _, newValue in
            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                storage.expandedCategoryIDs = Set(storage.visibleCategories.map(\.id))
            }
        }
    }

    private var stagingBar: some View {
        let count = storage.selectedEntries.count
        let sizeText = ByteFormatting.format(storage.selectedBytes)
        let isBusy = storage.isScanningClean || storage.isExecutingClean || storage.isExecutingDeepClean
        let hasWhitelistError = !storage.cleanWhitelistOutcome.isSafeToProceed

        return WorkbenchStagingBar(
            summaryText: count == 1 ? "1 exact path checked" : "\(count) exact paths checked",
            sizeText: sizeText,
            hiddenSelectedCount: storage.hiddenSelectedCount,
            onShowSelected: { storage.clearFiltersToShowSelected() },
            primaryTitle: count > 0 ? "Move Selected to Trash (\(sizeText))" : "Move Selected to Trash",
            commitTone: .safeTrash,
            canCommit: count > 0 && !isBusy && !storage.isCleanPreviewStaleAfterFailure,
            onCommit: { storage.requestTrashConfirmation() }
        ) {
            Menu {
                Button("Rescan Preview") { storage.scanCleanDryRun() }
                if hasWhitelistError {
                    Button("Reload Protection Whitelist") { storage.reloadCleanProtectionRules() }
                }
                Divider()
                Button("Deep Clean…", role: .destructive) {
                    storage.reloadCleanProtectionRules()
                    storage.isDeepCleanConfirmationPresented = true
                }
            } label: {
                Text("More")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WorkbenchPalette.secondary)
            }
            .menuStyle(.borderlessButton)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
            .fixedSize()
            .disabled(isBusy)
        }
    }

    private func directoryForDiskMapJump(_ path: String) -> String {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            return path
        }
        return URL(fileURLWithPath: path).deletingLastPathComponent().path
    }
}
