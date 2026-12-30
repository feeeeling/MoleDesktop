import SwiftUI
import AppKit
import MoleDesktopCore

/// Read-only Launch Items triage view (`sortedLaunchAgents`):
/// - Independent search box bound to `launchItemsSearchText` (`R3-15`, zero filter leakage from Applications).
/// - Distinguishes `.verified`, `.missing`, and `.unreadable` `LaunchAgentBinaryStatus` (`R3-21`):
///   corrupted/unreadable plists NEVER report `Binary Verified`.
/// - Pins `.unreadable` and `.missing` items to top with Finder reveal and zero silent deletion.
struct LaunchItemsView: View {
    let store: SoftwareMaintenanceStore
    @Binding var searchText: String
    var isSearchFocused: FocusState<Bool>.Binding

    @Environment(\.colorSchemeContrast) private var contrast

    private var filteredAgents: [LaunchAgentEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = store.sortedLaunchAgents
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            $0.label.localizedCaseInsensitiveContains(q)
                || $0.plistPath.localizedCaseInsensitiveContains(q)
                || ($0.program?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private var focusedAgent: LaunchAgentEntry? {
        if let id = store.focusedLaunchAgentID, let match = filteredAgents.first(where: { $0.id == id }) {
            return match
        }
        return filteredAgents.first
    }

    var body: some View {
        VStack(spacing: 0) {
            searchContextBar
            HairlineDivider()

            if !store.attentionLaunchAgents.isEmpty {
                attentionSafetyBanner
                HairlineDivider()
            }

            if case .partial(let partialDetail) = store.launchAgentsLoadState {
                HStack(spacing: 8) {
                    SemanticStatusPill("Partial Scan", systemImage: "exclamationmark.triangle.fill", tone: .caution)
                    Text("Some LaunchAgents folders could not be read: \(partialDetail)")
                        .workbenchCaption(tint: WorkbenchPalette.ink)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(WorkbenchPalette.amberSoft)
                HairlineDivider()
            }

            if store.isLoadingLaunchAgents {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Inspecting User & System LaunchAgents…").workbenchCaption()
                    Button("Cancel") { store.cancelLaunchAgentsLoad() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredAgents.isEmpty {
                emptyOrErrorView
            } else {
                GeometryReader { geo in
                    let leftWidth = min(440, max(290, floor(geo.size.width * 0.54)))
                    HStack(spacing: 0) {
                        agentsList(items: filteredAgents).frame(width: leftWidth)
                        HairlineDivider(.vertical)
                        if let agent = focusedAgent {
                            attributionInspector(for: agent)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                }
            }
        }
    }

    private var searchContextBar: some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        let focused = isSearchFocused.wrappedValue
        let borderColor = focused ? WorkbenchPalette.accent : WorkbenchPalette.outline
        let borderWidth: CGFloat = focused ? 2 : (contrast == .increased ? 1.5 : 1)

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(WorkbenchPalette.muted)
                TextField("Filter launch agents by label, path, or executable…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(WorkbenchPalette.ink)
                    .focused(isSearchFocused)
                    .onKeyPress(.escape) {
                        if !searchText.isEmpty { searchText = "" }
                        isSearchFocused.wrappedValue = false
                        return .handled
                    }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        isSearchFocused.wrappedValue = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(WorkbenchPalette.muted)
                    }
                    .buttonStyle(.plain)
                    .help("Clear filter (Esc)")
                    .accessibilityLabel("Clear launch items filter")
                } else {
                    KeycapHint("⌘F")
                }
            }
            .padding(.horizontal, 9).frame(height: 28)
            .background(WorkbenchPalette.canvas, in: shape)
            .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))

            Text("\(ByteFormatting.formatCount(filteredAgents.count)) of \(ByteFormatting.formatCount(store.launchAgents.count))")
                .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(WorkbenchPalette.surface)
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        let hasQuery = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasQuery {
            WorkbenchEmptyState(
                systemImage: "magnifyingglass",
                title: "No Matching Launch Items",
                message: "Clear the search filter to inspect all discovered LaunchAgents.",
                actionTitle: "Clear Filter",
                action: { searchText = "" }
            )
        } else if case .failed(let message) = store.launchAgentsLoadState {
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Launch Items Scan Failed",
                message: message,
                actionTitle: "Retry Scan",
                action: { store.reloadLaunchAgents() }
            )
        } else if store.launchAgentsLoadState == .cancelled {
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Launch Items Scan Cancelled",
                message: "Reload Launch Items whenever you want to inspect user and local agents.",
                actionTitle: "Reload Launch Items",
                action: { store.reloadLaunchAgents() }
            )
        } else {
            WorkbenchEmptyState(
                systemImage: "bolt.horizontal.circle",
                title: "No Launch Items Found",
                message: "No .plist entries were found in ~/Library/LaunchAgents or /Library/LaunchAgents.",
                actionTitle: "Reload Launch Items",
                action: { store.reloadLaunchAgents() }
            )
        }
    }

