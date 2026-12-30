import SwiftUI
import AppKit
import MoleDesktopCore

/// Unified `Protection & Scan` Settings pane (`§4.2` P0-07 semantic separation) rendered with
/// native macOS `.formStyle(.grouped)` sections and standard `+/-` list footer toolbars:
/// 1. Clean Protection Whitelist (shielded from cache/installer cleanup)
/// 2. Maintenance Protection Whitelist (excluded from maintenance)
/// 3. Software Uninstall Protection Whitelist (shielded from app/leftover uninstall)
/// 4. Project Scan Roots (expands build-artifact scan scope — explicitly NOT a protection whitelist)
/// - Surfaces Fail-Closed `WhitelistLoadError` alerts with Retry & Finder Reveal (`R3-03`).
/// - Uses `NSWorkspace.shared.activateFileViewerSelecting` so Reveal selects in Finder instead of opening an editor (`R3-26`).
/// - Full `.accessibilityLabel` coverage on all icon-only buttons (`R3-22`).
struct ProtectionRulesSettingsTab: View {
    let store: SoftwareMaintenanceStore

    @State private var selectedCleanRule: String?
    @State private var selectedOptimizeRule: String?
    @State private var selectedUninstallRule: String?
    @State private var selectedScanRoot: String?
    @State private var errorMessage: String?
    @FocusState private var focusedRuleID: String?

