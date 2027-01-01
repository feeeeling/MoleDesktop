import SwiftUI
import MoleDesktopCore

enum HUDDetailPresentationMode: Sendable, Equatable {
    case sideBySide
    case inlineDrawer
}

extension HUDDetailPage {
    var systemImage: String {
        switch self {
        case .cpuAndProcesses: return "cpu"
        case .memory: return "memorychip"
        case .network: return "network"
        case .diskIO: return "internaldrive"
        case .thermalAndFan: return "fanblades.fill"
        case .audio: return "speaker.wave.2.fill"
        case .networkBluetooth: return "wifi"
        case .powerBattery: return "bolt.batteryblock.fill"
        case .moleQuickClean: return "sparkles"
        case .hudSettings: return "slider.horizontal.3"
        }
    }

    var glyphTone: PrismGlyphTone {
        switch self {
        case .cpuAndProcesses, .memory, .diskIO:
            return .data
        case .network, .networkBluetooth:
            return .connection
        case .thermalAndFan, .powerBattery:
            return .system
        case .audio, .moleQuickClean, .hudSettings:
            return .settings
        }
    }
}

/// Secondary detail container for the Floating Control Center.
/// Renders either as a 344pt side-by-side pane or an inline 372pt drawer, dispatching cleanly
/// to the frozen Worker B & Worker C detail view signatures.
struct HUDDetailHostView: View {
    let state: AppState
    let page: HUDDetailPage
    let mode: HUDDetailPresentationMode
    let onClose: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var hostTempUnitNamespace

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            detailHeader
            HairlineDivider()
            ScrollView(.vertical, showsIndicators: false) {
                detailContent
                    .environment(\.hudDetailHeaderHostedExternally, true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(
            width: mode == .sideBySide ? HUDLayoutMetrics.detailColumnWidth : HUDLayoutMetrics.primaryColumnWidth
        )
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(
            (mode == .sideBySide && !hudUsesLiquidGlass)
                ? theme.inkPrimary.opacity(theme.isDark ? 0.03 : 0.018)
                : Color.clear
        )
        .animation(WorkbenchMotion.stageTransition(reduceMotion: suppressMotion), value: page)
    }

    private var resolvedHeaderTitle: String {
        if page == .powerBattery && !state.systemControls.power.hasBattery {
            return l10n.tr("电源与运行详情", "Power & Runtime")
        }
        return page.title(l10n.resolved)
    }

    private var detailHeader: some View {
        HStack(spacing: 8) {
            if mode == .inlineDrawer {
                Button(action: onClose) {
                    HStack(spacing: 3.5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(l10n.tr("返回", "Back"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: 7,
                        horizontalPadding: 8,
                        height: 24,
                        surface: .block
                    )
                )
                .help(l10n.tr("返回控制中心主页", "Return to Control Center"))
            } else {
                HUDNeutralIconPlate(systemImage: page.systemImage, size: 22, iconSize: 10.5)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(resolvedHeaderTitle)
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            contextualHeaderAccessory

            if mode == .sideBySide {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(PrismIconButtonStyle(size: 24, cornerRadius: 7, isActive: false))
                .help(L10n.close(l10n.resolved))
                .accessibilityLabel(L10n.close(l10n.resolved))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var contextualHeaderAccessory: some View {
        switch page {
        case .cpuAndProcesses, .memory, .network, .diskIO:
            HStack(spacing: 4.5) {
                PrismPulseIndicator(
                    color: theme.primaryFill,
                    size: 5.5,
                    isActive: !suppressMotion
                )
                Text(l10n.tr("实时", "Live"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.inkTertiary)
            }
            .padding(.trailing, 2)

        case .thermalAndFan:
            let unit = state.hudPreferences.temperatureUnit
            HStack(spacing: 2) {
                ForEach(TemperatureUnit.allCases) { option in
                    let selected = unit == option
                    let pill = Capsule(style: .continuous)
                    Button {
                        withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                            state.hudPreferences.temperatureUnit = option
                        }
                    } label: {
                        Text(option.symbol)
                            .font(.system(size: 9.8, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background {
                                if selected {
                                    pill
                                        .fill(glass.elevatedChipFill)
                                        .overlay(pill.strokeBorder(glass.wellStroke, lineWidth: 0.5))
                                        .matchedGeometryEffect(id: "hudHostTempUnitToggle", in: hostTempUnitNamespace)
                                }
                            }
                            .contentShape(pill)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(glass.recessedTrackFill, in: Capsule(style: .continuous))

        case .audio:
            Button {
                state.systemControls.refreshAudioNow()
                state.audioRouting.refreshActiveAudioApps(reconcileIfEnabled: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 24, cornerRadius: 7))
            .help(L10n.refresh(l10n.resolved))

        case .networkBluetooth, .powerBattery:
            Button {
                Task { await state.systemControls.refreshAll() }
            } label: {
                if state.systemControls.isRefreshing {
                    PrismScanningRing(size: 12, lineWidth: 1.6)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .buttonStyle(PrismIconButtonStyle(size: 24, cornerRadius: 7))
            .disabled(state.systemControls.isRefreshing)
            .help(L10n.refresh(l10n.resolved))

        case .moleQuickClean:
            Button {
                Task { await state.systemControls.refreshTrashStatus() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 24, cornerRadius: 7))
            .help(L10n.refresh(l10n.resolved))

        case .hudSettings:
            EmptyView()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch page {
        case .cpuAndProcesses, .memory, .network, .diskIO:
            HUDHardwareDetailView(state: state, page: page)
        case .thermalAndFan:
            HUDThermalFanDetailView(state: state)
        case .audio:
            HUDAudioDetailView(state: state)
        case .networkBluetooth:
            HUDNetworkBluetoothDetailView(state: state)
        case .powerBattery:
            HUDPowerBatteryDetailView(state: state)
        case .moleQuickClean:
            HUDQuickCleanDetailView(state: state)
        case .hudSettings:
            HUDPreferencesDetailView(state: state)
        }
    }
}
