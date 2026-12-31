import SwiftUI
import MoleDesktopCore

/// Visual risk polarity for the primary commit button in SafeCollectorBar / WorkbenchStagingBar.
public enum WorkbenchCommitTone: Sendable {
    /// Reversible Trash-First action (Theme Primary).
    case safeTrash
    /// Full application uninstall including `.app` bundle (Independent Danger Coral).
    case destructiveUninstall

    func fill(in theme: MeridianPaletteTokens) -> Color {
        self == .safeTrash ? theme.primaryFill : theme.dangerFill
    }

    func foreground(in theme: MeridianPaletteTokens) -> Color {
        self == .safeTrash ? theme.onPrimaryFill : theme.onDangerFill
    }
}

/// Floating Meridian × Prism Safe Collector Bar (Spec §2.4):
/// - 58pt superellipse (`R=14 .continuous`), frosted glass whitelist + `primary @ 20%` rim + `dockShadows`.
/// - 4 zones: tray glyph + `.contentTransition(.numericText())` headline, proportional color ribbon + safety subtitle
///   (or hidden-by-filter amber pill), contextual secondary action/menu, and tactile primary commit button.
public struct SafeCollectorBar<SecondaryMenu: View>: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var hasAppeared = false

    private let headline: String
    private let sizeText: String
    private let safetySubtitle: String
    private let segments: [(Double, Color)]
    private let hiddenSelectedCount: Int
    private let onShowSelected: (() -> Void)?
    private let primaryTitle: String
    private let commitTone: WorkbenchCommitTone
    private let canCommit: Bool
    private let onCommit: () -> Void
    private let secondaryMenu: SecondaryMenu

    public init(
        headline: String,
        sizeText: String,
        safetySubtitle: String,
        segments: [(Double, Color)] = [],
        hiddenSelectedCount: Int = 0,
        onShowSelected: (() -> Void)? = nil,
        primaryTitle: String,
        commitTone: WorkbenchCommitTone = .safeTrash,
        canCommit: Bool = true,
        onCommit: @escaping () -> Void,
        @ViewBuilder secondaryMenu: () -> SecondaryMenu
    ) {
        self.headline = headline
        self.sizeText = sizeText
        self.safetySubtitle = safetySubtitle
        self.segments = segments
        self.hiddenSelectedCount = max(0, hiddenSelectedCount)
        self.onShowSelected = onShowSelected
        self.primaryTitle = primaryTitle
        self.commitTone = commitTone
        self.canCommit = canCommit
        self.onCommit = onCommit
        self.secondaryMenu = secondaryMenu()
    }

    public var body: some View {
        let badgeBg = commitTone == .destructiveUninstall ? theme.dangerSoft : theme.primarySoft
        let badgeFg = commitTone == .destructiveUninstall ? theme.dangerInk : theme.primaryInk

        let settled = hasAppeared || reduceMotion || isOffscreenCapture
        return HStack(spacing: 12) {
            // Zone 1: Collector Tray Icon
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(badgeBg)
                    .frame(width: 36, height: 36)
                Image(systemName: commitTone == .destructiveUninstall ? "trash.fill" : "tray.and.arrow.down.fill")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(badgeFg)
            }
            .animation(WorkbenchMotion.themeCrossfade(reduceMotion: reduceMotion), value: commitTone == .destructiveUninstall)

            // Zone 2: Live Reconciliation Headline + Proportional Ribbon / Hidden Warning
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(headline)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                    if !sizeText.isEmpty {
                        Text(sizeText)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(commitTone == .destructiveUninstall ? theme.dangerInk : theme.primaryInk)
                            .contentTransition(.numericText())
                            .fixedSize()
                    }
                }
                .frame(height: 18, alignment: .leading)
                .animation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion), value: headline)
                .animation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion), value: sizeText)

                Group {
                    if hiddenSelectedCount > 0 {
                        HStack(spacing: 6) {
                            SemanticStatusPill(
                                l10n.tr(
                                    "另有 \(hiddenSelectedCount) 项已选被筛选隐藏",
                                    "\(hiddenSelectedCount) selected hidden by filter"
                                ),
                                systemImage: "eye.slash",
                                tone: .caution
                            )
                            if let onShowSelected {
                                Button(action: onShowSelected) {
                                    Text(l10n.tr("显示全部已选", "Show Selected"))
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 8, verticalPadding: 3))
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            if !segments.isEmpty {
                                collectorRibbon
                            }
                            Text(safetySubtitle)
                                .font(.system(size: 10.8, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(theme.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .frame(height: 20, alignment: .leading)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            // Zone 3: Contextual Secondary Menu/Action
            secondaryMenu

            // Zone 4: Tactile Primary Commit Button
            Button(action: onCommit) {
                HStack(spacing: 6) {
                    Image(systemName: commitTone == .destructiveUninstall ? "trash.fill" : "trash")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(primaryTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }
                .frame(minWidth: 162)
            }
            .buttonStyle(
                PrismPrimaryButtonStyle(
                    tone: commitTone,
                    cornerRadius: 9,
                    horizontalPadding: 14,
                    height: 36
                )
            )
            .disabled(!canCommit)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .frame(height: MeridianMetrics.collectorBarHeight)
        .prismGlassSurface(
            cornerRadius: MeridianMetrics.cardRadius,
            tintOpacity: theme.isDark ? 0.84 : 0.88,
            rimColor: commitTone == .destructiveUninstall
                ? theme.dangerInk.opacity(0.24)
                : theme.primaryFill.opacity(0.22)
        )
        .prismShadow(.floatingDock)
        .offset(y: settled ? 0 : 10)
        .scaleEffect(settled ? 1.0 : 0.985)
        .opacity(settled ? 1.0 : 0.0)
        .transition(
            reduceMotion
                ? .opacity
                : .move(edge: .bottom).combined(with: .opacity)
        )
        .onAppear {
            if reduceMotion || isOffscreenCapture {
                hasAppeared = true
            } else if !hasAppeared {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: false)) {
                    hasAppeared = true
                }
            }
        }
    }

    private var collectorRibbon: some View {
        let active = segments.enumerated().filter { $0.element.0 > 0 }
        let total = max(active.reduce(0.0) { $0 + $1.element.0 }, 0.001)
        let ribbonSignature = active.map { "\(Int($0.element.0.rounded()))" }.joined(separator: "-")

        return GeometryReader { proxy in
            let w = proxy.size.width
            let gap: CGFloat = 2
            let usable = max(0, w - CGFloat(max(0, active.count - 1)) * gap)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(theme.inset)

                HStack(spacing: gap) {
                    ForEach(active, id: \.offset) { item in
                        let segW = max(3, usable * CGFloat(item.element.0 / total))
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(item.element.1)
                            .frame(width: segW, height: proxy.size.height)
                    }
                }
                .animation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion), value: ribbonSignature)
            }
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
        .frame(width: 112, height: 6)
        .accessibilityHidden(true)
    }
}

public extension SafeCollectorBar where SecondaryMenu == EmptyView {
    init(
        headline: String,
        sizeText: String,
        safetySubtitle: String,
        segments: [(Double, Color)] = [],
        hiddenSelectedCount: Int = 0,
        onShowSelected: (() -> Void)? = nil,
        primaryTitle: String,
        commitTone: WorkbenchCommitTone = .safeTrash,
        canCommit: Bool = true,
        onCommit: @escaping () -> Void
    ) {
        self.init(
            headline: headline,
            sizeText: sizeText,
            safetySubtitle: safetySubtitle,
            segments: segments,
            hiddenSelectedCount: hiddenSelectedCount,
            onShowSelected: onShowSelected,
            primaryTitle: primaryTitle,
            commitTone: commitTone,
            canCommit: canCommit,
            onCommit: onCommit,
            secondaryMenu: { EmptyView() }
        )
    }
}

/// Backward-compatible wrapper rendering the floating `SafeCollectorBar` with comfortable floating margins.
public struct WorkbenchStagingBar<SecondaryMenu: View>: View {
    @Environment(LocalizationStore.self) private var l10n
    private let summaryText: String
    private let sizeText: String
    private let safetySubtitle: String?
    private let segments: [(Double, Color)]
    private let hiddenSelectedCount: Int
    private let onShowSelected: (() -> Void)?
    private let primaryTitle: String
    private let commitTone: WorkbenchCommitTone
    private let canCommit: Bool
    private let onCommit: () -> Void
    private let secondaryMenu: SecondaryMenu

    public init(
        summaryText: String,
        sizeText: String,
        safetySubtitle: String? = nil,
        segments: [(Double, Color)] = [],
        hiddenSelectedCount: Int = 0,
        onShowSelected: (() -> Void)? = nil,
        primaryTitle: String,
        commitTone: WorkbenchCommitTone = .safeTrash,
        canCommit: Bool = true,
        onCommit: @escaping () -> Void,
        @ViewBuilder secondaryMenu: () -> SecondaryMenu
    ) {
        self.summaryText = summaryText
        self.sizeText = sizeText
        self.safetySubtitle = safetySubtitle
        self.segments = segments
        self.hiddenSelectedCount = hiddenSelectedCount
        self.onShowSelected = onShowSelected
        self.primaryTitle = primaryTitle
        self.commitTone = commitTone
        self.canCommit = canCommit
        self.onCommit = onCommit
        self.secondaryMenu = secondaryMenu()
    }

    public var body: some View {
        SafeCollectorBar(
            headline: summaryText,
            sizeText: sizeText,
            safetySubtitle: safetySubtitle ?? l10n.tr(
                "移至废纸篓（可随时还原）· 物理指纹与白名单校验已开启",
                "Reversible Trash-First mode · Inode & whitelist verified"
            ),
            segments: segments,
            hiddenSelectedCount: hiddenSelectedCount,
            onShowSelected: onShowSelected,
            primaryTitle: primaryTitle,
            commitTone: commitTone,
            canCommit: canCommit,
            onCommit: onCommit,
            secondaryMenu: { secondaryMenu }
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

public extension WorkbenchStagingBar where SecondaryMenu == EmptyView {
    init(
        summaryText: String,
        sizeText: String,
        safetySubtitle: String? = nil,
        segments: [(Double, Color)] = [],
        hiddenSelectedCount: Int = 0,
        onShowSelected: (() -> Void)? = nil,
        primaryTitle: String,
        commitTone: WorkbenchCommitTone = .safeTrash,
        canCommit: Bool = true,
        onCommit: @escaping () -> Void
    ) {
        self.init(
            summaryText: summaryText,
            sizeText: sizeText,
            safetySubtitle: safetySubtitle,
            segments: segments,
            hiddenSelectedCount: hiddenSelectedCount,
            onShowSelected: onShowSelected,
            primaryTitle: primaryTitle,
            commitTone: commitTone,
            canCommit: canCommit,
            onCommit: onCommit,
            secondaryMenu: { EmptyView() }
        )
    }
}

/// Unified right-inspector header.
public struct WorkbenchInspectorHeader<Diagnostics: View>: View {
    private let title: String
    private let subtitle: String
    private let subtitleHelp: String?
    private let badge: SemanticStatusPill?
    private let hasDiagnostics: Bool
    private let diagnostics: Diagnostics

    public init(
        title: String,
        subtitle: String,
        subtitleHelp: String? = nil,
        badge: SemanticStatusPill? = nil,
        hasDiagnostics: Bool = false,
        @ViewBuilder diagnostics: () -> Diagnostics
    ) {
        self.title = title
        self.subtitle = subtitle
        self.subtitleHelp = subtitleHelp
        self.badge = badge
        self.hasDiagnostics = hasDiagnostics
        self.diagnostics = diagnostics()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: 8) {
                    Text(title).workbenchTitle().lineLimit(1)
                    Spacer(minLength: 4)
                    if let badge { badge.fixedSize(horizontal: true, vertical: false) }
                }
                Text(subtitle)
                    .workbenchPath(lineLimit: 1)
                    .help(subtitleHelp ?? subtitle)
            }
            HairlineDivider()
            if hasDiagnostics {
                WorkbenchDiagnosticsDisclosure { diagnostics }
            }
        }
    }
}

public extension WorkbenchInspectorHeader where Diagnostics == EmptyView {
    init(title: String, subtitle: String, subtitleHelp: String? = nil, badge: SemanticStatusPill? = nil) {
        self.init(title: title, subtitle: subtitle, subtitleHelp: subtitleHelp, badge: badge, hasDiagnostics: false) { EmptyView() }
    }
}

/// Collapsed-by-default diagnostic disclosure placed at the bottom of Inspectors and Workbenches.
public struct WorkbenchDiagnosticsDisclosure<Content: View>: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @State private var isExpanded = false
    private let title: String?
    private let content: Content

    public init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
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
                Label(title ?? l10n.tr("诊断详情与原始日志", "Diagnostic Details"), systemImage: "doc.text.magnifyingglass")
                    .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
            }
            .tint(theme.inkTertiary)
        }
    }
}
