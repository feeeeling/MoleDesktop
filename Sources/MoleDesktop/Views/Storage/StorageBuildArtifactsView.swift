import SwiftUI
import MoleDesktopCore

/// Storage · Build Artifacts sub-workspace explicitly displaying configured Project Scan Roots (`purge_paths`),
/// unified continuous grouped list + 1px `HairlineDivider` (`R3-27`), immutable `CleanExecutionPlan` confirmation (`R3-04`),
/// cancellable scanning (`R3-07`), and explicit `LoadState` (`R3-19`).
struct StorageBuildArtifactsView: View {
    let storage: StorageWorkbenchStore
    let onOpenSettings: () -> Void

    private var selectedItems: [PurgeArtifactEntry] { storage.purgeArtifacts.filter(\.isSelected) }
    private var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.sizeBytes } }

    var body: some View {
        VStack(spacing: 0) {
            scanRootsHeader
            HairlineDivider()

            if storage.isScanningPurge {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular)
                    Text("Scanning project build artifacts…").workbenchSection()
                    Text("Inspecting regenerable build folders inside your configured scan roots.")
                        .workbenchCaption()
                    Button("Cancel Scan") { storage.cancelPurgeScan() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if case .failed = storage.purgeLoadState {
                emptyOrErrorView
            } else if storage.purgeArtifacts.isEmpty {
                emptyOrErrorView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Build Artifacts (\(ByteFormatting.formatCount(storage.purgeArtifacts.count)))")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)

                        WorkbenchSurfaceCard(padding: 0, fill: WorkbenchPalette.canvas) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(storage.purgeArtifacts.enumerated()), id: \.element.id) { idx, item in
                                    artifactRow(item)
                                    if idx < storage.purgeArtifacts.count - 1 {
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
        switch storage.purgeLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Build Artifact Scan Failed",
                message: message,
                actionTitle: "Retry Scan",
                action: { storage.scanPurgeDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Build Artifact Scan Cancelled",
                message: "Scan stopped before completing. Run Scan Build Artifacts to inspect project folders.",
                actionTitle: "Scan Build Artifacts",
                action: { storage.scanPurgeDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: "No Large Build Artifacts Found",
                message: "No regenerable build folders (>= 1 MB) were found inside your configured scan roots.",
                actionTitle: "Rescan",
                action: { storage.scanPurgeDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "hammer",
                title: "Project Build Artifacts",
                message: "Inspect large regenerable folders (node_modules, .build, target, DerivedData, dist) across your configured project scan roots.",
                actionTitle: "Scan Build Artifacts",
                action: { storage.scanPurgeDryRun() }
            )
        }
    }

    private var scanRootsHeader: some View {
        let roots = storage.projectScanRoots
        let rootSummary = roots.isEmpty
            ? "No project scan roots configured"
            : roots.prefix(3).map(\.rawPath).joined(separator: " · ") + (roots.count > 3 ? " (+\(roots.count - 3))" : "")

        return HStack(spacing: 10) {
            Image(systemName: "folder.badge.gearshape")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(WorkbenchPalette.secondary)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Project Scan Roots")
                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                    if roots.allSatisfy(\.isDefaultFallback) && !roots.isEmpty {
                        SemanticStatusPill("Default Scope", systemImage: "folder", tone: .neutral)
                    } else {
                        SemanticStatusPill("Custom Scope · \(roots.count)", systemImage: "folder.fill", tone: .healthy)
                    }
                }
                Text(rootSummary)
                    .workbenchPath(lineLimit: 1)
            }

            Spacer(minLength: 8)

            Button(action: onOpenSettings) {
                Label("Edit Scan Roots…", systemImage: "gearshape")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WorkbenchPalette.accentText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(WorkbenchPalette.accentSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Configure project scan roots in Settings (separate from protection whitelists)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(WorkbenchPalette.surface)
    }

    private func artifactRow(_ item: PurgeArtifactEntry) -> some View {
        let isProtected = storage.protectionGuidance(for: item.path).isProtected
        return HStack(spacing: 10) {
            if isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(WorkbenchPalette.amber)
                    .frame(width: 18, height: 18)
                    .help("Protected path")
            } else {
                Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in storage.togglePurgeArtifact(item.id) }))
                    .labelsHidden()
                    .toggleStyle(WorkbenchCheckboxToggleStyle())
                    .accessibilityLabel(item.isSelected ? "Deselect \(item.projectName)" : "Select \(item.projectName)")
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.projectName).workbenchBody(weight: .medium).lineLimit(1)
                    SemanticStatusPill(item.artifactName, systemImage: "shippingbox", tone: .caution)
                }
                Text(item.path).workbenchPath(lineLimit: 1)
            }

            Spacer(minLength: 8)

            Text(ByteFormatting.format(item.sizeBytes))
                .workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
                .frame(width: 78, alignment: .trailing)

            Button { StoragePathActions.revealInFinder(item.path) } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11.5))
                    .foregroundStyle(WorkbenchPalette.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Reveal in Finder")
            .accessibilityLabel("Reveal \(item.projectName) \(item.artifactName) in Finder")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var stagingBar: some View {
        let sizeText = ByteFormatting.format(selectedBytes)
        return WorkbenchStagingBar(
            summaryText: "\(selectedItems.count) of \(storage.purgeArtifacts.count) selected",
            sizeText: sizeText,
            primaryTitle: selectedItems.isEmpty ? "Move Selected to Trash" : "Move Selected to Trash (\(sizeText))",
            commitTone: .safeTrash,
            canCommit: !selectedItems.isEmpty && !storage.isExecutingClean && !storage.isPurgePreviewStaleAfterFailure,
            onCommit: { storage.requestPurgeArtifactsTrashConfirmation() }
        ) {
            Button("Rescan") { storage.scanPurgeDryRun() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(storage.isScanningPurge || storage.isExecutingClean)
        }
    }
}
