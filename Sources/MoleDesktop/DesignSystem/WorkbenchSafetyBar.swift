import SwiftUI

/// Visual risk polarity for the primary commit button in WorkbenchStagingBar.
public enum WorkbenchCommitTone: Sendable {
    /// Reversible Trash-First action (Emerald).
    case safeTrash
    /// Full application uninstall including .app bundle (Coral).
    case destructiveUninstall

    var fill: Color {
        self == .safeTrash ? WorkbenchPalette.actionFill : WorkbenchPalette.destructiveFill
    }

    var foreground: Color {
        self == .safeTrash ? WorkbenchPalette.onAction : WorkbenchPalette.onDestructive
    }
}

/// Bottom staging bar separating checked totals, hidden-by-filter warnings,
/// Trash-First primary commit, and isolated high-risk menus (e.g. Deep Clean).
public struct WorkbenchStagingBar<SecondaryMenu: View>: View {
    private let summaryText: String, sizeText: String, hiddenSelectedCount: Int
    private let onShowSelected: (() -> Void)?, primaryTitle: String, commitTone: WorkbenchCommitTone
    private let canCommit: Bool, onCommit: () -> Void, secondaryMenu: SecondaryMenu

    public init(
        summaryText: String, sizeText: String, hiddenSelectedCount: Int = 0,
        onShowSelected: (() -> Void)? = nil, primaryTitle: String,
        commitTone: WorkbenchCommitTone = .safeTrash, canCommit: Bool = true,
        onCommit: @escaping () -> Void, @ViewBuilder secondaryMenu: () -> SecondaryMenu
    ) {
        self.summaryText = summaryText; self.sizeText = sizeText
        self.hiddenSelectedCount = max(0, hiddenSelectedCount); self.onShowSelected = onShowSelected
        self.primaryTitle = primaryTitle; self.commitTone = commitTone
        self.canCommit = canCommit; self.onCommit = onCommit; self.secondaryMenu = secondaryMenu()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        VStack(spacing: 0) {
            HairlineDivider(.horizontal, emphasis: .strong)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(summaryText).workbenchBody(weight: .medium)
                        Text(sizeText).workbenchMonoMetric(.section, tint: WorkbenchPalette.ink)
                    }
                    if hiddenSelectedCount > 0 {
                        HStack(spacing: 6) {
                            SemanticStatusPill("\(hiddenSelectedCount) selected hidden by filter", systemImage: "eye.slash", tone: .caution)
                            if let onShowSelected {
                                Button("Show Selected", action: onShowSelected)
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(WorkbenchPalette.accentText)
                            }
                        }
                    }
                }
                Spacer(minLength: 8)
                secondaryMenu
                Button(action: onCommit) {
                    Text(primaryTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(canCommit ? commitTone.foreground : WorkbenchPalette.muted)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(canCommit ? commitTone.fill : WorkbenchPalette.inset, in: shape)
                }
                .buttonStyle(.plain)
                .disabled(!canCommit)
                .accessibilityHint(commitTone == .destructiveUninstall ? "Includes application bundle" : "Moves selected items to Trash")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: WorkbenchMetrics.stagingBarHeight)
            .background(WorkbenchPalette.surface)
        }
    }
}

public extension WorkbenchStagingBar where SecondaryMenu == EmptyView {
    init(
        summaryText: String,
        sizeText: String,
        hiddenSelectedCount: Int = 0,
        onShowSelected: (() -> Void)? = nil,
        primaryTitle: String,
        commitTone: WorkbenchCommitTone = .safeTrash,
        canCommit: Bool = true,
        onCommit: @escaping () -> Void
    ) {
        self.init(
            summaryText: summaryText, sizeText: sizeText,
            hiddenSelectedCount: hiddenSelectedCount, onShowSelected: onShowSelected,
            primaryTitle: primaryTitle, commitTone: commitTone,
            canCommit: canCommit, onCommit: onCommit, secondaryMenu: { EmptyView() }
        )
    }
}

/// Unified right .inspector header keeping primary metadata immediately below the title.
public struct WorkbenchInspectorHeader<Diagnostics: View>: View {
    @State private var showDiagnostics = false
    private let title: String, subtitle: String, badge: SemanticStatusPill?, hasDiagnostics: Bool
    private let diagnostics: Diagnostics

    public init(
        title: String,
        subtitle: String,
        badge: SemanticStatusPill? = nil,
        hasDiagnostics: Bool = false,
        @ViewBuilder diagnostics: () -> Diagnostics
    ) {
        self.title = title; self.subtitle = subtitle
        self.badge = badge; self.hasDiagnostics = hasDiagnostics; self.diagnostics = diagnostics()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).workbenchTitle().lineLimit(1)
                    Text(subtitle).workbenchPath(lineLimit: 1)
                }
                Spacer(minLength: 4)
                if let badge { badge.fixedSize(horizontal: true, vertical: false) }
            }
            HairlineDivider()
            if hasDiagnostics {
                WorkbenchDiagnosticsDisclosure { diagnostics }
            }
        }
    }
}

public extension WorkbenchInspectorHeader where Diagnostics == EmptyView {
    init(title: String, subtitle: String, badge: SemanticStatusPill? = nil) {
        self.init(title: title, subtitle: subtitle, badge: badge, hasDiagnostics: false) { EmptyView() }
    }
}

/// Collapsed-by-default diagnostic disclosure placed at the bottom of Inspectors and Workbenches.
public struct WorkbenchDiagnosticsDisclosure<Content: View>: View {
    @State private var isExpanded = false
    private let title: String
    private let content: Content

    public init(_ title: String = "Diagnostic Details", @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HairlineDivider()
                .padding(.bottom, 8)
            DisclosureGroup(isExpanded: $isExpanded) {
                content.padding(.top, 6)
            } label: {
                Label(title, systemImage: "doc.text.magnifyingglass")
                    .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
            }
            .tint(WorkbenchPalette.muted)
        }
    }
}

#Preview("Workbench Safety Bar") {
    VStack(spacing: 14) {
        WorkbenchInspectorHeader(
            title: "com.spotify.client",
            subtitle: "~/Library/Caches/com.spotify.client",
            badge: SemanticStatusPill("Trash", systemImage: "trash", tone: .healthy)
        ) { Text("Verified writable cache path · 1,180,000,000 B").workbenchDiagnosticCode() }
        .padding(.horizontal, 16)
        WorkbenchStagingBar(
            summaryText: "6 categories · 1,840 items", sizeText: "14.80 GB",
            hiddenSelectedCount: 2, onShowSelected: {},
            primaryTitle: "Move Selected to Trash (14.80 GB)", onCommit: {}
        ) {
            Menu("More") { Button("Deep Clean…", role: .destructive) {} }
                .menuStyle(.borderlessButton).fixedSize()
        }
    }
    .frame(width: 680).background(WorkbenchPalette.canvas)
}
