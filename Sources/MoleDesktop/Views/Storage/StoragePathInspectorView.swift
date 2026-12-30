import SwiftUI
import MoleDesktopCore

/// Right-hand Path Inspector for Storage · Caches:
/// - Unified system + whitelist protection guidance (`R3-11`) with Disk Map drill-down navigation
/// - Non-truncating 2-line Category metadata with full tooltip (`R3-27`)
/// - Bottom-sunk Diagnostics disclosure
struct StoragePathInspectorView: View {
    let storage: StorageWorkbenchStore
    var onInspectInDiskMap: ((String) -> Void)? = nil
    @State private var didCopyPath = false

    private var focusedCategory: CleanCategory? {
        guard let id = storage.focusedCategoryID else { return storage.visibleCategories.first }
        return storage.cleanResult?.categories.first(where: { $0.id == id })
    }

    private var focusedFile: CleanFileEntry? {
        guard let path = storage.focusedEntryPath else { return nil }
        return storage.cleanResult?.categories.lazy.flatMap(\.files).first(where: { $0.path == path })
    }

    var body: some View {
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
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WorkbenchPalette.surface)
    }

    private func fileInspector(_ file: CleanFileEntry) -> some View {
        let guidance = storage.protectionGuidance(for: file.path)
        let isWhitelisted = guidance.kind == .whitelistedRule
        let badge: SemanticStatusPill? = guidance.isProtected
            ? SemanticStatusPill(isWhitelisted ? "Whitelisted" : "Protected", systemImage: "lock.fill", tone: .caution)
            : nil

        return VStack(alignment: .leading, spacing: 12) {
            WorkbenchInspectorHeader(title: file.fileName, subtitle: file.path, badge: badge)

            if guidance.isProtected {
                ProtectedDirectoryBanner(
                    directoryName: file.fileName,
                    reason: guidance.reason,
                    drillInLabel: "Inspect in Disk Map",
                    onDrillIn: onInspectInDiskMap.map { jump in { jump(file.path) } },
                    onRevealInFinder: { StoragePathActions.revealInFinder(file.path) }
                )
            }

            WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.canvas) {
                VStack(alignment: .leading, spacing: 8) {
                    metaRow("Category", value: file.category, maxLines: 2)
                    metaRow("Size", value: ByteFormatting.format(file.sizeBytes))
                    metaRow("Selection", value: guidance.isProtected ? "Locked · Excluded" : (file.isSelected ? "Checked for Trash" : "Not checked"))
                    metaRow("Safety", value: safetyDescription(for: guidance))
                }
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    actionButton("Reveal in Finder", icon: "folder") { StoragePathActions.revealInFinder(file.path) }
                    actionButton(didCopyPath ? "Copied" : "Copy Path", icon: didCopyPath ? "checkmark" : "doc.on.doc") {
                        StoragePathActions.copyPath(file.path)
                        didCopyPath = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            didCopyPath = false
                        }
                    }
                }

                if !guidance.isProtected {
                    Button { storage.addPathToCleanWhitelist(file.path) } label: {
                        Label("Add to Clean Protection Whitelist", systemImage: "shield.lefthalf.filled")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(WorkbenchPalette.accentText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(WorkbenchPalette.accentSoft, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Shield this path from future cache cleanup")
                }
            }

            WorkbenchDiagnosticsDisclosure {
                diagnosticsBlock(extraPath: file.path, bytes: file.sizeBytes)
            }
        }
    }

    private func safetyDescription(for guidance: ProtectedPathGuidance) -> String {
        guard guidance.isProtected else { return "Reversible Trash" }
        switch guidance.kind {
        case .whitelistedRule: return "Protected by Whitelist"
        case .alreadyInTrash: return "Already in Trash"
        default: return "Protected by macOS"
        }
    }

    private func categoryInspector(_ category: CleanCategory) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkbenchInspectorHeader(
                title: category.name,
                subtitle: category.files.isEmpty
                    ? ByteFormatting.pluralized(category.summaryItems.count, singular: "summary item")
                    : "\(category.selectedFileCount) of \(category.files.count) exact paths checked"
            )

            WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.canvas) {
                VStack(alignment: .leading, spacing: 8) {
                    metaRow("Estimated", value: ByteFormatting.format(category.displayEstimatedBytes))
                    metaRow("Exact paths", value: ByteFormatting.formatCount(category.files.count))
                    metaRow("Checked", value: "\(category.selectedFileCount) (\(ByteFormatting.format(category.selectedFileBytes)))")
                }
            }

            Text("Click any file row inside this category to inspect its exact path, safety boundary, and whitelist controls.")
                .workbenchCaption()

            WorkbenchDiagnosticsDisclosure {
                diagnosticsBlock(extraPath: nil, bytes: category.displayEstimatedBytes)
            }
        }
    }

    private var emptyInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorkbenchInspectorHeader(
                title: "Path Inspector",
                subtitle: "Select a category or path to verify before moving to Trash."
            )
            Text("Focusing a row updates this inspector without changing your checked Trash selection.").workbenchCaption()
            WorkbenchDiagnosticsDisclosure {
                diagnosticsBlock(extraPath: nil, bytes: 0)
            }
        }
    }

    private func diagnosticsBlock(extraPath: String?, bytes: Int64) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let extraPath {
                Text("Path: \(extraPath)")
                Text("Exact bytes: \(ByteFormatting.formatCount(Int(clamping: bytes))) B")
            }
            if !storage.cleanLogs.isEmpty {
                ScrollView {
                    Text(storage.cleanLogs.suffix(40).joined(separator: "\n"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 130)
                .padding(8)
                .background(WorkbenchPalette.canvas, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Text("No scan diagnostics recorded yet.")
            }
        }
        .workbenchDiagnosticCode()
    }

    private func metaRow(_ label: String, value: String, maxLines: Int = 1) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .workbenchCaption()
                .frame(width: 64, alignment: .leading)
            Spacer(minLength: 4)
            Text(value)
                .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                .lineLimit(maxLines)
                .truncationMode(.tail)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: maxLines > 1)
                .help(value)
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(WorkbenchPalette.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
