import SwiftUI
import AppKit
import MoleDesktopCore

/// Right detail pane for inspecting an application's `.app` bundle + `~/Library` leftovers:
/// - Distinguishes `exact` (checked by default) vs `sharedOrGroup` & `heuristic` (unchecked by default, `R3-05`).
/// - Displays live `NSWorkspace` running-application alert with Re-check (`R3-09`).
/// - Pauses commit when the selected app is hidden by the active search filter (`R3-18`).
/// - Zero-displacement fixed-width Finder hover slot (`R3-26`).
struct ApplicationDetailPane: View {
    let store: SoftwareMaintenanceStore
    let navigation: WorkbenchNavigationStore
    let app: InstalledApp
    let isCompact: Bool

    @State private var hoveredPathID: String?

    private var bundleBytes: Int64 {
        let scanned = store.selectedAppLeftovers.filter { $0.kind == .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
        return scanned > 0 ? scanned : app.bundleSizeBytes
    }

    private var leftoverBytes: Int64 {
        store.selectedAppLeftovers.filter { $0.kind != .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
    }

    private var checkedItems: [AppLeftover] { store.selectedAppLeftovers.filter(\.isSelected) }
    private var checkedBytes: Int64 { checkedItems.reduce(0) { $0 + $1.sizeBytes } }
    private var isFullUninstall: Bool { store.includesAppBundleInSelection }
    private var runningInstances: [RunningAppDescriptor] { store.selectedAppRunningInstances }
    private var isHiddenByFilter: Bool { store.isSelectedAppHiddenByFilter }

    var body: some View {
        VStack(spacing: 0) {
            detailHeader
            HairlineDivider()

            if store.isLoadingLeftovers {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Inspecting application bundle and ~/Library leftovers…").workbenchCaption()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if isHiddenByFilter {
                            hiddenSelectionBanner
                        }
                        if !runningInstances.isEmpty {
                            runningAppAlertBanner
                        }
                        if !store.selectedAppLeftoverReadErrors.isEmpty {
                            leftoverReadErrorsBanner
                        }
                        uninstallModeSelector
                        associatedFilesSection
                    }
                    .padding(isCompact ? 12 : 16)
                }

                let sizeStr = ByteFormatting.format(checkedBytes)
                let canCommit = !checkedItems.isEmpty && !isHiddenByFilter && !store.isExecutingUninstall
                WorkbenchStagingBar(
                    summaryText: ByteFormatting.pluralized(checkedItems.count, singular: "item"),
                    sizeText: sizeStr,
                    primaryTitle: isFullUninstall
                        ? "Uninstall (\(sizeStr))"
                        : "Trash Leftovers (\(sizeStr))",
                    commitTone: isFullUninstall ? .destructiveUninstall : .safeTrash,
                    canCommit: canCommit,
                    onCommit: { store.requestUninstallConfirmation() }
                )
            }
        }
    }

    private var hiddenSelectionBanner: some View {
        WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.amberSoft) {
            HStack(spacing: 8) {
                Image(systemName: "eye.slash.fill").foregroundStyle(WorkbenchPalette.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(app.name) is hidden by search filter").workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                    Text("Clear the search filter or select a visible app before uninstalling.").workbenchCaption(tint: WorkbenchPalette.secondary)
                }
                Spacer(minLength: 4)
                Button("Clear Filter") { store.softwareSearchText = "" }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private var leftoverReadErrorsBanner: some View {
        let errors = store.selectedAppLeftoverReadErrors
        return WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.amberSoft) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    SemanticStatusPill(
                        "\(ByteFormatting.pluralized(errors.count, singular: "Library Folder")) Unreadable",
                        systemImage: "exclamationmark.triangle.fill",
                        tone: .caution
                    )
                    Spacer()
                }
                Text(errors.first ?? "Some ~/Library folders could not be inspected due to macOS permissions.")
                    .workbenchCaption(tint: WorkbenchPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var runningAppAlertBanner: some View {
        WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.coralSoft) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SemanticStatusPill("Application Running", systemImage: "exclamationmark.triangle.fill", tone: .danger)
                    Spacer()
                    Button("Re-check") { store.refreshRunningApplicationsStatus() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.coral)
                }
                Text("\(app.name) is currently open. Quit it before uninstalling or removing Library files so active processes do not rewrite corrupt state.")
                    .workbenchCaption(tint: WorkbenchPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SoftwareAppIconView(app: app, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.name).workbenchTitle().lineLimit(1)
                        if let ver = app.version, !ver.isEmpty {
                            Text("v\(ver)").workbenchCaption(weight: .medium, tint: WorkbenchPalette.muted)
                        }
                    }
                    Text(app.bundleID.isEmpty ? app.path : "\(app.bundleID) · \(app.path)").workbenchPath(lineLimit: 1)
                }
                Spacer(minLength: 4)
                Button { revealInFinder(app.path) } label: {
                    Label("Finder", systemImage: "arrow.up.forward.square")
                        .font(.system(size: 11.5, weight: .medium)).lineLimit(1).foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Reveal \(app.name).app in Finder")
            }

            if !store.isLoadingLeftovers {
                VStack(alignment: .leading, spacing: 5) {
                    ResidualRatioBar(appBytes: bundleBytes, leftoverBytes: leftoverBytes, height: 6)
                    HStack(spacing: 10) {
                        Label("App \(ByteFormatting.format(bundleBytes))", systemImage: "app.fill")
                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.slate)
                        Label("Leftovers \(ByteFormatting.format(leftoverBytes))", systemImage: "archivebox.fill")
                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.accentText)
                        Spacer(minLength: 4)
                        Text(ByteFormatting.format(bundleBytes + leftoverBytes))
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                    }
                    .lineLimit(1)
                }
            }
        }
        .padding(isCompact ? 12 : 16).background(WorkbenchPalette.surface)
    }

    private var uninstallModeSelector: some View {
        WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.canvas) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Uninstall Mode").workbenchSection()
                    Spacer()
                    SemanticStatusPill(
                        isFullUninstall ? "Includes .app Bundle" : "Keeps .app Installed",
                        systemImage: isFullUninstall ? "exclamationmark.triangle.fill" : "checkmark.shield.fill",
                        tone: isFullUninstall ? .danger : .healthy
                    )
                }
                HStack(spacing: 8) {
                    modeOptionButton(mode: .removeAppAndLeftovers, title: "Full Uninstall", icon: "trash.fill", isDestructive: true)
                    modeOptionButton(mode: .leftoversOnly, title: "Leftovers Only", icon: "sparkles", isDestructive: false)
                }
            }
        }
    }

    private func modeOptionButton(mode: UninstallMode, title: String, icon: String, isDestructive: Bool) -> some View {
        let selected = store.uninstallMode == mode
        let fg = selected ? (isDestructive ? WorkbenchPalette.coral : WorkbenchPalette.accentText) : WorkbenchPalette.secondary
        let bg = selected ? (isDestructive ? WorkbenchPalette.coralSoft : WorkbenchPalette.accentSoft) : WorkbenchPalette.inset
        let border = selected ? (isDestructive ? WorkbenchPalette.coral : WorkbenchPalette.accent) : .clear
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        return Button { store.applyUninstallMode(mode) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11.5, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: selected ? .semibold : .medium)).lineLimit(1)
            }
            .foregroundStyle(fg).frame(maxWidth: .infinity).padding(.horizontal, 8).padding(.vertical, 7)
            .background(bg, in: shape).overlay(shape.strokeBorder(border.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var associatedFilesSection: some View {
        let hasNonExact = store.selectedAppLeftovers.contains { $0.confidence != .exact }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Associated Paths (\(ByteFormatting.formatCount(store.selectedAppLeftovers.count)))")
                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                Spacer()
                if hasNonExact {
                    Text("Shared / Heuristic unchecked by default")
                        .workbenchCaption(tint: WorkbenchPalette.amber)
                }
            }

            WorkbenchSurfaceCard(padding: 0, fill: WorkbenchPalette.canvas) {
                VStack(spacing: 0) {
                    ForEach(Array(store.selectedAppLeftovers.enumerated()), id: \.element.id) { idx, item in
                        associatedPathRow(item)
                        if idx < store.selectedAppLeftovers.count - 1 {
                            HairlineDivider().padding(.leading, 36)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous))
            }
        }
    }

    private func associatedPathRow(_ item: AppLeftover) -> some View {
        let isApp = item.kind == .appBundle
        let isHovered = hoveredPathID == item.id
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in store.toggleLeftover(item.id) }))
                .labelsHidden()
                .toggleStyle(WorkbenchCheckboxToggleStyle())
                .accessibilityLabel(item.isSelected ? "Deselect \(item.fileName)" : "Select \(item.fileName)")

            Image(systemName: item.kind.systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isApp ? WorkbenchPalette.coral : WorkbenchPalette.secondary)
                .frame(width: 15)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.fileName).workbenchBody(weight: .medium).lineLimit(1)
                    if item.confidence == .sharedOrGroup {
                        SemanticStatusPill("Shared", systemImage: "person.2", tone: .caution)
                            .help(item.matchReason.isEmpty ? "Shared Group Container — verify before removing" : item.matchReason)
                    } else if item.confidence == .heuristic {
                        SemanticStatusPill("Heuristic", systemImage: "questionmark.circle", tone: .caution)
                            .help(item.matchReason.isEmpty ? "Heuristic match — unchecked by default" : item.matchReason)
                    }
                }
                HStack(spacing: 5) {
                    Text(item.kind.rawValue)
                        .workbenchCaption(weight: .medium, tint: isApp ? WorkbenchPalette.coral : WorkbenchPalette.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("·").workbenchCaption()
                    Text(item.path).workbenchPath(lineLimit: 1)
                }
            }

            Spacer(minLength: 4)

            Text(ByteFormatting.format(item.sizeBytes))
                .workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
                .fixedSize(horizontal: true, vertical: false)

            // Fixed-width reserved slot prevents ANY layout shift when hovering (`R3-26`).
            Button { revealInFinder(item.path) } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11.5))
                    .foregroundStyle(WorkbenchPalette.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .allowsHitTesting(isHovered)
            .help("Reveal in Finder")
            .accessibilityLabel("Reveal \(item.fileName) in Finder")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isApp && item.isSelected ? WorkbenchPalette.coralSoft.opacity(0.7) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering in hoveredPathID = hovering ? item.id : (hoveredPathID == item.id ? nil : hoveredPathID) }
        .contextMenu {
            Button("Reveal in Finder") { revealInFinder(item.path) }
            Button("Copy Path") { StoragePathActions.copyPath(item.path) }
        }
    }

    private func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