    var body: some View {
        Form {
            if let errorMessage {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(WorkbenchPalette.coral)
                        Text(errorMessage).workbenchCaption(weight: .medium, tint: WorkbenchPalette.ink)
                        Spacer()
                        Button("Dismiss") { self.errorMessage = nil }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.coral)
                    }
                }
            }

            if !store.whitelistLoadErrors.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            SemanticStatusPill("Protection Config Unreadable · Fail-Closed Active", systemImage: "xmark.octagon.fill", tone: .danger)
                            Spacer()
                            Button("Retry Load") { store.reloadProtectionAndScanConfig() }
                                .controlSize(.small)
                        }
                        ForEach(Array(store.whitelistLoadErrors.enumerated()), id: \.offset) { _, err in
                            HStack(spacing: 8) {
                                Text(err.errorDescription ?? err.filePath)
                                    .workbenchCaption(tint: WorkbenchPalette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button("Reveal") { revealConfigInFinder(err.filePath) }
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            }

            Section {
                groupedPathList(
                    sectionName: "Clean Protection Whitelist",
                    entries: store.cleanProtectionPaths,
                    selected: $selectedCleanRule,
                    icon: "checkmark.shield",
                    iconTint: WorkbenchPalette.accent,
                    emptyText: "No custom rules added. Built-in macOS & SIP protections stay active.",
                    trailingDetail: { _ in nil },
                    onAdd: { pickPath(allowFiles: true) { addCleanRule($0) } },
                    onRemoveSelected: { if let t = selectedCleanRule { removeCleanRule(t) } },
                    onRevealConfig: { revealConfigInFinder(store.whitelistService.cleanProtectionFilePath) }
                )
            } header: {
                sectionHeader(
                    title: "Clean Protection Whitelist",
                    detail: "\(ByteFormatting.pluralized(store.cleanProtectionPaths.count, singular: "rule")) · shielded from cleanup"
                )
            }

            Section {
                optimizeProtectionList
            } header: {
                sectionHeader(
                    title: "Maintenance Protection Whitelist",
                    detail: "\(ByteFormatting.pluralized(store.optimizeProtectionPaths.count, singular: "rule")) · engine action IDs & exclusions"
                )
            }

            Section {
                groupedPathList(
                    sectionName: "Project Scan Roots",
                    entries: store.projectScanRoots.map(\.rawPath),
                    selected: $selectedScanRoot,
                    icon: "folder",
                    iconTint: WorkbenchPalette.secondary,
                    emptyText: "No project scan directories configured yet. Click + to add a workspace folder.",
                    trailingDetail: { raw in
                        store.projectScanRoots.first(where: { $0.rawPath == raw })?.resolvedPath
                    },
                    onAdd: { pickPath(allowFiles: false) { addScanRoot($0) } },
                    onRemoveSelected: { if let t = selectedScanRoot { removeScanRoot(t) } },
                    onRevealConfig: { revealConfigInFinder(store.whitelistService.projectScanRootsFilePath) }
                )
            } header: {
                sectionHeader(
                    title: "Project Scan Roots",
                    detail: "\(ByteFormatting.pluralized(store.projectScanRoots.count, singular: "active root")) · build-artifact scan scope (not a whitelist)"
                )
            } footer: {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(WorkbenchPalette.amber)
                        .padding(.top, 1.5)
                    Text("Directories listed under Project Scan Roots expand node_modules, .build, target, and DerivedData scan coverage — they are never protected as a whitelist.")
                        .workbenchCaption(tint: WorkbenchPalette.muted)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                groupedPathList(
                    sectionName: "Software Uninstall Protection Whitelist",
                    entries: store.uninstallProtectionPaths,
                    selected: $selectedUninstallRule,
                    icon: "app.badge.checkmark",
                    iconTint: WorkbenchPalette.accent,
                    emptyText: "No custom app uninstall rules configured. Isolated from cache cleanup whitelist.",
                    trailingDetail: { _ in nil },
                    onAdd: { pickPath(allowFiles: true) { addUninstallRule($0) } },
                    onRemoveSelected: { if let t = selectedUninstallRule { removeUninstallRule(t) } },
                    onRevealConfig: { revealConfigInFinder(store.whitelistService.uninstallProtectionFilePath) }
                )
            } header: {
                sectionHeader(
                    title: "Software Uninstall Protection Whitelist",
                    detail: "\(ByteFormatting.pluralized(store.uninstallProtectionPaths.count, singular: "rule")) · shielded from uninstall"
                )
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(WorkbenchPalette.canvas)
    }

    private func sectionHeader(title: String, detail: String) -> some View {
        HStack(spacing: 6) {
            Text(title).workbenchSection()
            Text("·").workbenchCaption()
            Text(detail).workbenchCaption()
        }
    }

    /// Dedicated Maintenance Protection Whitelist list supporting canonical Mole 1.78.0 engine action IDs (`R3-01`)
    /// alongside optional diagnostic path exclusions and full keyboard focus/selection (`R3-22`).
    private var optimizeProtectionList: some View {
        let entries = store.optimizeProtectionPaths
        return VStack(alignment: .leading, spacing: 0) {
            if entries.isEmpty {
                Text("No custom maintenance exclusions configured. Choose an engine task ID below to skip during maintenance.")
                    .workbenchCaption(tint: WorkbenchPalette.muted)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element) { idx, entry in
                    let isSelected = selectedOptimizeRule == entry
                    let focusKey = "optimize::\(entry)"
                    let spec = OptimizeTaskCatalog.specifications.first(where: { $0.actionID == entry })
                    HStack(spacing: 8) {
                        Image(systemName: spec != nil ? "wrench.and.screwdriver" : "lock.shield")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(WorkbenchPalette.accent)
                            .frame(width: 15)
                        Text(spec.map { "\($0.title) (\($0.actionID))" } ?? entry)
                            .workbenchBody(weight: .medium)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(spec != nil ? "Engine Task ID" : "Diagnostic Path")
                            .workbenchCaption(tint: WorkbenchPalette.muted)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(isSelected ? WorkbenchPalette.selection : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
                    .focusable()
                    .focused($focusedRuleID, equals: focusKey)
                    .onChange(of: focusedRuleID) { _, newKey in
                        if newKey == focusKey { selectedOptimizeRule = entry }
                    }
                    .onKeyPress(.return) { selectedOptimizeRule = entry; return .handled }
                    .onKeyPress(.space) { selectedOptimizeRule = isSelected ? nil : entry; return .handled }
                    .onKeyPress(.delete) { removeOptimizeRule(entry); return .handled }
                    .onTapGesture { selectedOptimizeRule = isSelected ? nil : entry }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])

                    if idx < entries.count - 1 {
                        HairlineDivider().padding(.leading, 26)
                    }
                }
            }

            HairlineDivider().padding(.top, 4)

            HStack(spacing: 0) {
                Menu {
                    Section("Mole 1.78.0 Engine Maintenance Tasks") {
                        ForEach(OptimizeTaskCatalog.specifications, id: \.actionID) { spec in
                            Button("\(spec.title) (\(spec.actionID))") {
                                addOptimizeRule(spec.actionID)
                            }
                            .disabled(entries.contains(spec.actionID))
                        }
                    }
                    Divider()
                    Button("Add Diagnostic Path…") {
                        pickPath(allowFiles: true) { addOptimizeRule($0) }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .frame(width: 24, height: 20)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Add engine task ID or diagnostic path to Maintenance Protection Whitelist…")
                .accessibilityLabel("Add to Maintenance Protection Whitelist")

                HairlineDivider(.vertical).frame(height: 12)

                let canRemove = selectedOptimizeRule != nil
                Button {
                    if let target = selectedOptimizeRule { removeOptimizeRule(target) }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(canRemove ? WorkbenchPalette.ink : WorkbenchPalette.muted)
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!canRemove)
                .help("Remove selected entry from Maintenance Protection Whitelist")
                .accessibilityLabel("Remove selected entry from Maintenance Protection Whitelist")

                Spacer()

                Button { revealConfigInFinder(store.whitelistService.optimizeProtectionFilePath) } label: {
                    Label("Reveal Config File", systemImage: "arrow.up.forward.square")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.secondary)
                }
                .buttonStyle(.plain)
                .help("Select configuration file in Finder")
            }
            .padding(.top, 2)
        }
    }

    private func groupedPathList(
        sectionName: String,
        entries: [String],
        selected: Binding<String?>,
        icon: String,
        iconTint: Color,
        emptyText: String,
        trailingDetail: @escaping (String) -> String?,
        onAdd: @escaping () -> Void,
        onRemoveSelected: @escaping () -> Void,
        onRevealConfig: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if entries.isEmpty {
                Text(emptyText)
                    .workbenchCaption(tint: WorkbenchPalette.muted)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element) { idx, entry in
                    let isSelected = selected.wrappedValue == entry
                    let focusKey = "\(sectionName)::\(entry)"
                    HStack(spacing: 8) {
                        Image(systemName: icon)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(iconTint)
                            .frame(width: 15)
                        Text(entry).workbenchBody(weight: .medium).lineLimit(1)
                        Spacer(minLength: 8)
                        if let detail = trailingDetail(entry), detail != entry {
                            Text(detail).workbenchPath(lineLimit: 1)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(isSelected ? WorkbenchPalette.selection : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
                    .focusable()
                    .focused($focusedRuleID, equals: focusKey)
                    .onChange(of: focusedRuleID) { _, newKey in
                        if newKey == focusKey { selected.wrappedValue = entry }
                    }
                    .onKeyPress(.return) { selected.wrappedValue = entry; return .handled }
                    .onKeyPress(.space) { selected.wrappedValue = isSelected ? nil : entry; return .handled }
                    .onKeyPress(.delete) {
                        selected.wrappedValue = entry
                        onRemoveSelected()
                        return .handled
                    }
                    .onTapGesture { selected.wrappedValue = isSelected ? nil : entry }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])

                    if idx < entries.count - 1 {
                        HairlineDivider().padding(.leading, 26)
                    }
                }
            }

            HairlineDivider().padding(.top, 4)

            HStack(spacing: 0) {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(.plain)
                .help("Add folder or path to \(sectionName)…")
                .accessibilityLabel("Add to \(sectionName)")

                HairlineDivider(.vertical).frame(height: 12)

                let canRemove = selected.wrappedValue != nil
                Button(action: onRemoveSelected) {
                    Image(systemName: "minus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(canRemove ? WorkbenchPalette.ink : WorkbenchPalette.muted)
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!canRemove)
                .help("Remove selected entry from \(sectionName)")
                .accessibilityLabel("Remove selected entry from \(sectionName)")

                Spacer()

                Button(action: onRevealConfig) {
                    Label("Reveal Config File", systemImage: "arrow.up.forward.square")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.secondary)
                }
                .buttonStyle(.plain)
                .help("Select configuration file in Finder")
            }
            .padding(.top, 2)
        }
    }

    private func addCleanRule(_ path: String) {
        do { try store.addCleanProtectionPath(path); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func removeCleanRule(_ path: String) {
        do { try store.removeCleanProtectionPath(path); selectedCleanRule = nil; errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func addOptimizeRule(_ path: String) {
        do { try store.addOptimizeProtectionPath(path); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func removeOptimizeRule(_ path: String) {
        do { try store.removeOptimizeProtectionPath(path); selectedOptimizeRule = nil; errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func addUninstallRule(_ path: String) {
        do { try store.addUninstallProtectionPath(path); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func removeUninstallRule(_ path: String) {
        do { try store.removeUninstallProtectionPath(path); selectedUninstallRule = nil; errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func addScanRoot(_ path: String) {
        do { try store.addProjectScanRoot(path); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func removeScanRoot(_ path: String) {
        do { try store.removeProjectScanRoot(path); selectedScanRoot = nil; errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func pickPath(allowFiles: Bool, onPicked: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = allowFiles
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { onPicked(url.path) }
    }

    /// Selects the exact configuration file in Finder without launching an external editor (`R3-26`).
    private func revealConfigInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.activateFileViewerSelecting([parent])
            } else {
                errorMessage = "Config folder does not exist yet: \(parent.path)"
            }
        }
    }
}
