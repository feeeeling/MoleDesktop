import Foundation
import Observation
import MoleDesktopCore

/// Owns Storage domain state: Caches (D2 progressive disclosure + 4-state selection),
/// Installers, Build Artifacts (`loadProjectScanRoots`), Disk Map (`ProtectedPathGuidance` + `DiskNodeReadState`),
/// immutable `CleanExecutionPlan` freezing, cancellable task handles, and persistent multi-reason receipts.
@Observable
@MainActor
final class StorageWorkbenchStore {
    // MARK: - Caches & Deep Clean 4-State Model
    var cleanResult: CleanScanResult?
    var cleanLoadState: WorkbenchLoadState = .idle
    var cleanLogs: [String] = []
    var isScanningClean = false
    var isExecutingClean = false
    var isExecutingDeepClean = false
    var isCancellingExecution = false
    var trashProgressCompleted: Int = 0
    var trashProgressTotal: Int = 0
    var focusedCategoryID: String?
    var focusedEntryPath: String?
    var expandedCategoryIDs: Set<String> = []
    var selectedEntryPaths: Set<String> = []
    var searchQuery: String = ""
    var showReclaimableOnly: Bool = false
    /// Strict "Show Selected" view mode that hides all unselected paths (`R3-12`).
    var showSelectedOnly: Bool = false
    /// Monotonic trigger incremented on each `Show Selected` click so scrolling re-fires every time (`R3-12`).
    var showSelectedScrollToken: Int = 0
    /// Set by `Show Selected` so all selected entries bypass the default 60-item cap (`R3-12`).
    var forceExpandAllEntries: Bool = false

    // MARK: - Protection Rules & Immutable Execution Plan (`R3-02`, `R3-03`, `R3-04`, `R3-11`)
    var cleanWhitelistPatterns: [String] = []
    var cleanWhitelistOutcome: WhitelistLoadOutcome = .unconfigured(filePath: "")
    var preCommitReport: PreCommitValidationReport?
    var pendingTrashPlan: CleanExecutionPlan?
    var isTrashConfirmationPresented = false
    var isDeepCleanConfirmationPresented = false
    var lastTrashPlanID: UUID?
    var lastTrashPlanSource: CleanPlanSource?
    var lastTrashOutcomes: [SafeTrashOutcome] = []
    var lastTrashReport: TrashBatchExecutionReport?
    var lastTrashWasCancelled: Bool = false
    var lastTrashUnprocessedPaths: [String] = []
    /// Execution receipt banner (persists across automatic post-commit rescans, `R3-08`).
    var feedbackBanner: WorkbenchFeedbackBanner?
    /// True when `feedbackBanner` mirrors `lastTrashReport` so `CleanView` avoids rendering duplicate banners.
    var isFeedbackBannerMirroredByReceipt: Bool = false
    /// Independent scan warning/error banner so rescan failures never overwrite execution receipts (`R3-08`).
    var scanWarningBanner: WorkbenchFeedbackBanner?
    /// Invalidates stale previews after scan failures so outdated results can never be committed (`R3-06`).
    var isCleanPreviewStaleAfterFailure: Bool = false
    var isInstallersPreviewStaleAfterFailure: Bool = false
    var isPurgePreviewStaleAfterFailure: Bool = false

    // MARK: - Installers & Build Artifacts
    var installers: [InstallerEntry] = []
    var installersLoadState: WorkbenchLoadState = .idle
    var isScanningInstallers = false
    var purgeArtifacts: [PurgeArtifactEntry] = []
    var purgeLoadState: WorkbenchLoadState = .idle
    var purgeCLIOutput: String = ""
    var isScanningPurge = false
    var projectScanRoots: [ProjectScanRoot] = []

    // MARK: - Disk Map (Analyze) (`R3-17`)
    var analyzeRootPath: String = NSHomeDirectory()
    var pendingAnalyzeRootPath: String?
    var analyzeRootNode: DiskNode?
    var analyzeBreadcrumbs: [DiskNode] = []
    var focusedDiskNodePath: String?
    var diskMapLoadState: WorkbenchLoadState = .idle
    var isAnalyzing = false
    var analyzeProgress = DiskScanProgress()
    /// Disk Map execution receipt banner (persists across automatic post-Trash rescans, `R3-08`).
    var analyzeFeedback: WorkbenchFeedbackBanner?
    /// Independent Disk Map rescan warning/error banner so auto-rescans never overwrite `analyzeFeedback` (`R3-08`).
    var analyzeScanWarning: WorkbenchFeedbackBanner?

