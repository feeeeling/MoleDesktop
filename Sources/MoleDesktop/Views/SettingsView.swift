import AppKit
import SwiftUI
import MoleDesktopCore

/// MoleDesktop v2.0 Embedded Studio Settings Workspace inside the main `1120 × 740` window:
/// - Floating `220pt` rounded frosted-glass navigation island (zero hard edge-to-edge lines)
/// - Spacious right grouped-card content canvas (`16pt` inter-column gap, `20pt` outer canvas margins)
/// - Live synchronized theme & locale updates across the entire top bar and workbench with zero window popups
struct SettingsView: View {
    let state: AppState
    let initialSection: SettingsSection?

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var indicatorNamespace
    @State private var selectedSection: SettingsSection
    @State private var hoveredSection: SettingsSection?
    @State private var sectionTransitionDirection: Int = 1
    @State private var resetIconSpinDegrees: Double = 0

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    init(state: AppState, initialSection: SettingsSection? = nil) {
        self.state = state
        self.initialSection = initialSection
        self._selectedSection = State(initialValue: initialSection ?? state.selectedSettingsSection)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            leftSidebarIsland
                .frame(width: 220)
                .frame(maxHeight: .infinity)

            rightContentPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .background(theme.page)
        .onAppear {
            if let initialSection {
                selectedSection = initialSection
            } else {
                selectedSection = state.selectedSettingsSection
            }
            state.softwareMaintenance.reloadProtectionAndScanConfig()
        }
        .onDisappear {
            hoveredSection = nil
        }
        .onChange(of: state.selectedSettingsSection) { _, newVal in
            if initialSection == nil && selectedSection != newVal {
                selectSection(newVal)
            }
        }
        .onChange(of: selectedSection) { _, newVal in
            state.selectedSettingsSection = newVal
        }
        .onKeyPress(.upArrow) {
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(delta: 1)
            return .handled
        }
    }