    private var attentionSafetyBanner: some View {
        HStack(spacing: 10) {
            SemanticStatusPill(
                "\(store.attentionLaunchAgents.count) Needs Review",
                systemImage: "exclamationmark.triangle.fill",
                tone: .caution
            )
            Text("Pinned to top: missing executable or unreadable plist. Mole never deletes LaunchAgents automatically — verify attribution and reveal the .plist in Finder.")
                .workbenchCaption(tint: WorkbenchPalette.ink).lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 8).background(WorkbenchPalette.amberSoft)
    }

    private func agentsList(items: [LaunchAgentEntry]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { agent in
                    let selected = focusedAgent?.id == agent.id
                    let needsAttention = agent.binaryStatus != .verified
                    Button { store.focusedLaunchAgentID = agent.id } label: {
                        HStack(spacing: 9) {
                            Image(systemName: statusSymbol(for: agent.binaryStatus))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(statusTint(for: agent.binaryStatus))

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(agent.label).workbenchBody(weight: selected ? .semibold : .medium).lineLimit(1)
                                    switch agent.binaryStatus {
                                    case .verified:
                                        EmptyView()
                                    case .missing:
                                        SemanticStatusPill("Orphan · Missing Binary", systemImage: "xmark.octagon.fill", tone: .danger)
                                    case .notExecutable:
                                        SemanticStatusPill("Not Executable", systemImage: "exclamationmark.triangle.fill", tone: .caution)
                                    case .unknown:
                                        SemanticStatusPill("Unverified Target", systemImage: "questionmark.circle", tone: .caution)
                                    case .unreadable:
                                        SemanticStatusPill("Unreadable Plist", systemImage: "doc.badge.ellipsis", tone: .danger)
                                    }
                                }
                                HStack(spacing: 6) {
                                    SemanticStatusPill(agent.scope, systemImage: "person.crop.circle", tone: .neutral)
                                    if agent.runAtLoad { SemanticStatusPill("RunAtLoad", systemImage: "play.fill", tone: .healthy) }
                                    if agent.keepAlive { SemanticStatusPill("KeepAlive", systemImage: "arrow.triangle.2.circlepath", tone: .neutral) }
                                    if agent.isDisabled { SemanticStatusPill("Disabled", systemImage: "pause.circle", tone: .neutral) }
                                }
                            }
                            Spacer(minLength: 4)
                            Button { store.revealLaunchAgentInFinder(agent) } label: {
                                Image(systemName: "arrow.up.forward.square").font(.system(size: 12)).foregroundStyle(WorkbenchPalette.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Reveal .plist in Finder")
                            .accessibilityLabel("Reveal \(agent.label) plist in Finder")
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(selected ? WorkbenchPalette.selection : (needsAttention ? WorkbenchPalette.coralSoft.opacity(0.45) : WorkbenchPalette.canvas))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    HairlineDivider()
                }
            }
        }
    }

