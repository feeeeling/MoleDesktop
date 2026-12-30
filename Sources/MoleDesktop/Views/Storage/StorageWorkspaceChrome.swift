import SwiftUI
import AppKit
import MoleDesktopCore

/// Shared D1 unified Storage sub-mode header bar (`Caches` · `Installers` · `Build Artifacts` · `Disk Map`).
/// Rendered once at the top of both `CleanView` and `AnalyzeView` so tab switches never duplicate headers.
struct StorageSubTabBar<Trailing: View>: View {
    @Binding var selectedTab: StorageWorkspaceTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredTab: StorageWorkspaceTab?
    @ViewBuilder let trailing: () -> Trailing

    init(
        selectedTab: Binding<StorageWorkspaceTab>,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self._selectedTab = selectedTab
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(StorageWorkspaceTab.allCases) { tab in
                    tabButton(tab)
                }
            }
            .padding(2)
            .background(
                WorkbenchPalette.inset,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )

            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16)
        .frame(height: WorkbenchMetrics.toolbarHeight)
        .background(WorkbenchPalette.surface)
    }

    private func tabButton(_ tab: StorageWorkspaceTab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                Text(tab.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? WorkbenchPalette.accentText : WorkbenchPalette.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isSelected ? WorkbenchPalette.canvas : (isHovered ? WorkbenchPalette.surface.opacity(0.6) : .clear),
                in: shape
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: reduceMotion)) {
                hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
            }
        }
        .help(tab.directShortcutDisplay.map { "\(tab.title) (\($0))" } ?? tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Non-silent structured feedback banner powered by `WorkbenchFeedbackBanner` & `WorkbenchPalette`.
/// Supports expandable full list of partial failure reasons with capped scrollable height (`R3-08`, `R3-14`).
struct StorageFeedbackBannerView: View {
    let banner: WorkbenchFeedbackBanner
    let onDismiss: () -> Void

    @State private var showAllDetails = false

    private var tone: (icon: String, fg: Color, bg: Color) {
        switch banner.tone {
        case .success:
            return ("checkmark.circle.fill", WorkbenchPalette.accentText, WorkbenchPalette.accentSoft)
        case .warning:
            return ("exclamationmark.triangle.fill", WorkbenchPalette.amber, WorkbenchPalette.amberSoft)
        case .error:
            return ("xmark.octagon.fill", WorkbenchPalette.coral, WorkbenchPalette.coralSoft)
        case .info:
            return ("info.circle.fill", WorkbenchPalette.secondary, WorkbenchPalette.inset)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let hasMultipleDetails = banner.details.count > 1

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tone.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tone.fg)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(banner.message)
                        .workbenchBody(weight: .medium)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = banner.detail, !detail.isEmpty, !showAllDetails {
                        Text(detail)
                            .workbenchCaption(tint: WorkbenchPalette.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 8)

                if hasMultipleDetails {
                    Button(showAllDetails ? "Hide Details" : "Show All (\(banner.details.count))") {
                        showAllDetails.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tone.fg)
                }

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.muted)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Dismiss receipt")
                .accessibilityLabel("Dismiss message")
            }

            if showAllDetails && !banner.details.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(banner.details.enumerated()), id: \.offset) { idx, reason in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(idx + 1).")
                                    .workbenchCaption(weight: .semibold, tint: tone.fg)
                                    .frame(width: 20, alignment: .trailing)
                                Text(reason)
                                    .workbenchCaption(tint: WorkbenchPalette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 116)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tone.bg, in: shape)
        .overlay(shape.strokeBorder(tone.fg.opacity(0.3), lineWidth: 1))
    }
}

/// Independent persistent Trash execution receipt consumer (`R3-08`).
/// Directly displays `lastTrashReport` & `lastTrashPlanID` (moved, pre-blocked/failed, and cancelled/unprocessed
/// entries) independently of summary banners and automatic post-Trash rescans.
struct StorageLastTrashReceiptView: View {
    let planID: UUID?
    let source: CleanPlanSource?
    let report: TrashBatchExecutionReport
    let wasCancelled: Bool
    let unprocessedPaths: [String]
    let onDismiss: () -> Void

    @State private var isExpanded = false

    private var shortPlanTag: String {
        planID.map { String($0.uuidString.prefix(8)) } ?? "Receipt"
    }

    private var toneColor: Color {
        if !report.failureReasons.isEmpty || wasCancelled {
            return WorkbenchPalette.amber
        }
        return WorkbenchPalette.accentText
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let trashedItems = report.outcomes.filter(\.didMoveToTrash)
        let failedReasons = report.failureReasons

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: failedReasons.isEmpty && !wasCancelled ? "doc.text.magnifyingglass" : "exclamationmark.bubble.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(toneColor)

                Text("Last Trash Receipt · \(source?.rawValue ?? "Storage") #\(shortPlanTag)")
                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)

                Text("Moved \(trashedItems.count) (\(ByteFormatting.format(report.freedBytes)))")
                    .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)

                if !failedReasons.isEmpty {
                    SemanticStatusPill("\(failedReasons.count) Blocked/Failed", systemImage: "exclamationmark.triangle.fill", tone: .caution)
                }
                if wasCancelled && !unprocessedPaths.isEmpty {
                    SemanticStatusPill("\(unprocessedPaths.count) Unprocessed", systemImage: "stop.circle", tone: .neutral)
                }

                Spacer(minLength: 8)

                Button(isExpanded ? "Hide Receipt" : "Inspect Receipt") {
                    isExpanded.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(toneColor)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.muted)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("Dismiss receipt details")
                .accessibilityLabel("Dismiss last trash receipt")
            }

            if isExpanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(trashedItems.enumerated()), id: \.offset) { _, outcome in
                            HStack(spacing: 6) {
                                Text("Moved")
                                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.accentText)
                                    .frame(width: 58, alignment: .leading)
                                Text(outcome.path)
                                    .workbenchPath(lineLimit: 1)
                            }
                        }
                        ForEach(Array(failedReasons.enumerated()), id: \.offset) { _, reason in
                            HStack(alignment: .top, spacing: 6) {
                                Text("Blocked")
                                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.amber)
                                    .frame(width: 58, alignment: .leading)
                                Text(reason)
                                    .workbenchCaption(tint: WorkbenchPalette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        ForEach(Array(unprocessedPaths.enumerated()), id: \.offset) { _, path in
                            HStack(spacing: 6) {
                                Text("Skipped")
                                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                                    .frame(width: 58, alignment: .leading)
                                Text(path)
                                    .workbenchPath(lineLimit: 1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(WorkbenchPalette.surface, in: shape)
        .overlay(shape.strokeBorder(WorkbenchPalette.hairlineSubtle, lineWidth: 1))
    }
}

/// Pure AppKit path helpers for Storage workspaces.
enum StoragePathActions {
    @MainActor
    static func revealInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.open(parent)
            }
        }
    }

    @MainActor
    static func copyPath(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }
}
