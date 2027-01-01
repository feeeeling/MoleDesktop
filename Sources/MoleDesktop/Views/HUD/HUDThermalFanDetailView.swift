import SwiftUI
import MoleDesktopCore

/// 352pt iFan-grade Thermal Sensors & 4-Mode Fan Control Detail View:
/// - Top bar with close/back button and instant °C / °F unit switcher
/// - Strictly capability-adaptive fan control section (`.fanless`, `.readOnly`, `.unavailable`, `.controllable`)
/// - 4-mode sliding control (System Auto / Max Cooling / Manual Sync-or-Independent Sliders / Custom Thermal Curve)
/// - Explicit two-step danger warning confirmation before enabling `allowFanStop = true` (0 RPM)
/// - Interactive live Temperature → Fan Speed curve preview canvas with current temp vertical marker & intersection
/// - Compact local whitelisted SMC helper lifecycle strip (status, install/update/uninstall, feedback banners)
/// - Full categorized collapsible temperature sensor list with miniature heat bars
struct HUDThermalFanDetailView: View {
    let state: AppState

    init(state: AppState) {
        self.state = state
    }

    private enum FanModeTab: String, CaseIterable, Identifiable {
        case auto
        case max
        case manual
        case curve

        var id: String { rawValue }

        func title(_ lang: ResolvedLanguage) -> String {
            switch self {
            case .auto: return lang == .zhHans ? "系统自动" : "Auto"
            case .max: return lang == .zhHans ? "最大强冷" : "Max"
            case .manual: return lang == .zhHans ? "手动定速" : "Manual"
            case .curve: return lang == .zhHans ? "温控曲线" : "Curve"
            }
        }

        static func from(_ mode: FanControlMode) -> FanModeTab {
            switch mode {
            case .systemAuto: return .auto
            case .maxSpeed: return .max
            case .manual: return .manual
            case .customCurve: return .curve
            }
        }
    }

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally

    @Namespace private var modeNamespace
    @Namespace private var unitNamespace

