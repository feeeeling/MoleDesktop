import SwiftUI
import MoleDesktopCore

/// Column 3 Folder Inspector for Disk Map with Scheme D3 ProtectedDirectoryBanner guidance (system + whitelist),
/// explicit `DiskNodeReadState` error/partial-read disclosure (`R3-17`), locked Trash state, and bottom-sunk Diagnostics.
struct StorageDiskMapInspectorView: View {
    let storage: StorageWorkbenchStore
    let parentTotalBytes: Int64
    let onDrillDown: (DiskNode) -> Void
    let onRequestTrash: (DiskNode) -> Void

    @State private var didCopyPath = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let node = storage.focusedDiskNode {
                    nodeInspector(node)
                } else {
                    emptyInspector
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WorkbenchPalette.surface)
    }

    private func nodeInspector(_ node: DiskNode) -> some View {
        let guidance = storage.protectionGuidance(for: node.path)
        let share = parentTotalBytes > 0 ? node.fraction(of: parentTotalBytes) : 1.0
        let badge: SemanticStatusPill? = {
            if node.isUnreadable {
                return SemanticStatusPill("No Access", systemImage: "lock.slash", tone: .danger)
            }
            if guidance.isProtected {
                return SemanticStatusPill(guidance.kind == .whitelistedRule ? "Whitelisted" : "Protected", systemImage: "lock.fill", tone: .caution)
            }
            return nil
        }()
        let btnShape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            WorkbenchInspectorHeader(title: node.name, subtitle: node.path, badge: badge)

            if let readErr = node.readState.errorSummary {
                WorkbenchSurfaceCard(padding: 10, fill: node.isUnreadable ? WorkbenchPalette.coralSoft : WorkbenchPalette.amberSoft) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(
                            node.isUnreadable ? "Directory Could Not Be Read" : "Partial Read",
                            systemImage: node.isUnreadable ? "lock.slash" : "exclamationmark.triangle.fill"
                        )
                        .workbenchCaption(weight: .semibold, tint: node.isUnreadable ? WorkbenchPalette.coral : WorkbenchPalette.amber)
                        Text(readErr)
                            .workbenchCaption(tint: WorkbenchPalette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if guidance.isProtected {
                ProtectedDirectoryBanner(
                    directoryName: node.name,
                    reason: guidance.reason,
                    onDrillIn: (node.isDirectory && guidance.canDrillDown && !node.isUnreadable) ? { onDrillDown(node) } : nil,
                    onRevealInFinder: nil
                )
            }

            WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.canvas) {
                VStack(alignment: .leading, spacing: 8) {
                    metaRow("Total size", value: node.isUnreadable ? "Unavailable" : ByteFormatting.format(node.sizeBytes))
                    metaRow("Share of folder", value: node.isUnreadable ? "—" : String(format: "%.1f%%", share * 100))
                    metaRow("Items", value: node.isUnreadable ? "—" : ByteFormatting.formatCount(node.itemCount))
                    metaRow("Type", value: node.isDirectory ? "Directory" : "File")
                }
            }

            VStack(spacing: 8) {
                if node.isDirectory && !guidance.isProtected && !node.isUnreadable {
                    Button { onDrillDown(node) } label: {
                        Label("Drill Into Folder", systemImage: "folder.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(WorkbenchPalette.canvas, in: btnShape)
                            .overlay(btnShape.strokeBorder(WorkbenchPalette.outline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    secondaryButton("Reveal in Finder", icon: "folder") {
                        StoragePathActions.revealInFinder(node.path)
                    }
                    secondaryButton(didCopyPath ? "Copied" : "Copy Path", icon: didCopyPath ? "checkmark" : "doc.on.doc") {
                        StoragePathActions.copyPath(node.path)
                        didCopyPath = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            didCopyPath = false
                        }
                    }
                }

                trashActionRow(node: node, guidance: guidance)
            }

            WorkbenchDiagnosticsDisclosure {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Path: \(node.path)")
                    Text("Exact size: \(ByteFormatting.formatCount(Int(clamping: node.sizeBytes))) B")
                    Text("Items: \(ByteFormatting.formatCount(node.itemCount))")
                    Text("Read state: \(node.readState.isReadableWithoutErrors ? "Readable" : (node.readState.errorSummary ?? "Restricted"))")
                    if let kind = guidance.kind {
                        Text("Protection class: \(kind.rawValue)")
                    }
                }
                .workbenchDiagnosticCode()
            }
        }
    }

    @ViewBuilder
    private func trashActionRow(node: DiskNode, guidance: ProtectedPathGuidance) -> some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        if node.isUnreadable {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.slash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.coral)
                    Text("Move to Trash Disabled (No Access)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.secondary)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(WorkbenchPalette.inset, in: shape)
                .overlay(shape.strokeBorder(WorkbenchPalette.outline.opacity(0.45), lineWidth: 1))

                Text("Directory contents could not be verified due to macOS permissions.")
                    .workbenchCaption()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Move to Trash disabled because directory cannot be read.")
        } else if guidance.isProtected {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.amber)
                    Text("Move to Trash Disabled")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.secondary)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(WorkbenchPalette.inset, in: shape)
                .overlay(shape.strokeBorder(WorkbenchPalette.outline.opacity(0.45), lineWidth: 1))

                Text(guidance.suggestedNextStep)
                    .workbenchCaption()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Move to Trash disabled. \(guidance.suggestedNextStep)")
        } else {
            Button { onRequestTrash(node) } label: {
                Label("Move to Trash…", systemImage: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WorkbenchPalette.coral)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(WorkbenchPalette.coralSoft, in: shape)
                    .overlay(shape.strokeBorder(WorkbenchPalette.coral.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Review and move \(node.name) to macOS Trash")
        }
    }

    private var emptyInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorkbenchInspectorHeader(
                title: "Folder Inspector",
                subtitle: "Scan a folder to inspect space distribution and safety boundaries."
            )
            WorkbenchDiagnosticsDisclosure {
                Text("No directory selected.").workbenchDiagnosticCode()
            }
        }
    }

    private func metaRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).workbenchCaption()
            Spacer(minLength: 8)
            Text(value).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
        }
    }

    private func secondaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(WorkbenchPalette.ink)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
