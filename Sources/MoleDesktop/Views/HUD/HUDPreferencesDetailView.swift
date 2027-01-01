import AppKit
import SwiftUI
import MoleDesktopCore

// MARK: - HUD Inline Preferences Detail View (`.hudSettings`)

/// Compact inline settings drawer inside the Floating Control Center allowing rapid
/// tweaking of panel material, open animation, hover/side-by-side behavior, typography weight,
/// quick-action grid geometry, and module visibility/ordering without leaving the HUD.
struct HUDPreferencesDetailView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally
    @Environment(\.hudDismissAction) private var dismissHUD

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var prefs: HUDPreferencesStore { state.hudPreferences }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeader
            }
            appearanceSection
            interactionTogglesSection
            quickGridSection
            modulesOrderSection
            openFullSettingsButton
        }
    }

    private var detailHeader: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                    state.hudTelemetry.selectDetailPage(nil)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .accessibilityLabel(l10n.tr("返回", "Back"))

            VStack(alignment: .leading, spacing: 1) {
                Text(l10n.tr("面板外观与模块", "HUD Preferences"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.inkPrimary)
                Text(l10n.tr("实时调整材质、交互与模块顺序", "Tune surface, behavior & module order"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
    }

    private var appearanceSection: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                Text(l10n.tr("面板材质", "Panel Material"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)

                HStack(spacing: 4) {
                    ForEach(HUDMaterialStyle.allCases) { material in
                        compactSegmentPill(
                            title: material.title(l10n.resolved),
                            isSelected: prefs.materialStyle == material
                        ) {
                            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                prefs.materialStyle = material
                            }
                        }
                    }
                }
                .padding(3)
                .background(glass.recessedTrackFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text(l10n.tr("打开动画", "Open Animation"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                    .padding(.top, 2)

                HStack(spacing: 3) {
                    ForEach(HUDOpenAnimationStyle.allCases) { anim in
                        compactSegmentPill(
                            title: anim.title(l10n.resolved),
                            isSelected: prefs.openAnimationStyle == anim
                        ) {
                            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                prefs.openAnimationStyle = anim
                            }
                        }
                    }
                }
                .padding(3)
                .background(glass.recessedTrackFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }

    private var interactionTogglesSection: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(spacing: 0) {
                inlineSwitchRow(
                    title: l10n.tr("悬停 0.3 秒自动展开", "Hover 0.3s to Open"),
                    subtitle: l10n.tr("指针停留在菜单栏图标时自动弹出", "Open panel on menu bar icon hover"),
                    isOn: Binding(
                        get: { prefs.hoverToOpenEnabled },
                        set: { prefs.hoverToOpenEnabled = $0 }
                    )
                )

                HairlineDivider().padding(.vertical, 7)

                inlineSwitchRow(
                    title: l10n.tr("并排显示二级详情", "Side-by-Side Details"),
                    subtitle: l10n.tr("在主面板侧边同步展开详情窗格", "Show detail pane alongside main HUD"),
                    isOn: Binding(
                        get: { prefs.sideBySideDetailsEnabled },
                        set: { prefs.sideBySideDetailsEnabled = $0 }
                    )
                )

                HairlineDivider().padding(.vertical, 7)

                inlineSwitchRow(
                    title: l10n.tr("面板文字加粗", "Bold Panel Text"),
                    subtitle: l10n.tr("增强小字号指标的可读对比度", "Boost legibility for compact metrics"),
                    isOn: Binding(
                        get: { prefs.boldPanelText },
                        set: { prefs.boldPanelText = $0 }
                    )
                )
            }
        }
    }

    private var quickGridSection: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                Text(l10n.tr("快捷操作网格", "Quick Actions Grid"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)

                HStack(spacing: 8) {
                    Text(l10n.tr("每行列数", "Columns"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach([2, 3, 4], id: \.self) { cols in
                            compactSegmentPill(
                                title: l10n.tr("\(cols) 列", "\(cols)"),
                                isSelected: prefs.quickActionColumns == cols
                            ) {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                    prefs.quickActionColumns = cols
                                }
                            }
                            .frame(minWidth: 38)
                        }
                    }
                    .padding(2.5)
                    .background(glass.recessedTrackFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                HStack(spacing: 8) {
                    Text(l10n.tr("磁贴高度", "Tile Height"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(HUDQuickActionTileHeight.allCases) { h in
                            compactSegmentPill(
                                title: h.title(l10n.resolved),
                                isSelected: prefs.quickActionTileHeight == h
                            ) {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                    prefs.quickActionTileHeight = h
                                }
                            }
                        }
                    }
                    .padding(2.5)
                    .background(glass.recessedTrackFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    private var modulesOrderSection: some View {
        let order = prefs.moduleOrder

        return PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(l10n.tr("模块显隐与排序", "Modules & Order"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Button(l10n.tr("恢复默认", "Reset")) {
                        withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                            prefs.resetModuleOrder()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.2, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)
                }

                VStack(spacing: 4) {
                    ForEach(Array(order.enumerated()), id: \.element.id) { index, module in
                        let enabled = prefs.isModuleEnabled(module)
                        HStack(spacing: 7) {
                            Toggle("", isOn: Binding(
                                get: { enabled },
                                set: { prefs.setModuleEnabled(module, $0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(WorkbenchCheckboxToggleStyle())

                            Image(systemName: module.systemImage)
                                .font(.system(size: 10.6, weight: .medium))
                                .foregroundStyle(enabled ? theme.inkSecondary : theme.inkTertiary)
                                .frame(width: 16)

                            Text(module.title(l10n.resolved))
                                .font(.system(size: 11, weight: enabled ? .semibold : .medium))
                                .foregroundStyle(enabled ? theme.inkPrimary : theme.inkTertiary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            HStack(spacing: 2) {
                                Button {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                        prefs.moveModule(module, toIndex: index - 1)
                                    }
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(index == 0 ? theme.inkTertiary.opacity(0.35) : theme.inkSecondary)
                                .disabled(index == 0)

                                Button {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                        prefs.moveModule(module, toIndex: index + 1)
                                    }
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(index == order.count - 1 ? theme.inkTertiary.opacity(0.35) : theme.inkSecondary)
                                .disabled(index == order.count - 1)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(
                            hudUsesLiquidGlass
                                ? glass.wellFill.opacity(enabled ? 1.0 : 0.55)
                                : theme.block.opacity(enabled ? 0.85 : 0.45),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                }
            }
        }
    }

    private var openFullSettingsButton: some View {
        Button {
            dismissHUD?()
            state.openSettings(section: .menuBar)
            openWindow(id: "main")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold))
                Text(l10n.tr("在主窗口打开完整设置", "Open Full Settings in Workbench"))
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 9, horizontalPadding: 11, height: 32, surface: .card))
    }

    private func inlineSwitchRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 11.4, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                Text(subtitle)
                    .font(.system(size: 9.8, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(theme.primaryFill)
                .controlSize(.small)
        }
    }

    private func compactSegmentPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.system(size: 10.2, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? theme.inkPrimary : theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 5)
                .padding(.vertical, 5)
                .background {
                    if isSelected {
                        shape
                            .fill(hudUsesLiquidGlass ? glass.elevatedChipFill : theme.card)
                            .overlay(shape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.85))
                            .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 2, y: 1)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}
