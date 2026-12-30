import SwiftUI
import MoleDesktopCore

/// Storage · Installers sub-workspace using a continuous grouped list + 1px `HairlineDivider` (`R3-27`),
/// immutable `CleanExecutionPlan` confirmation (`R3-04`), cancellable scanning (`R3-07`), and explicit `LoadState` (`R3-19`).
struct StorageInstallersView: View {
    let storage: StorageWorkbenchStore

    private var actionableSelectedItems: [InstallerEntry] { storage.actionableSelectedInstallers }
    private var overlapExcludedCount: Int { storage.overlapExcludedSelectedInstallersCount }
    private var selectedBytes: Int64 { storage.deduplicatedSelectedInstallersBytes }

    var body: some View {
        VStack(spacing: 0) {
            if storage.isScanningInstallers {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular)
                    Text("Scanning leftover installer packages…").workbenchSection()
                    Text("Checking Downloads, Documents, and package caches.").workbenchCaption()
                    Button("Cancel Scan") { storage.cancelInstallersScan() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if case .failed = storage.installersLoadState {
                emptyOrErrorView
            } else if storage.installers.isEmpty {
                emptyOrErrorView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Discovered Installers (\(ByteFormatting.formatCount(storage.installers.count)))")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)

                        WorkbenchSurfaceCard(padding: 0, fill: WorkbenchPalette.canvas) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(storage.installers.enumerated()), id: \.element.id) { idx, item in
                                    installerRow(item)
                                    if idx < storage.installers.count - 1 {
                                        HairlineDivider().padding(.leading, 38)
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous))
                        }
                    }
                    .padding(16)
                }
                .background(WorkbenchPalette.canvas)

                stagingBar
            }
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch storage.installersLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Installer Scan Failed",
                message: message,
                actionTitle: "Retry Scan",
                action: { storage.scanInstallersDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Installer Scan Cancelled",
                message: "Scan stopped before completing. Run Scan Installers whenever you are ready.",
                actionTitle: "Scan Installers",
                action: { storage.scanInstallersDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: "No Leftover Installers Found",
                message: "No leftover .dmg, .pkg, .iso, or .xip files were found in Downloads, Documents, or package caches.",
                actionTitle: "Rescan",
                action: { storage.scanInstallersDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "shippingbox",
                title: "Find Leftover Installers",
                message: "Inspect leftover .dmg, .pkg, .iso, and .xip installers before moving selected files safely to the macOS Trash.",
                actionTitle: "Scan Installers",
                action: { storage.scanInstallersDryRun() }
            )
        }
    }

    private func installerRow(_ item: InstallerEntry) -> some View {
        let isProtected = item.resolvedPath.map { storage.protectionGuidance(for: $0).isProtected } ?? false
        return HStack(spacing: 10) {
            if isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(WorkbenchPalette.amber)
                    .frame(width: 18, height: 18)
                    .help("Protected path")
            } else {
                Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in storage.toggleInstaller(item.id) }))
                    .labelsHidden()
                    .toggleStyle(WorkbenchCheckboxToggleStyle())
                    .accessibilityLabel(item.isSelected ? "Deselect \(item.fileName)" : "Select \(item.fileName)")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.fileName)
                    .workbenchBody(weight: .medium)
                    .lineLimit(1)
                Text(item.resolvedPath ?? item.sourceLabel)
                    .workbenchPath(lineLimit: 1)
            }

            Spacer(minLength: 8)

            if storage.installerOverlapsWithCaches(item) {
                SemanticStatusPill("In Caches", systemImage: "square.on.square", tone: .neutral)
                    .help("This installer is also present in Caches and deduplicated from combined totals.")
            }

            SemanticStatusPill(item.sourceLabel, systemImage: "folder", tone: .neutral)

            Text(item.sizeDisplay)
                .workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
                .frame(width: 78, alignment: .trailing)

            if let path = item.resolvedPath {
                Button { StoragePathActions.revealInFinder(path) } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 11.5))
                        .foregroundStyle(WorkbenchPalette.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Reveal in Finder")
                .accessibilityLabel("Reveal \(item.fileName) in Finder")
            } else {
                Color.clear.frame(width: 22, height: 22)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var stagingBar: some View {
        let sizeText = ByteFormatting.format(selectedBytes)
        let actionableCount = actionableSelectedItems.count
        let summaryText: String = {
            if overlapExcludedCount > 0 {
                return "\(actionableCount) to trash · \(overlapExcludedCount) already staged in Caches"
            }
            return "\(actionableCount) of \(storage.installers.count) selected"
        }()
        return WorkbenchStagingBar(
            summaryText: summaryText,
            sizeText: sizeText,
            primaryTitle: actionableCount == 0 ? "Move Selected to Trash" : "Move Selected to Trash (\(sizeText))",
            commitTone: .safeTrash,
            canCommit: actionableCount > 0 && !storage.isExecutingClean && !storage.isInstallersPreviewStaleAfterFailure,
            onCommit: { storage.requestInstallersTrashConfirmation() }
        ) {
            Button("Rescan") { storage.scanInstallersDryRun() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(storage.isScanningInstallers || storage.isExecutingClean)
        }
    }
}