    private func attributionInspector(for agent: LaunchAgentEntry) -> some View {
        let status = agent.binaryStatus
        let statusBadge: (label: String, icon: String, tone: WorkbenchStatusTone) = {
            switch status {
            case .verified: return ("Binary Verified", "checkmark.circle.fill", .healthy)
            case .missing: return ("Missing Executable", "exclamationmark.triangle.fill", .caution)
            case .notExecutable: return ("Not Executable", "exclamationmark.triangle.fill", .caution)
            case .unknown: return ("Target Unverified", "questionmark.circle.fill", .caution)
            case .unreadable: return ("Unreadable Plist", "xmark.octagon.fill", .danger)
            }
        }()

        let explanation: String = {
            switch status {
            case .verified:
                return "The target executable exists on disk and has executable permissions (+x). Removing active helper agents without an app's own uninstaller can break background sync or updates, so this view stays strictly read-only."
            case .missing:
                return agent.statusDetail
                    ?? "The executable referenced by this .plist could not be found on disk. It often belongs to a previously removed application or updater helper. Reveal the .plist in Finder to inspect before moving manually."
            case .notExecutable:
                return agent.statusDetail
                    ?? "The referenced target file exists on disk but does not have executable permissions (+x), so launchd cannot execute it directly."
            case .unknown:
                return agent.statusDetail
                    ?? "The target executable path is relative or restricted by permissions and could not be verified as an executable binary."
            case .unreadable:
                return agent.statusDetail
                    ?? "This property list file could not be read or parsed (malformed plist or insufficient permissions). Reveal the file in Finder to inspect its integrity manually."
            }
        }()

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(agent.label).workbenchTitle()
                        Text("\(agent.scope) LaunchAgent").workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                    }
                    Spacer()
                    SemanticStatusPill(statusBadge.label, systemImage: statusBadge.icon, tone: statusBadge.tone)
                }

                WorkbenchSurfaceCard(
                    padding: 12,
                    fill: status == .unreadable
                        ? WorkbenchPalette.coralSoft
                        : (status == .missing ? WorkbenchPalette.amberSoft : WorkbenchPalette.surface)
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Attribution & Status Explanation").workbenchSection()
                        Text(explanation)
                            .workbenchCaption(tint: WorkbenchPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
                    VStack(alignment: .leading, spacing: 8) {
                        detailField("Plist Location", value: agent.plistPath)
                        HairlineDivider()
                        detailField("Referenced Executable", value: agent.program ?? "Not specified or unreadable in plist")
                        HairlineDivider()
                        detailField("Launch Policy", value: "RunAtLoad: \(agent.runAtLoad ? "Yes" : "No") · KeepAlive: \(agent.keepAlive ? "Yes" : "No") · Disabled: \(agent.isDisabled ? "Yes" : "No")")
                    }
                }

                Button { store.revealLaunchAgentInFinder(agent) } label: {
                    Label("Reveal .plist in Finder", systemImage: "arrow.up.forward.square")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(WorkbenchPalette.onAction)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(WorkbenchPalette.actionFill, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .background(WorkbenchPalette.surface.opacity(0.45))
    }

    private func statusSymbol(for status: LaunchAgentBinaryStatus) -> String {
        switch status {
        case .verified: return "bolt.horizontal.circle"
        case .missing, .notExecutable: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle.fill"
        case .unreadable: return "xmark.octagon.fill"
        }
    }

    private func statusTint(for status: LaunchAgentBinaryStatus) -> Color {
        switch status {
        case .verified: return WorkbenchPalette.secondary
        case .missing, .notExecutable, .unknown: return WorkbenchPalette.amber
        case .unreadable: return WorkbenchPalette.coral
        }
    }

    private func detailField(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
            Text(value).workbenchPath(lineLimit: 3).textSelection(.enabled)
        }
    }
}