    @ObservationIgnored let cleanService: CleanService
    @ObservationIgnored let diskAnalyzer: DiskAnalyzerService
    @ObservationIgnored let whitelistService: WhitelistService
    @ObservationIgnored var cleanScanTask: Task<Void, Never>?
    @ObservationIgnored var cleanExecutionTask: Task<Void, Never>?
    @ObservationIgnored var cleanWorkerTask: Task<(TrashBatchExecutionReport, Bool, [String]), Never>?
    @ObservationIgnored var deepCleanTask: Task<Void, Never>?
    @ObservationIgnored var installersScanTask: Task<Void, Never>?
    @ObservationIgnored var purgeScanTask: Task<Void, Never>?
    @ObservationIgnored var analyzeTask: Task<Void, Never>?
    @ObservationIgnored var cleanGeneration: UInt64 = 0
    @ObservationIgnored var analyzeGeneration: UInt64 = 0
    @ObservationIgnored var onWhitelistMutated: (() -> Void)?
    @ObservationIgnored var onEnvironmentShouldRefresh: (() -> Void)?
    @ObservationIgnored var languageProvider: @MainActor () -> ResolvedLanguage

    var currentLanguage: ResolvedLanguage {
        languageProvider()
    }

    init(
        cleanService: CleanService = CleanService(),
        diskAnalyzer: DiskAnalyzerService = DiskAnalyzerService(),
        whitelistService: WhitelistService = WhitelistService(),
        languageProvider: @escaping @MainActor () -> ResolvedLanguage = { .en }
    ) {
        self.cleanService = cleanService
        self.diskAnalyzer = diskAnalyzer
        self.whitelistService = whitelistService
        self.languageProvider = languageProvider
        self.projectScanRoots = whitelistService.loadProjectScanRoots(includeDefaultFallback: true)
        reloadCleanProtectionRules()
    }

    func dismissLastTrashReceipt() {
        lastTrashReport = nil
        lastTrashPlanID = nil
        lastTrashPlanSource = nil
        if isFeedbackBannerMirroredByReceipt {
            feedbackBanner = nil
            isFeedbackBannerMirroredByReceipt = false
        }
    }

    /// Releases heavy transient scan trees & verbose log buffers when the main window closes while idle.
    func releaseTransientCachesWhenWindowClosed() {
        if !isAnalyzing {
            analyzeRootNode = nil
            analyzeBreadcrumbs.removeAll(keepingCapacity: false)
            focusedDiskNodePath = nil
            diskMapLoadState = .idle
        }
        if !isScanningClean && !isExecutingClean && !isExecutingDeepClean {
            if cleanLogs.count > 120 {
                cleanLogs.removeAll(keepingCapacity: false)
            }
        }
        if !isScanningPurge {
            purgeCLIOutput = ""
        }
    }

    deinit {
        cleanScanTask?.cancel()
        cleanWorkerTask?.cancel()
        cleanExecutionTask?.cancel()
        deepCleanTask?.cancel()
        installersScanTask?.cancel()
        purgeScanTask?.cancel()
        analyzeTask?.cancel()
    }

    // MARK: - Protection Synchronization (`R3-03`, `R3-11`)

    func reloadCleanProtectionRules() {
        let outcome = whitelistService.loadCleanProtectionOutcome()
        cleanWhitelistOutcome = outcome
        // R3-03: Preserve last valid effective rules on read failure instead of clearing to [],
        // while keeping cleanWhitelistOutcome == .failed for fail-closed commit blocking.
        if let effective = try? whitelistService.effectiveCleanProtectionPatterns(from: outcome) {
            cleanWhitelistPatterns = effective
        }
        syncSelectionAgainstProtectionRules()
    }

    /// Ensures newly whitelisted or system-protected paths are immediately deselected everywhere (`R3-11`).
    func syncSelectionAgainstProtectionRules() {
        guard var result = cleanResult else { return }
        var changed = false
        for cIdx in result.categories.indices {
            for fIdx in result.categories[cIdx].files.indices {
                let path = result.categories[cIdx].files[fIdx].path
                if protectionGuidance(for: path).isProtected && result.categories[cIdx].files[fIdx].isSelected {
                    result.categories[cIdx].files[fIdx].isSelected = false
                    selectedEntryPaths.remove(path)
                    changed = true
                }
            }
        }
        if changed {
            cleanResult = result
        }
    }