    @State private var selectedTab: FanModeTab = .auto
    @State private var syncManualFans: Bool = true
    @State private var manualSyncPercent: Double = 35
    @State private var perFanTargetRPM: [Int: Double] = [:]
    @State private var draftCurve: FanCurveRule = .balancedDefault
    @State private var showFanStopDangerConfirm: Bool = false
    @State private var expandedCategories: Set<ThermalSensorCategory> = [.cpu, .gpu, .ssd]
    @State private var hasInitializedDrafts: Bool = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var thermalFan: ThermalFanStore { state.thermalFan }
    private var snap: ThermalAndFanSnapshot { thermalFan.snapshot }
    private var unit: TemperatureUnit { state.hudPreferences.temperatureUnit }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeaderBar
            }
            fanControlSection
            if snap.capability.supportsControl {
                helperManagementCard
            }
            categorizedSensorsSection
        }
        .onAppear {
            syncLocalStateFromStore(initial: !hasInitializedDrafts)
            hasInitializedDrafts = true
        }
        .onChange(of: thermalFan.mode) { _, newMode in
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                selectedTab = FanModeTab.from(newMode)
            }
            if case .manual(let targets, let synced) = newMode {
                syncManualFans = synced
                perFanTargetRPM = targets
                if let firstFan = snap.fans.first, let target = targets[firstFan.index] {
                    let span = max(1.0, firstFan.maxRPM - firstFan.minRPM)
                    manualSyncPercent = min(100.0, max(0.0, ((target - firstFan.minRPM) / span) * 100.0))
                }
            }
        }
    }

    // MARK: - Top Bar with °C / °F Toggle

    private var detailHeaderBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                    state.hudTelemetry.selectDetailPage(nil)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .help(l10n.tr("关闭详情", "Close Details"))

            Text(l10n.tr("温度与风扇控制", "Thermal & Fan Control"))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)

            Spacer(minLength: 4)

            // °C / °F Instant Switcher Capsule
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
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(selected ? theme.onPrimaryFill : theme.inkSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background {
                                if selected {
                                    pill
                                        .fill(theme.primaryFill)
                                        .matchedGeometryEffect(id: "hudTempUnitToggle", in: unitNamespace)
                                }
                            }
                            .contentShape(pill)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(glass.recessedTrackFill, in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(glass.wellStroke, lineWidth: 0.67))
        }
        .frame(height: 26)
    }

    // MARK: - Capability-Adaptive Fan Control Section

    @ViewBuilder
    private var fanControlSection: some View {
        switch snap.capability {
        case .fanless:
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.successSoft)
                            .frame(width: 36, height: 36)
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.successInk)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l10n.tr("被动散热机型（无硬件风扇）", "Passive Cooling (Fanless Mac)"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.inkPrimary)
                        Text(
                            l10n.tr(
                                "当前 Mac 采用静音无风扇散热设计，无需调速控制。下方持续为您实时监测全量温度传感器。",
                                "This Mac uses silent passive cooling without hardware fans. Live multi-channel thermal sensors remain active below."
                            )
                        )
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .readOnly, .unavailable:
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "fanblades")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                        Text(l10n.tr("风扇监控（只读）", "Fan Monitor (Read-Only)"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.inkPrimary)
                        Spacer()
                    }

                    if !snap.fans.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(snap.fans) { fan in
                                fanReadingRow(fan)
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.inkTertiary)
                        Text(snap.capability.localizedDescription(l10n.resolved))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

        case .controllable:
            controllableFanPanel
        }
    }

    private var controllableFanPanel: some View {
        let trackShape = Capsule(style: .continuous)

        return PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 10) {
                // Header + Busy indicator
                HStack(spacing: 6) {
                    Image(systemName: "fanblades.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                    Text(l10n.tr("四档风扇控速", "4-Mode Fan Control"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    if thermalFan.isApplyingControl {
                        HStack(spacing: 4) {
                            PrismScanningRing(size: 12, lineWidth: 1.5)
                            Text(l10n.tr("应用中…", "Applying…"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.inkSecondary)
                        }
                    }
                }

                // 4-Mode Sliding Segmented Switcher
                HStack(spacing: 2) {
                    ForEach(FanModeTab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        let isMaxSelected = isSelected && tab == .max
                        let pill = Capsule(style: .continuous)
                        Button {
                            handleModeTabTap(tab)
                        } label: {
                            Text(tab.title(l10n.resolved))
                                .font(.system(size: 10.2, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(
                                    isMaxSelected
                                        ? theme.warningInk
                                        : (isSelected ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background {
                                    if isSelected {
                                        pill
                                            .fill(isMaxSelected ? theme.warningFill.opacity(theme.isDark ? 0.18 : 0.14) : glass.elevatedChipFill)
                                            .overlay(
                                                pill.strokeBorder(
                                                    isMaxSelected ? theme.warningInk.opacity(0.28) : glass.wellStroke,
                                                    lineWidth: 0.5
                                                )
                                            )
                                            .matchedGeometryEffect(id: "hudDetailFanModePill", in: modeNamespace)
                                    }
                                }
                                .contentShape(pill)
                        }
                        .buttonStyle(.plain)
                        .disabled(thermalFan.isApplyingControl)
                    }
                }
                .padding(2.5)
                .background(glass.recessedTrackFill, in: trackShape)
                .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: selectedTab)

                // Live Fan RPM Telemetry Rows
                VStack(spacing: 6) {
                    ForEach(snap.fans) { fan in
                        fanReadingRow(fan)
                    }
                }

                // Mode-Specific Controls
                switch selectedTab {
                case .auto:
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.successInk)
                        Text(
                            l10n.tr(
                                "当前由 macOS SMC 原生温控曲线接管，安静且安全。",
                                "Managed by macOS native SMC thermal control."
                            )
                        )
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                case .max:
                    HStack(spacing: 7) {
                        Image(systemName: "wind")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.warningInk)
                        Text(
                            l10n.tr(
                                "全速强冷已开启，适合编译、渲染或高负载游戏快速降温。",
                                "Maximum fan RPM engaged for heavy builds, rendering, or rapid cooldown."
                            )
                        )
                        .font(.system(size: 10.3, weight: .regular))
                        .foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.warningInk.opacity(theme.isDark ? 0.26 : 0.20), lineWidth: 0.65)
                    )

                case .manual:
                    manualControlSubpanel

                case .curve:
                    customCurveSubpanel
                }

                // Error / Status Feedback Banner
                if let err = thermalFan.lastError {
                    feedbackStrip(text: err, isError: true) {
                        thermalFan.lastError = nil
                    }
                } else if let msg = thermalFan.lastStatusMessage {
                    feedbackStrip(text: msg, isError: false) {
                        thermalFan.lastStatusMessage = nil
                    }
                }
            }
        }
    }

    private func handleModeTabTap(_ tab: FanModeTab) {
        withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
            selectedTab = tab
        }
        switch tab {
        case .auto:
            Task { await thermalFan.setSystemAuto() }
        case .max:
            Task { await thermalFan.setMaxSpeed() }
        case .manual:
            syncManualDraftsFromHardware()
        case .curve:
            draftCurve = thermalFan.curveRule
        }
    }

    private func fanReadingRow(_ fan: FanReading) -> some View {
        let rangeSpan = max(1.0, fan.maxRPM - fan.minRPM)
        let currentFrac = min(1.0, max(0.0, (fan.currentRPM - fan.minRPM) / rangeSpan))
        let targetFrac = min(1.0, max(0.0, (fan.targetRPM - fan.minRPM) / rangeSpan))

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                HUDDetailFanBladeIcon(
                    rpm: fan.currentRPM,
                    size: 12,
                    tint: fan.currentRPM > 0 ? theme.primaryInk : theme.inkTertiary,
                    suppressMotion: suppressMotion
                )

                Text(fan.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)

                Text(fan.isManualMode ? l10n.tr("手动", "Manual") : l10n.tr("自动", "Auto"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(fan.isManualMode ? theme.primaryInk : theme.inkTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(fan.isManualMode ? theme.primarySoft : theme.inset, in: Capsule(style: .continuous))

                Spacer(minLength: 4)

                Text("\(Int(fan.currentRPM.rounded())) RPM")
                    .font(.system(size: 11.2, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkPrimary)
                    .frame(minWidth: 66, alignment: .trailing)
            }

            // Min–Max Range Gauge with Target Marker
            GeometryReader { geo in
                let w = geo.size.width
                let fillW = max(3, w * CGFloat(currentFrac))
                let targetX = min(max(2, w * CGFloat(targetFrac)), max(2, w - 2))

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(glass.meterTrackFill)
                        .frame(height: 5.5)

                    Capsule(style: .continuous)
                        .fill(fan.percentOfRange >= 85 ? theme.warningFill : theme.primaryFill)
                        .frame(width: fillW, height: 5.5)
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: fillW)

                    // Target RPM tick
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(theme.inkPrimary.opacity(0.75))
                        .frame(width: 2, height: 9)
                        .offset(x: targetX - 1)
                }
            }
            .frame(height: 9)

            HStack {
                Text("\(Int(fan.minRPM.rounded()))")
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkTertiary)
                Spacer()
                Text(l10n.tr("目标 \(Int(fan.targetRPM.rounded())) RPM", "Target \(Int(fan.targetRPM.rounded())) RPM"))
                    .font(.system(size: 9.2, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkSecondary)
                Spacer()
                Text("\(Int(fan.maxRPM.rounded()))")
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .padding(8.5)
        .background(glass.wellFill, in: RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous))
    }

    // MARK: - Manual Speed Subpanel + 0 RPM Danger Confirmation

    private var manualControlSubpanel: some View {
        let allowStop = thermalFan.allowFanStop

        return VStack(alignment: .leading, spacing: 8) {
            if snap.fans.count > 1 {
                Toggle(isOn: $syncManualFans) {
                    Text(l10n.tr("同步控制所有风扇", "Synchronize All Fans"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.inkPrimary)
                }
                .toggleStyle(WorkbenchCheckboxToggleStyle())
            }

            if syncManualFans || snap.fans.count <= 1 {
                let refFan = snap.fans.first
                let previewRPM: Double = {
                    guard let refFan else { return 0 }
                    if allowStop && manualSyncPercent <= 0.5 { return 0 }
                    let raw = refFan.minRPM + max(0, refFan.maxRPM - refFan.minRPM) * (manualSyncPercent / 100.0)
                    return SMCKeySecurityPolicy.clampTargetRPM(raw, minRPM: refFan.minRPM, maxRPM: refFan.maxRPM, allowFanStop: allowStop)
                }()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(l10n.tr("目标转速百分比", "Target Speed"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text("\(Int(manualSyncPercent.rounded()))% · \(Int(previewRPM.rounded())) RPM")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.primaryInk)
                    }

                    Slider(
                        value: $manualSyncPercent,
                        in: 0...100,
                        step: 1,
                        onEditingChanged: { editing in
                            if !editing {
                                applySynchronizedManual()
                            }
                        }
                    )
                    .tint(theme.primaryFill)
                    .controlSize(.small)
                }
                .padding(8.5)
                .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                VStack(spacing: 6) {
                    ForEach(snap.fans) { fan in
                        let lowerBound = allowStop ? 0.0 : fan.minRPM
                        let upperBound = max(lowerBound + 100, fan.maxRPM)
                        let binding = Binding<Double>(
                            get: {
                                let raw = perFanTargetRPM[fan.index] ?? fan.targetRPM
                                return min(upperBound, max(lowerBound, raw))
                            },
                            set: { perFanTargetRPM[fan.index] = $0 }
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(fan.name)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(theme.inkSecondary)
                                Spacer()
                                Text("\(Int(binding.wrappedValue.rounded())) RPM")
                                    .font(.system(size: 10.8, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.primaryInk)
                            }

                            Slider(
                                value: binding,
                                in: lowerBound...upperBound,
                                step: 50,
                                onEditingChanged: { editing in
                                    if !editing {
                                        applyIndependentManual()
                                    }
                                }
                            )
                            .tint(theme.primaryFill)
                            .controlSize(.small)
                        }
                        .padding(8)
                        .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // Explicit Apply Manual Button
            Button {
                if syncManualFans || snap.fans.count <= 1 {
                    applySynchronizedManual()
                } else {
                    applyIndependentManual()
                }
            } label: {
                Text(l10n.tr("应用手动转速", "Apply Manual Speed"))
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(HUDGlassActionButtonStyle(emphasis: .subtleAccent, cornerRadius: 8, horizontalPadding: 10, height: 28))
            .disabled(thermalFan.isApplyingControl)

            // Dangerous "Allow 0 RPM Fan Stop" Switch with Mandatory Confirmation
            HStack(spacing: 6) {
                let guardedBinding = Binding<Bool>(
                    get: { thermalFan.allowFanStop },
                    set: { requested in
                        if requested && !thermalFan.allowFanStop {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                                showFanStopDangerConfirm = true
                            }
                        } else if !requested {
                            thermalFan.allowFanStop = false
                            showFanStopDangerConfirm = false
                        }
                    }
                )

                Toggle(isOn: guardedBinding) {
                    HStack(spacing: 5) {
                        Text(l10n.tr("允许 0 RPM 停转", "Allow 0 RPM Fan Stop"))
                            .font(.system(size: 10.8, weight: .semibold))
                            .foregroundStyle(thermalFan.allowFanStop ? theme.dangerInk : theme.inkSecondary)
                        Text(l10n.tr("危险", "Risk"))
                            .font(.system(size: 8.8, weight: .bold))
                            .foregroundStyle(theme.dangerInk)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.dangerSoft, in: Capsule(style: .continuous))
                    }
                }
                .toggleStyle(WorkbenchCheckboxToggleStyle())
                Spacer()
            }
            .padding(.top, 2)

            if showFanStopDangerConfirm {
                fanStopDangerConfirmationCard
                    .transition(suppressMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }

    private var fanStopDangerConfirmationCard: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.dangerInk)
                Text(l10n.tr("高危确认：允许风扇完全停转（0 RPM）？", "Danger: Allow 0 RPM Fan Stop?"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.dangerInk)
            }

            Text(
                l10n.tr(
                    "将风扇手动停转（0 RPM）可能导致 CPU/GPU 温度骤升、严重降频甚至永久硬件损伤。仅建议在极轻负载且实时盯着温度读数时临时开启。",
                    "Stopping fans completely (0 RPM) may cause rapid overheating, thermal throttling, or hardware damage. Enable only under light load while actively monitoring temperatures."
                )
            )
            .font(.system(size: 10.2, weight: .regular))
            .foregroundStyle(theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Button {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                        showFanStopDangerConfirm = false
                    }
                } label: {
                    Text(l10n.tr("保持安全下限", "Keep Safe Min"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 8, height: 26, surface: .card))

                Button {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                        thermalFan.allowFanStop = true
                        showFanStopDangerConfirm = false
                    }
                } label: {
                    Text(l10n.tr("我了解风险，开启", "Confirm & Enable"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrismPrimaryButtonStyle(tone: .destructiveUninstall, cornerRadius: 7, horizontalPadding: 8, height: 26))
            }
        }
        .padding(9)
        .background(theme.dangerSoft, in: shape)
        .overlay(shape.strokeBorder(theme.dangerFill.opacity(0.48), lineWidth: 1))
    }

    private func applySynchronizedManual() {
        if thermalFan.allowFanStop && manualSyncPercent <= 0.5 {
            var zeros: [Int: Double] = [:]
            for fan in snap.fans { zeros[fan.index] = 0 }
            Task { await thermalFan.setManual(targetsRPM: zeros, synchronized: true) }
        } else {
            Task { await thermalFan.setManualPercent(manualSyncPercent, synchronized: true) }
        }
    }

    private func applyIndependentManual() {
        var targets: [Int: Double] = [:]
        for fan in snap.fans {
            targets[fan.index] = perFanTargetRPM[fan.index] ?? fan.targetRPM
        }
        Task { await thermalFan.setManual(targetsRPM: targets, synchronized: false) }
    }

    // MARK: - Custom Thermal Curve Editor & Live Preview Canvas

    private var customCurveSubpanel: some View {
        let currentSensorTemp = snap.temperatureForCurveSensor(draftCurve.sensorID)
        let currentTargetPct = currentSensorTemp.map { draftCurve.rawTargetPercent(for: $0) }

        return VStack(alignment: .leading, spacing: 9) {
            // Embedded Live Curve Visualization
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(l10n.tr("温度 → 转速实时曲线预览", "Live Temp → Fan Speed Curve"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                    Spacer()
                    if let t = currentSensorTemp, let pct = currentTargetPct {
                        Text("\(unit.format(t, decimals: 0)) → \(Int(pct.rounded()))%")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.primaryInk)
                    }
                }

                HUDFanCurvePreviewCanvas(
                    rule: draftCurve,
                    currentTempC: currentSensorTemp,
                    unit: unit
                )
            }

            // Preset Chips
            HStack(spacing: 6) {
                Text(l10n.tr("快捷预设", "Presets"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)

                Button {
                    withAnimation(WorkbenchMotion.hover(entering: true, reduceMotion: suppressMotion)) {
                        var preset = FanCurveRule.balancedDefault
                        preset.sensorID = draftCurve.sensorID
                        draftCurve = preset
                    }
                } label: {
                    Text(l10n.tr("均衡静音", "Balanced Quiet"))
                        .font(.system(size: 10.2, weight: .semibold))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 8, verticalPadding: 3))

                Button {
                    withAnimation(WorkbenchMotion.hover(entering: true, reduceMotion: suppressMotion)) {
                        var preset = FanCurveRule.aggressiveCooling
                        preset.sensorID = draftCurve.sensorID
                        draftCurve = preset
                    }
                } label: {
                    Text(l10n.tr("激进强冷", "Aggressive Cool"))
                        .font(.system(size: 10.2, weight: .semibold))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .caution, horizontalPadding: 8, verticalPadding: 3))

                Spacer()
            }

            // Target Sensor Picker
            VStack(alignment: .leading, spacing: 4) {
                Text(l10n.tr("温控目标传感器", "Target Sensor"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)

                HStack(spacing: 4) {
                    curveSensorChip(id: FanCurveRule.cpuPeakSensorID, label: l10n.tr("CPU 最高", "CPU Peak"))
                    curveSensorChip(id: FanCurveRule.gpuPeakSensorID, label: l10n.tr("GPU 最高", "GPU Peak"))
                    curveSensorChip(id: FanCurveRule.overallPeakSensorID, label: l10n.tr("整机最高", "Overall"))
                    curveSensorChip(id: FanCurveRule.ssdSensorID, label: "SSD")
                }
            }

            // Curve Parameter Sliders / Steppers
            VStack(spacing: 7) {
                curveSliderRow(
                    title: l10n.tr("低温起转点", "Low Temp Start"),
                    readout: unit.format(draftCurve.lowTempC, decimals: 0),
                    value: Binding(
                        get: { draftCurve.lowTempC },
                        set: { newVal in
                            draftCurve.lowTempC = min(newVal, draftCurve.highTempC - 5)
                        }
                    ),
                    range: 30...75,
                    step: 1
                )

                curveSliderRow(
                    title: l10n.tr("高温满速点", "High Temp Max"),
                    readout: unit.format(draftCurve.highTempC, decimals: 0),
                    value: Binding(
                        get: { draftCurve.highTempC },
                        set: { newVal in
                            draftCurve.highTempC = max(newVal, draftCurve.lowTempC + 5)
                        }
                    ),
                    range: 55...100,
                    step: 1
                )

                curveSliderRow(
                    title: l10n.tr("最低目标转速", "Min Speed %"),
                    readout: "\(Int(draftCurve.minPercent.rounded()))%",
                    value: Binding(
                        get: { draftCurve.minPercent },
                        set: { newVal in
                            draftCurve.minPercent = min(newVal, draftCurve.maxPercent)
                        }
                    ),
                    range: 0...90,
                    step: 5
                )

                curveSliderRow(
                    title: l10n.tr("最高目标转速", "Max Speed %"),
                    readout: "\(Int(draftCurve.maxPercent.rounded()))%",
                    value: Binding(
                        get: { draftCurve.maxPercent },
                        set: { newVal in
                            draftCurve.maxPercent = max(newVal, draftCurve.minPercent)
                        }
                    ),
                    range: 20...100,
                    step: 5
                )

                curveSliderRow(
                    title: l10n.tr("降温迟滞防抖", "Hysteresis"),
                    readout: unit == .celsius
                        ? String(format: "%.1f°C", draftCurve.hysteresisC)
                        : String(format: "%.1f°F", draftCurve.hysteresisC * 9.0 / 5.0),
                    value: $draftCurve.hysteresisC,
                    range: 0.5...8.0,
                    step: 0.5
                )
            }
            .padding(8.5)
            .background(glass.wellFill, in: RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous))

            Button {
                Task { await thermalFan.setCustomCurve(draftCurve) }
            } label: {
                Text(l10n.tr("应用温控曲线", "Apply Fan Curve"))
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(HUDGlassActionButtonStyle(emphasis: .subtleAccent, cornerRadius: 8, horizontalPadding: 10, height: 28))
            .disabled(thermalFan.isApplyingControl)
        }
    }

    private func curveSensorChip(id: String, label: String) -> some View {
        let selected = draftCurve.sensorID == id
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button {
            draftCurve.sensorID = id
        } label: {
            Text(label)
                .font(.system(size: 9.8, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? theme.primaryInk : theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4.5)
                .background(selected ? theme.primarySoft : glass.wellFill, in: shape)
                .overlay(
                    shape.strokeBorder(
                        selected ? theme.primaryFill.opacity(0.55) : glass.wellStroke,
                        lineWidth: selected ? 1.0 : 0.67
                    )
                )
        }
        .buttonStyle(.plain)
    }

    private func curveSliderRow(
        title: String,
        readout: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 10.2, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                Spacer()
                Text(readout)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkPrimary)
                    .frame(minWidth: 46, alignment: .trailing)
            }
            Slider(value: value, in: range, step: step)
                .tint(theme.primaryFill)
                .controlSize(.mini)
        }
    }

    // MARK: - Local Whitelisted SMC Fan Helper Strip

    private var helperManagementCard: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                    Text(l10n.tr("本地 SMC 控速助手", "Local SMC Fan Helper"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)

                    Spacer(minLength: 4)

                    if thermalFan.isManagingHelper {
                        PrismScanningRing(size: 12, lineWidth: 1.5)
                    } else {
                        helperStatusBadge
                    }
                }

                switch thermalFan.helperStatus {
                case .notInstalled:
                    Text(
                        l10n.tr(
                            "首次调速会按需弹出管理员授权；安装轻量白名单助手后可免重复输密，且退出应用时自动归还系统温控。",
                            "On-demand tuning prompts for admin auth. Installing the lightweight whitelisted helper enables passwordless fan control and auto-restores System Auto on quit."
                        )
                    )
                    .font(.system(size: 10.2, weight: .regular))
                    .foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                    Button {
                        Task { await thermalFan.installHelper() }
                    } label: {
                        Label(l10n.tr("安装轻量白名单助手", "Install SMC Helper"), systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 10.8, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 9, height: 26, surface: .block))
                    .disabled(thermalFan.isManagingHelper)

                case .installed(_, let version):
                    HStack(spacing: 8) {
                        Text(
                            l10n.tr(
                                "免密白名单调速已就绪（v\(version)），退出应用自动恢复系统温控。",
                                "Passwordless whitelisted control active (v\(version)). Auto-restores on quit."
                            )
                        )
                        .font(.system(size: 10.2, weight: .regular))
                        .foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 4)

                        Button {
                            Task { await thermalFan.uninstallHelper() }
                        } label: {
                            Text(l10n.tr("卸载助手", "Uninstall"))
                                .font(.system(size: 10.2, weight: .semibold))
                        }
                        .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 8, verticalPadding: 3.5))
                        .disabled(thermalFan.isManagingHelper)
                    }

                case .outdated(_, let installed, let expected):
                    Text(
                        l10n.tr(
                            "检测到旧版助手（v\(installed) → v\(expected)），建议更新以保持最新硬件键位兼容。",
                            "Helper update available (v\(installed) → v\(expected)) for latest hardware key support."
                        )
                    )
                    .font(.system(size: 10.2, weight: .regular))
                    .foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Button {
                            Task { await thermalFan.installHelper() }
                        } label: {
                            Text(l10n.tr("更新助手", "Update Helper"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrismPrimaryButtonStyle(tone: .safeTrash, cornerRadius: 7, horizontalPadding: 8, height: 26))
                        .disabled(thermalFan.isManagingHelper)

                        Button {
                            Task { await thermalFan.uninstallHelper() }
                        } label: {
                            Text(l10n.tr("卸载", "Uninstall"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 10, height: 26, surface: .block))
                        .disabled(thermalFan.isManagingHelper)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var helperStatusBadge: some View {
        switch thermalFan.helperStatus {
        case .notInstalled:
            HUDQuietStatusLabel(text: l10n.tr("未安装", "Not Installed"), dotColor: theme.inkTertiary.opacity(0.6), textColor: glass.bareGlassSecondaryInk, fontSize: 9.8)
        case .installed(_, let version):
            HUDQuietStatusLabel(text: l10n.tr("已安装 v\(version)", "v\(version)"), dotColor: theme.successFill.opacity(0.80), textColor: glass.bareGlassSecondaryInk, fontSize: 9.8)
        case .outdated:
            HUDQuietStatusLabel(text: l10n.tr("需更新", "Update"), dotColor: theme.warningFill, textColor: theme.warningInk, fontSize: 9.8)
        }
    }

    // MARK: - Categorized Multi-Channel Temperature Sensors

    private var categorizedSensorsSection: some View {
        let grouped: [(ThermalSensorCategory, [ThermalSensorReading])] = ThermalSensorCategory.allCases.compactMap { cat in
            let list = snap.sensors
                .filter { $0.category == cat }
                .sorted { $0.celsius > $1.celsius }
            return list.isEmpty ? nil : (cat, list)
        }

        return PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                    Text(l10n.tr("全量温度传感器", "All Thermal Sensors"))
                        .font(.system(size: 11.8, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    Text(l10n.tr("\(snap.sensors.count) 路", "\(snap.sensors.count) ch"))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkTertiary)
                }

                if grouped.isEmpty {
                    Text(l10n.tr("暂未采集到温度传感器数据", "No hardware temperature sensors available yet."))
                        .workbenchCaption()
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 6) {
                        ForEach(grouped, id: \.0) { category, readings in
                            sensorCategoryGroup(category: category, readings: readings)
                        }
                    }
                }
            }
        }
    }

    private func sensorCategoryGroup(category: ThermalSensorCategory, readings: [ThermalSensorReading]) -> some View {
        let isExpanded = expandedCategories.contains(category)
        let peakTemp = readings.map(\.celsius).max() ?? 0
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(WorkbenchMotion.disclosure(opening: !isExpanded, reduceMotion: suppressMotion)) {
                    if isExpanded {
                        expandedCategories.remove(category)
                    } else {
                        expandedCategories.insert(category)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: categorySymbol(category))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(heatTint(peakTemp))
                        .frame(width: 14)

                    Text(category.title(l10n.resolved))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                        .lineLimit(1)

                    Text("\(readings.count)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(theme.inset, in: Capsule(style: .continuous))

                    Spacer(minLength: 4)

                    Text(unit.format(peakTemp, decimals: 1))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(heatTint(peakTemp))
                        .frame(minWidth: 46, alignment: .trailing)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.inkTertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 8.5)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                HairlineDivider()
                    .padding(.horizontal, 8)

                VStack(spacing: 3) {
                    ForEach(readings) { reading in
                        sensorRow(reading)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
            }
        }
        .background(glass.wellFill, in: shape)
        .overlay(shape.strokeBorder(glass.wellStroke, lineWidth: 0.67))
    }

    private func sensorRow(_ reading: ThermalSensorReading) -> some View {
        let fraction = min(1.0, max(0.05, (reading.celsius - 25.0) / 75.0))
        let color = heatFill(reading.celsius)

        return HStack(spacing: 6) {
            Text(reading.name)
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(theme.inkSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help("\(reading.name) (\(reading.rawKey))")

            Spacer(minLength: 4)

            // Micro Thermal Heat Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(glass.meterTrackFill)
                    Capsule(style: .continuous)
                        .fill(color)
                        .frame(width: max(3, geo.size.width * CGFloat(fraction)))
                }
            }
            .frame(width: 46, height: 4.5)

            Text(unit.format(reading.celsius, decimals: 1))
                .font(.system(size: 10.4, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(heatTint(reading.celsius))
                .frame(width: 46, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    // MARK: - Helpers

    private func feedbackStrip(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isError ? theme.dangerInk : theme.successInk)
            Text(text)
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(isError ? theme.dangerInk : theme.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(theme.inkTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isError ? theme.dangerSoft : theme.successSoft,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private func syncLocalStateFromStore(initial: Bool) {
        selectedTab = FanModeTab.from(thermalFan.mode)
        if initial {
            draftCurve = thermalFan.curveRule
        }
        syncManualDraftsFromHardware()
    }

    private func syncManualDraftsFromHardware() {
        if case .manual(let targets, let synced) = thermalFan.mode {
            syncManualFans = synced
            perFanTargetRPM = targets
            if let firstFan = snap.fans.first, let target = targets[firstFan.index] {
                let span = max(1.0, firstFan.maxRPM - firstFan.minRPM)
                manualSyncPercent = min(100.0, max(0.0, ((target - firstFan.minRPM) / span) * 100.0))
            }
        } else {
            var map: [Int: Double] = [:]
            for fan in snap.fans {
                map[fan.index] = fan.targetRPM > 0 ? fan.targetRPM : fan.currentRPM
            }
            perFanTargetRPM = map
            if let firstFan = snap.fans.first {
                manualSyncPercent = firstFan.percentOfRange
            }
        }
    }

    private func categorySymbol(_ category: ThermalSensorCategory) -> String {
        switch category {
        case .cpu: return "cpu"
        case .gpu: return "display"
        case .ssd: return "internaldrive"
        case .battery: return "battery.75percent"
        case .powerSupply: return "bolt.fill"
        case .enclosure: return "macbook"
        case .other: return "thermometer.medium"
        }
    }

    private func heatTint(_ celsius: Double) -> Color {
        if celsius >= 86 { return theme.dangerInk }
        if celsius >= 72 { return theme.warningInk }
        return theme.inkPrimary
    }

    private func heatFill(_ celsius: Double) -> Color {
        if celsius >= 86 { return theme.dangerFill }
        if celsius >= 72 { return theme.warningFill }
        return theme.primaryFill
    }
}

// MARK: - Embedded Live Temperature → Fan Speed Curve Canvas

private struct HUDFanCurvePreviewCanvas: View {
    let rule: FanCurveRule
    let currentTempC: Double?
    let unit: TemperatureUnit

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass

    private let minTempAxis: Double = 30
    private let maxTempAxis: Double = 105

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)

        VStack(spacing: 3) {
            Canvas { ctx, size in
                let padL: CGFloat = 6
                let padR: CGFloat = 6
                let padT: CGFloat = 8
                let padB: CGFloat = 8
                let plotW = max(1, size.width - padL - padR)
                let plotH = max(1, size.height - padT - padB)

                func xPos(_ tempC: Double) -> CGFloat {
                    let norm = min(1.0, max(0.0, (tempC - minTempAxis) / (maxTempAxis - minTempAxis)))
                    return padL + CGFloat(norm) * plotW
                }

                func yPos(_ pct: Double) -> CGFloat {
                    let norm = min(1.0, max(0.0, pct / 100.0))
                    return padT + (1.0 - CGFloat(norm)) * plotH
                }

                // Horizontal speed gridlines (25%, 50%, 75%)
                for pct in [25.0, 50.0, 75.0] {
                    let y = yPos(pct)
                    var g = Path()
                    g.move(to: CGPoint(x: padL, y: y))
                    g.addLine(to: CGPoint(x: size.width - padR, y: y))
                    ctx.stroke(g, with: .color(theme.hairline.opacity(0.6)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
                }

                // Hysteresis deadband ribbon (shifted left by hysteresisC)
                if rule.hysteresisC > 0.2 {
                    var hyst = Path()
                    let xLow = xPos(rule.lowTempC)
                    let xHigh = xPos(rule.highTempC)
                    let xLowH = xPos(max(minTempAxis, rule.lowTempC - rule.hysteresisC))
                    let xHighH = xPos(max(minTempAxis, rule.highTempC - rule.hysteresisC))
                    let yMin = yPos(rule.minPercent)
                    let yMax = yPos(rule.maxPercent)
                    hyst.move(to: CGPoint(x: xLowH, y: yMin))
                    hyst.addLine(to: CGPoint(x: xHighH, y: yMax))
                    hyst.addLine(to: CGPoint(x: xHigh, y: yMax))
                    hyst.addLine(to: CGPoint(x: xLow, y: yMin))
                    hyst.closeSubpath()
                    ctx.fill(hyst, with: .color(theme.primaryFill.opacity(0.11)))
                }

                // Piecewise curve path
                let p0 = CGPoint(x: xPos(minTempAxis), y: yPos(rule.minPercent))
                let p1 = CGPoint(x: xPos(rule.lowTempC), y: yPos(rule.minPercent))
                let p2 = CGPoint(x: xPos(rule.highTempC), y: yPos(rule.maxPercent))
                let p3 = CGPoint(x: xPos(maxTempAxis), y: yPos(rule.maxPercent))

                var curve = Path()
                curve.move(to: p0)
                curve.addLine(to: p1)
                curve.addLine(to: p2)
                curve.addLine(to: p3)

                var area = curve
                area.addLine(to: CGPoint(x: p3.x, y: size.height - padB))
                area.addLine(to: CGPoint(x: p0.x, y: size.height - padB))
                area.closeSubpath()

                ctx.fill(
                    area,
                    with: .linearGradient(
                        Gradient(colors: [theme.primaryFill.opacity(0.22), theme.primaryFill.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: padT),
                        endPoint: CGPoint(x: 0, y: size.height - padB)
                    )
                )

                ctx.stroke(
                    curve,
                    with: .color(theme.primaryFill),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                )

                // Knee anchor dots
                for knee in [p1, p2] {
                    ctx.fill(Path(ellipseIn: CGRect(x: knee.x - 3, y: knee.y - 3, width: 6, height: 6)), with: .color(theme.card))
                    ctx.stroke(Path(ellipseIn: CGRect(x: knee.x - 3, y: knee.y - 3, width: 6, height: 6)), with: .color(theme.primaryFill), lineWidth: 1.5)
                }

                // Live Current Temperature Vertical Marker + Intersection Dot
                if let tempC = currentTempC {
                    let tx = xPos(tempC)
                    let targetPct = rule.rawTargetPercent(for: tempC)
                    let ty = yPos(targetPct)

                    var vLine = Path()
                    vLine.move(to: CGPoint(x: tx, y: padT))
                    vLine.addLine(to: CGPoint(x: tx, y: size.height - padB))
                    ctx.stroke(
                        vLine,
                        with: .color(theme.warningFill.opacity(0.75)),
                        style: StrokeStyle(lineWidth: 1.1, dash: [3, 2.5])
                    )

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: tx - 5.5, y: ty - 5.5, width: 11, height: 11)),
                        with: .color(theme.warningFill.opacity(0.25))
                    )
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: tx - 3.2, y: ty - 3.2, width: 6.4, height: 6.4)),
                        with: .color(theme.warningFill)
                    )
                }
            }
            .frame(height: 82)
            .background(glass.wellFill, in: shape)
            .overlay(shape.strokeBorder(glass.wellStroke, lineWidth: 0.67))

            HStack {
                Text(unit.format(minTempAxis, decimals: 0))
                Spacer()
                Text(unit.format(65, decimals: 0))
                Spacer()
                Text(unit.format(maxTempAxis, decimals: 0))
            }
            .font(.system(size: 8.8, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(theme.inkTertiary)
            .padding(.horizontal, 3)
        }
    }
}

// MARK: - Detail Fan Blade Icon

private struct HUDDetailFanBladeIcon: View {
    let rpm: Double
    let size: CGFloat
    let tint: Color
    let suppressMotion: Bool

    var body: some View {
        if suppressMotion || rpm <= 10 {
            Image(systemName: "fanblades.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
        } else {
            let degreesPerSecond = min(540.0, max(90.0, (rpm / 1000.0) * 110.0))
            TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
                let angle = (context.date.timeIntervalSinceReferenceDate * degreesPerSecond)
                    .truncatingRemainder(dividingBy: 360.0)
                Image(systemName: "fanblades.fill")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(tint)
                    .rotationEffect(.degrees(angle))
            }
        }
    }
}