    private var leftSidebarIsland: some View {
        let isEngineAvailable = state.softwareMaintenance.environmentInfo.isAvailable

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                PrismGlyphBadge("gearshape.fill", tone: .settings, size: 26, iconSize: 12.5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(l10n.tr("偏好设置", "Preferences"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    Text(l10n.tr("外观、语言与安全策略", "Appearance, Locale & Safety"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.inkTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .padding(.bottom, 10)

            ForEach(SettingsSection.allCases) { section in
                sidebarRow(section)
            }

            Spacer(minLength: 8)

            HairlineDivider()
                .padding(.horizontal, 6)
                .padding(.bottom, 6)

            // Engine Health Compact Readout
            HStack(spacing: 7) {
                PrismPulseIndicator(
                    color: isEngineAvailable ? theme.successFill : theme.warningFill,
                    size: 6.5,
                    isActive: isEngineAvailable && !isOffscreenCapture
                )
                Text(
                    isEngineAvailable
                        ? "Mole v\(state.softwareMaintenance.environmentInfo.version)"
                        : l10n.tr("未检测到引擎", "Engine Unavailable")
                )
                .font(.system(size: 10.8, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.inkSecondary)
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)

            // Quick Return to Workbench Button
            Button {
                withAnimation(WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion)) {
                    state.navigation.closeSettings()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(l10n.tr("返回工作台", "Back to Workbench"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer(minLength: 4)
                    KeycapHint("Esc")
                }
                .foregroundStyle(theme.inkSecondary)
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: 9,
                    horizontalPadding: 10,
                    height: 32,
                    surface: .block
                )
            )
        }
        .padding(12)
        .prismGlassSurface(
            cornerRadius: MeridianMetrics.heroCardRadius,
            tintOpacity: theme.isDark ? 0.78 : 0.86,
            rimColor: theme.cardOpticalStroke
        )
        .prismShadow(.elevatedCard)
    }

    private func sidebarRow(_ section: SettingsSection) -> some View {
        let isSelected = selectedSection == section
        let isHovered = hoveredSection == section
        let rowShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return Button {
            selectSection(section)
        } label: {
            HStack(spacing: 9) {
                // 3×16pt Animated Theme Selection Capsule Indicator
                ZStack {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(theme.primaryFill)
                            .frame(width: 3, height: 16)
                            .matchedGeometryEffect(id: "settingsSidebarIndicator", in: indicatorNamespace)
                    } else {
                        Color.clear.frame(width: 3, height: 16)
                    }
                }
                .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: selectedSection)

                PrismGlyphBadge(section.systemImage, tone: section.glyphTone, size: 24, iconSize: 11.5)

                ZStack(alignment: .leading) {
                    Text(section.title(l10n.resolved))
                        .font(.system(size: 12.6, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(section.title(l10n.resolved))
                        .font(.system(size: 12.6, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? theme.inkPrimary : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 38)
            .background(
                isSelected ? theme.sidebarSelectionFill : (isHovered ? theme.hoverFill : .clear),
                in: rowShape
            )
            .overlay(
                rowShape.strokeBorder(
                    isSelected
                        ? theme.primaryFill.opacity(0.22)
                        : (isHovered ? theme.cardOpticalStroke : .clear),
                    lineWidth: 0.75
                )
            )
            .contentShape(rowShape)
            .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: isHovered)
            .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: isSelected)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                hoveredSection = hovering ? section : (hoveredSection == section ? nil : hoveredSection)
            }
        }
        .onDisappear {
            if hoveredSection == section { hoveredSection = nil }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var sectionContentTransition: AnyTransition {
        guard !effectiveReduceMotion else { return .opacity }
        let dy = CGFloat(sectionTransitionDirection) * 8
        return .asymmetric(
            insertion: .offset(y: dy).combined(with: .opacity),
            removal: .offset(y: -dy).combined(with: .opacity)
        )
    }

    private var sectionTitleTransition: AnyTransition {
        guard !effectiveReduceMotion else { return .opacity }
        let dy = CGFloat(sectionTransitionDirection) * 4
        return .asymmetric(
            insertion: .offset(y: dy).combined(with: .opacity),
            removal: .offset(y: -dy).combined(with: .opacity)
        )
    }

    private var rightContentPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    ZStack(alignment: .leading) {
                        Text(selectedSection.title(l10n.resolved))
                            .font(.system(size: 18, weight: .bold))
                            .tracking(-0.2)
                            .foregroundStyle(theme.inkPrimary)
                            .id(selectedSection)
                            .transition(sectionTitleTransition)
                    }
                    .animation(WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion), value: selectedSection)

                    Spacer()

                    if selectedSection == .appearance {
                        Button {
                            if !effectiveReduceMotion {
                                withAnimation(WorkbenchMotion.dataMeter(reduceMotion: false)) {
                                    resetIconSpinDegrees -= 360
                                }
                            }
                            withAnimation(WorkbenchMotion.themeCrossfade(reduceMotion: effectiveReduceMotion)) {
                                state.theme.resetToDefaults()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 11, weight: .semibold))
                                    .rotationEffect(.degrees(resetIconSpinDegrees))
                                Text(l10n.tr("恢复默认主题", "Reset Theme"))
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 8,
                                horizontalPadding: 10,
                                height: 26,
                                surface: .card
                            )
                        )
                        .transition(
                            effectiveReduceMotion
                                ? .opacity
                                : .opacity.combined(with: .scale(scale: 0.94))
                        )
                    }
                }
                .frame(height: 28)
                .padding(.top, 2)
                .animation(WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion), value: selectedSection)

                ZStack(alignment: .topLeading) {
                    sectionContent(for: selectedSection)
                        .id(selectedSection)
                        .transition(sectionContentTransition)
                }
                .animation(WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion), value: selectedSection)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func sectionContent(for section: SettingsSection) -> some View {
        switch section {
        case .general:
            GeneralMenuBarSettingsTab(state: state, section: .general)
        case .appearance:
            AppearanceThemeSettingsTab(state: state)
        case .menuBar:
            GeneralMenuBarSettingsTab(state: state, section: .menuBar)
        case .safety:
            ProtectionRulesSettingsTab(store: state.softwareMaintenance)
        case .history:
            HistoryEngineSettingsTab(store: state.softwareMaintenance)
        case .about:
            ProjectScanRootsSettingsTab(state: state, store: state.softwareMaintenance)
        }
    }

    private func selectSection(_ newSection: SettingsSection) {
        guard newSection != selectedSection else { return }
        let all = SettingsSection.allCases
        if let oldIdx = all.firstIndex(of: selectedSection),
           let newIdx = all.firstIndex(of: newSection) {
            sectionTransitionDirection = newIdx >= oldIdx ? 1 : -1
        }
        withAnimation(WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion)) {
            selectedSection = newSection
        }
    }

    private func moveSelection(delta: Int) {
        let all = SettingsSection.allCases
        guard let idx = all.firstIndex(of: selectedSection) else { return }
        let next = (idx + delta + all.count) % all.count
        selectSection(all[next])
    }
}