    func protectionGuidance(for path: String) -> ProtectedPathGuidance {
        PathSafetyGuard.inspectProtection(for: path, whitelist: cleanWhitelistPatterns)
    }

    func reloadProjectScanRoots() {
        projectScanRoots = whitelistService.loadProjectScanRoots(includeDefaultFallback: true)
    }

    // MARK: - 4-State Computed Projections (`R3-12`, `R4-02`)

    var isFilteringCaches: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || showReclaimableOnly || showSelectedOnly
    }

    var visibleCategories: [CleanCategory] {
        guard let categories = cleanResult?.categories else { return [] }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return categories.compactMap { cat in
            if showReclaimableOnly && !cat.hasCleanableContent { return nil }
            var working = cat
            if showSelectedOnly {
                let selectedFiles = working.files.filter { selectedEntryPaths.contains($0.path) }
                guard !selectedFiles.isEmpty else { return nil }
                working.files = selectedFiles
            }
            guard !query.isEmpty else { return working }
            if working.name.localizedCaseInsensitiveContains(query)
                || L10n.cleanCategoryName(working.name, currentLanguage).localizedCaseInsensitiveContains(query)
            { return working }
            let matchedFiles = working.files.filter {
                $0.fileName.localizedCaseInsensitiveContains(query) || $0.path.localizedCaseInsensitiveContains(query)
            }
            guard !matchedFiles.isEmpty else { return nil }
            working.files = matchedFiles
            return working
        }
    }

    var hiddenSelectedCount: Int {
        guard !selectedEntryPaths.isEmpty else { return 0 }
        let visiblePaths = Set(visibleCategories.flatMap { $0.files.map(\.path) })
        return selectedEntryPaths.subtracting(visiblePaths).count
    }

    var selectedEntries: [CleanFileEntry] {
        cleanResult?.categories.flatMap { $0.files.filter { selectedEntryPaths.contains($0.path) } } ?? []
    }

    /// Deduplicated staged bytes accounting for `counted under` ancestor relations and physical `(st_dev, st_ino)` identity (`R4-02`).
    var selectedBytes: Int64 {
        StorageDeduplicationIndex.deduplicatedByteTotal(for: selectedEntries)
    }

    /// Read-only cross-domain deduplication index of all scanned Caches paths/inodes (`R4-02`).
    var cachesDeduplicationIndex: StorageDeduplicationIndex {
        let allFiles = cleanResult?.categories.flatMap(\.files) ?? []
        return StorageDeduplicationIndex.buildIndex(from: allFiles)
    }

    /// Cross-domain deduplication index of currently selected Caches entries (`R4-02`).
    var selectedCachesDeduplicationIndex: StorageDeduplicationIndex {
        StorageDeduplicationIndex.buildIndex(from: selectedEntries)
    }

    /// Selected installers excluding items already staged in Caches so bottom bar & frozen plan match 100% (`R4-02`).
    var actionableSelectedInstallers: [InstallerEntry] {
        let excluded = selectedCachesDeduplicationIndex
        return installers.filter { item in
            item.isSelected && !excluded.contains(path: item.resolvedPath, identity: item.identitySnapshot)
        }
    }

    /// Count of checked installers excluded from the Installers commit plan because they are already staged in Caches (`R4-02`).
    var overlapExcludedSelectedInstallersCount: Int {
        max(0, installers.filter(\.isSelected).count - actionableSelectedInstallers.count)
    }

    /// Selected installer bytes deduplicated against physical paths/inodes already covered by Caches (`R4-02`).
    var deduplicatedSelectedInstallersBytes: Int64 {
        StorageDeduplicationIndex.deduplicatedByteTotal(
            for: installers.filter(\.isSelected),
            excluding: selectedCachesDeduplicationIndex
        )
    }

    func installerOverlapsWithCaches(_ item: InstallerEntry) -> Bool {
        cachesDeduplicationIndex.contains(path: item.resolvedPath, identity: item.identitySnapshot)
    }
    var currentAnalyzeNode: DiskNode? { analyzeBreadcrumbs.last ?? analyzeRootNode }

    var focusedDiskNode: DiskNode? {
        guard let current = currentAnalyzeNode else { return nil }
        guard let target = focusedDiskNodePath else { return current }
        return findNode(atPath: target, in: current) ?? current
    }

    private func findNode(atPath target: String, in root: DiskNode) -> DiskNode? {
        if root.path == target { return root }
        for child in root.children {
            if child.path == target { return child }
            let prefix = child.path.hasSuffix("/") ? child.path : child.path + "/"
            if target.hasPrefix(prefix), let nested = findNode(atPath: target, in: child) {
                return nested
            }
        }
        return nil
    }

    var focusedDiskGuidance: ProtectedPathGuidance? { focusedDiskNode.map { protectionGuidance(for: $0.path) } }

    // MARK: - D2 Progressive Disclosure & 4-State Selection (`R3-11`, `R3-12`)

    func focusCategory(_ categoryID: String, collapseOthers: Bool = true) {
        focusedCategoryID = categoryID
        expandedCategoryIDs = collapseOthers ? [categoryID] : expandedCategoryIDs.union([categoryID])
    }

    func toggleCategoryExpanded(_ categoryID: String) {
        if expandedCategoryIDs.contains(categoryID) {
            expandedCategoryIDs.remove(categoryID)
        } else {
            expandedCategoryIDs.insert(categoryID)
            focusedCategoryID = categoryID
        }
    }

    /// Switches to strict `Show Selected` mode (hiding unselected paths), expands every category containing
    /// selected paths, bypasses the 60-item cap, and increments `showSelectedScrollToken` to scroll to the first selected path (`R3-12`).
    func clearFiltersToShowSelected() {
        searchQuery = ""
        showReclaimableOnly = false
        showSelectedOnly = true
        forceExpandAllEntries = true
        showSelectedScrollToken &+= 1
        guard let result = cleanResult else { return }
        let catsWithSelection = result.categories.filter { cat in
            cat.files.contains { selectedEntryPaths.contains($0.path) }
        }
        if !catsWithSelection.isEmpty {
            expandedCategoryIDs.formUnion(catsWithSelection.map(\.id))
            if let firstCat = catsWithSelection.first,
               let firstFile = firstCat.files.first(where: { selectedEntryPaths.contains($0.path) })
            {
                focusedCategoryID = firstCat.id
                focusedEntryPath = firstFile.path
            }
        }
    }

    func clearAllCacheFilters() {
        searchQuery = ""
        showReclaimableOnly = false
        showSelectedOnly = false
        forceExpandAllEntries = false
    }

    /// Toggles category checkboxes. When `visiblePaths` is provided (filter active), ONLY those visible,
    /// unprotected paths are modified (`R3-12`), preventing hidden entries from being silently toggled.
    func toggleCleanCategory(_ categoryID: String, selected: Bool, visiblePaths: Set<String>? = nil) {
        guard var result = cleanResult,
              let idx = result.categories.firstIndex(where: { $0.id == categoryID }) else { return }
        for fIdx in result.categories[idx].files.indices {
            let path = result.categories[idx].files[fIdx].path
            if let visiblePaths, !visiblePaths.contains(path) { continue }
            guard !protectionGuidance(for: path).isProtected else {
                result.categories[idx].files[fIdx].isSelected = false
                selectedEntryPaths.remove(path)
                continue
            }
            result.categories[idx].files[fIdx].isSelected = selected
            if selected { selectedEntryPaths.insert(path) } else { selectedEntryPaths.remove(path) }
        }
        if let focusedPath = focusedEntryPath,
           !result.categories[idx].files.contains(where: { $0.path == focusedPath })
        {
            focusedEntryPath = nil
        }
        focusedCategoryID = categoryID
        cleanResult = result
    }

    func toggleCleanFile(categoryID: String, fileID: String) {
        guard var result = cleanResult,
              let cIdx = result.categories.firstIndex(where: { $0.id == categoryID }),
              let fIdx = result.categories[cIdx].files.firstIndex(where: { $0.id == fileID }) else { return }
        let entry = result.categories[cIdx].files[fIdx]
        guard !protectionGuidance(for: entry.path).isProtected else {
            result.categories[cIdx].files[fIdx].isSelected = false
            selectedEntryPaths.remove(entry.path)
            focusedCategoryID = categoryID
            focusedEntryPath = entry.path
            cleanResult = result
            return
        }
        result.categories[cIdx].files[fIdx].isSelected.toggle()
        let updated = result.categories[cIdx].files[fIdx]
        if updated.isSelected { selectedEntryPaths.insert(updated.path) } else { selectedEntryPaths.remove(updated.path) }
        focusedCategoryID = categoryID
        focusedEntryPath = updated.path
        cleanResult = result
    }
}
