import AppKit
import SwiftUI
import MoleDesktopCore

// MARK: - HUD Audio Control Main Card

/// System Triad (1/3): Tactile Liquid Glass audio card supporting both classic single-output control
/// and Tutti-inspired Multi-Output master proportional control with active device chips & per-app rule status.
struct HUDAudioModuleCard: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHeaderHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var audio: AudioStateSnapshot { state.systemControls.audio }
    private var routing: AudioRoutingStore { state.audioRouting }
    private var isDetailOpen: Bool { state.hudTelemetry.activeDetailPage == .audio }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        let isMulti = routing.isMultiOutputActive
        let memberDevices = resolveMultiOutputDevices()
        let customAppCount = routing.activeCustomAppRuleCount

        let activeVolume: Float = isMulti ? routing.multiOutputState.masterVolume : audio.outputVolume
        let activeMuted: Bool = isMulti ? routing.multiOutputState.isMasterMuted : audio.isOutputMuted
        let canAdjustVolume: Bool = isMulti ? true : audio.canSetOutputVolume
        let effectivePercent = activeMuted ? 0 : Int((activeVolume * 100).rounded())

        let outputName = audio.defaultOutputDevice?.name ?? l10n.tr("默认输出设备", "Default Output")
        let transportIcon = isMulti
            ? "hifispeaker.2.fill"
            : audioDeviceSymbol(for: audio.defaultOutputDevice)

        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous)

        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                Button {
                    state.hudTelemetry.toggleDetailPage(.audio)
                } label: {
                    HStack(spacing: 8) {
                        HUDNeutralIconPlate(systemImage: transportIcon, size: 24, iconSize: 11)

                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 6) {
                                Text(l10n.tr("声音输出", "Sound"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.inkPrimary)
                                    .lineLimit(1)

                                if isMulti {
                                    HUDQuietStatusLabel(
                                        text: l10n.tr(
                                            "多输出 · \(memberDevices.count)",
                                            "Multi · \(memberDevices.count)"
                                        ),
                                        dotColor: theme.primaryFill.opacity(0.82),
                                        textColor: glass.bareGlassSecondaryInk,
                                        fontSize: 9.6
                                    )
                                }
                            }

                            Text(
                                cardSubtitle(
                                    isMulti: isMulti,
                                    outputName: outputName,
                                    memberDevices: memberDevices,
                                    customAppCount: customAppCount
                                )
                            )
                            .font(.system(size: 9.8, weight: .regular))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Text(activeMuted ? l10n.tr("静音", "Muted") : "\(effectivePercent)%")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(activeMuted ? theme.inkTertiary : theme.inkPrimary)

                        Image(systemName: isDetailOpen ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(isDetailOpen || isHeaderHovered ? theme.inkPrimary : theme.inkTertiary)
                            .offset(x: isHeaderHovered && !isDetailOpen && !suppressMotion ? 1.5 : 0)
                            .animation(WorkbenchMotion.hover(entering: isHeaderHovered, reduceMotion: suppressMotion), value: isHeaderHovered)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { entering in
                    isHeaderHovered = entering
                }
                .onDisappear { isHeaderHovered = false }

                HUDCapsuleVolumeSlider(
                    value: activeVolume,
                    isMuted: activeMuted,
                    isEnabled: canAdjustVolume,
                    iconName: speakerSymbol(for: activeVolume, muted: activeMuted),
                    onToggleMute: {
                        if isMulti {
                            routing.toggleMasterMute()
                        } else {
                            state.systemControls.toggleOutputMute()
                        }
                    },
                    onChange: { newValue in
                        if isMulti {
                            routing.setMasterVolume(newValue)
                        } else {
                            state.systemControls.setOutputVolume(newValue)
                        }
                    }
                )

                if isMulti && !memberDevices.isEmpty {
                    activeMultiOutputChips(devices: memberDevices)
                } else if !audio.canSetOutputVolume && audio.defaultOutputDevice != nil {
                    Text(
                        l10n.tr(
                            "当前设备无硬件音量控制，可在音频详情开启增强引擎软调音",
                            "No hardware volume — enable Enhanced Engine in detail for software gain"
                        )
                    )
                    .font(.system(size: 9.6, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
                }
            }
        }
        .overlay(
            shape.strokeBorder(
                isDetailOpen ? theme.primaryFill.opacity(0.68) : .clear,
                lineWidth: isDetailOpen ? 1.15 : 0
            )
            .allowsHitTesting(false)
        )
        .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: isDetailOpen)
    }

    private func activeMultiOutputChips(devices: [AudioDeviceInfo]) -> some View {
        Button {
            state.hudTelemetry.selectDetailPage(.audio)
        } label: {
            HStack(spacing: 5) {
                ForEach(devices.prefix(3)) { dev in
                    let muted = routing.multiOutputState.deviceMutesByUID[dev.uid] ?? dev.isMuted
                    let delay = routing.delayMs(for: dev.uid)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(muted ? theme.inkTertiary.opacity(0.45) : theme.primaryFill.opacity(0.80))
                            .frame(width: 4.5, height: 4.5)
                        Text(compactDeviceName(dev.name))
                            .font(.system(size: 9.4, weight: .regular))
                            .foregroundStyle(muted ? theme.inkTertiary : glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                        if delay > 0 {
                            Text("+\(delay)ms")
                                .font(.system(size: 8.8, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(theme.inkSecondary)
                        }
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(glass.wellFill, in: Capsule(style: .continuous))
                }
                if devices.count > 3 {
                    Text("+\(devices.count - 3)")
                        .font(.system(size: 9.2, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkTertiary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cardSubtitle(
        isMulti: Bool,
        outputName: String,
        memberDevices: [AudioDeviceInfo],
        customAppCount: Int
    ) -> String {
        if isMulti {
            let hasDelay = routing.routingPreferences.hasAnyNonZeroDelay(for: routing.multiOutputState.memberUIDs)
            var parts: [String] = []
            if hasDelay {
                parts.append(l10n.tr("防回声延迟已对齐", "Anti-echo aligned"))
            } else {
                parts.append(l10n.tr("主控比例音量联动", "Proportional master volume"))
            }
            if customAppCount > 0 {
                parts.append(l10n.tr("\(customAppCount) 个应用自定义", "\(customAppCount) app rules"))
            }
            return parts.joined(separator: " · ")
        }
        if customAppCount > 0 {
            return "\(outputName) · " + l10n.tr("\(customAppCount) 个应用自定义", "\(customAppCount) custom apps")
        }
        return outputName
    }

    private func resolveMultiOutputDevices() -> [AudioDeviceInfo] {
        let byUID = Dictionary(uniqueKeysWithValues: audio.physicalOutputDevices.map { ($0.uid, $0) })
        return routing.multiOutputState.memberUIDs.compactMap { byUID[$0] }
    }

    private func compactDeviceName(_ name: String) -> String {
        if name.count <= 14 { return name }
        return String(name.prefix(13)) + "…"
    }

    private func speakerSymbol(for volume: Float, muted: Bool) -> String {
        if muted || volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.33 { return "speaker.wave.1.fill" }
        if volume < 0.66 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

// MARK: - HUD Audio Detail Workbench (3-Tab Liquid Glass Audio Studio)

/// Side-by-side Liquid Glass Audio Control Center:
/// - **Output Devices**: Multi-Output sync toggle, master proportional volume, per-device sliders/mutes,
///   clock-master & drift badges, plus collapsible 0–300 ms anti-echo delay alignment.
/// - **App Mixer**: Strict opt-in Process Tap activation & permission guidance, live active audio apps
///   with 0%–200% soft-limited capsule sliders (`100%` notch & double-click reset), mute, and per-app output routing.
/// - **Input**: Microphone gain slider, mute toggle, device switcher, and Sound Settings deep link.
struct HUDAudioDetailView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally

    @Namespace private var tabSwitchNamespace

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var audio: AudioStateSnapshot { state.systemControls.audio }
    private var routing: AudioRoutingStore { state.audioRouting }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeader
            }

            topThreeSegmentTabBar

            switch routing.selectedDetailTab {
            case .output:
                outputTabContent
            case .apps:
                perAppMixerTabContent
            case .input:
                inputTabContent
            }
        }
        .onAppear {
            guard !isOffscreenCapture else { return }
            state.systemControls.refreshAudioNow()
            routing.startDetailAutoRefresh()
        }
        .onDisappear {
            guard !isOffscreenCapture else { return }
            routing.stopDetailAutoRefresh()
        }
    }

    // MARK: - Fallback Local Header (when not hosted inside HUDDetailHostView)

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
                Text(l10n.tr("音频控制中心", "Audio Studio"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.inkPrimary)
                Text(l10n.tr("多设备协同 · 分应用音量与防回声对齐", "Multi-output · Per-app mixer & delay sync"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                state.systemControls.refreshAudioNow()
                routing.refreshActiveAudioApps(reconcileIfEnabled: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .help(L10n.refresh(l10n.resolved))
        }
    }

    // MARK: - Three-Segment matchedGeometryEffect Capsule Switcher

    private var topThreeSegmentTabBar: some View {
        let selected = routing.selectedDetailTab
        let customRuleCount = routing.activeCustomAppRuleCount

        return HStack(spacing: 2) {
            ForEach(HUDAudioDetailTab.allCases) { tab in
                let isSelected = selected == tab
                let pill = Capsule(style: .continuous)

                Button {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                        routing.selectedDetailTab = tab
                    }
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 9.8, weight: .medium))
                        Text(tab.title(l10n.resolved))
                            .font(.system(size: 10.8, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)
                        if tab == .apps && customRuleCount > 0 {
                            Text("\(customRuleCount)")
                                .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? theme.primaryInk : glass.bareGlassSecondaryInk)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 0.5)
                                .background(
                                    glass.neutralIconPlate,
                                    in: Capsule(style: .continuous)
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5.5)
                    .background {
                        if isSelected {
                            pill
                                .fill(glass.elevatedChipFill)
                                .overlay(
                                    pill.strokeBorder(
                                        contrast == .increased ? theme.controlBorder : glass.wellStroke,
                                        lineWidth: contrast == .increased ? 1.0 : 0.5
                                    )
                                )
                                .matchedGeometryEffect(id: "hudAudioDetailTabPill", in: tabSwitchNamespace)
                        }
                    }
                    .contentShape(pill)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(glass.recessedTrackFill, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(contrast == .increased ? theme.controlBorder : .clear, lineWidth: contrast == .increased ? 1.0 : 0)
        )
    }

    // MARK: - TAB 1: Output Devices (Multi-Output + Individual Sliders + Anti-Echo Delay Alignment)

    @ViewBuilder
    private var outputTabContent: some View {
        let physicalDevices = audio.physicalOutputDevices
        let isMulti = routing.isMultiOutputActive
        let canEnableMulti = physicalDevices.count >= 2

        // 1. Multi-Output Toggle & Master Volume Card
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    HUDNeutralIconPlate(
                        systemImage: isMulti ? "hifispeaker.2" : "speaker.wave.2",
                        size: 24,
                        iconSize: 11,
                        tint: isMulti ? theme.primaryInk : theme.inkPrimary.opacity(0.80)
                    )

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text(l10n.tr("多设备同时输出", "Multi-Output Sync"))
                                .font(.system(size: 11.6, weight: .semibold))
                                .foregroundStyle(theme.inkPrimary)
                                .lineLimit(1)

                            if isMulti {
                                HUDQuietStatusLabel(
                                    text: l10n.tr("\(routing.multiOutputState.memberUIDs.count) 台同步", "\(routing.multiOutputState.memberUIDs.count) Synced"),
                                    dotColor: theme.primaryFill.opacity(0.82),
                                    textColor: glass.bareGlassSecondaryInk,
                                    fontSize: 9.6
                                )
                            }
                        }

                        Text(
                            isMulti
                                ? l10n.tr("无虚拟驱动聚合 · 拖动主滑杆按比例缩放各设备", "Driverless aggregate · Master scales all devices proportionally")
                                : (canEnableMulti
                                    ? l10n.tr("零权限开箱即用 · 勾选 ≥2 台设备同步发声", "Zero permissions · Check 2+ devices to play together")
                                    : l10n.tr("连接第二台音频设备即可启用多输出协同", "Connect a second audio device to enable multi-output"))
                        )
                        .font(.system(size: 9.6, weight: .regular))
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                        .lineLimit(2)
                    }

                    Spacer(minLength: 4)

                    HUDLiquidToggle(
                        isOn: Binding(
                            get: { routing.isMultiOutputActive },
                            set: { newValue in
                                routing.setMultiOutputEnabled(newValue, availableDevices: physicalDevices)
                            }
                        ),
                        isDisabled: !canEnableMulti && !isMulti
                    )
                }

                // Master volume slider (in multi-output mode) or system default volume slider (in single mode)
                let masterVol = isMulti ? routing.multiOutputState.masterVolume : audio.outputVolume
                let masterMuted = isMulti ? routing.multiOutputState.isMasterMuted : audio.isOutputMuted
                let masterEnabled = isMulti ? true : audio.canSetOutputVolume
                let masterPercent = masterMuted ? 0 : Int((masterVol * 100).rounded())

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(isMulti ? l10n.tr("总音量主控", "Master Volume") : l10n.tr("当前输出音量", "Output Volume"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                        Spacer()
                        Text(masterMuted ? l10n.tr("已静音", "Muted") : "\(masterPercent)%")
                            .font(.system(size: 10.6, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(masterMuted ? theme.inkTertiary : theme.inkPrimary)
                    }

                    HUDCapsuleVolumeSlider(
                        value: masterVol,
                        isMuted: masterMuted,
                        isEnabled: masterEnabled,
                        iconName: masterMuted || masterVol <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                        onToggleMute: {
                            if isMulti {
                                routing.toggleMasterMute()
                            } else {
                                state.systemControls.toggleOutputMute()
                            }
                        },
                        onChange: { newVal in
                            if isMulti {
                                routing.setMasterVolume(newVal)
                            } else {
                                state.systemControls.setOutputVolume(newVal)
                            }
                        }
                    )
                }
            }
        }

        // 2. Physical Output Devices List (Select / Multi-Check + Per-Device Independent Volume & Mute)
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(l10n.tr("物理输出设备", "Output Devices"), systemImage: "hifispeaker")
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    Text(
                        isMulti
                            ? l10n.tr("勾选加入/移出同步组", "Check to include")
                            : l10n.tr("点击切换 · + 组合多输出", "Click to switch · + Multi")
                    )
                    .font(.system(size: 9.4, weight: .regular))
                    .foregroundStyle(glass.bareGlassSecondaryInk)
                }

                if physicalDevices.isEmpty {
                    Text(l10n.tr("未检测到可用物理音频输出设备", "No physical audio output devices found"))
                        .workbenchCaption()
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 5) {
                        ForEach(physicalDevices) { device in
                            physicalOutputDeviceRow(device: device, allPhysical: physicalDevices)
                        }
                    }
                }
            }
        }

        // 3. Anti-Echo Millisecond Delay Alignment (Collapsible, visible when Multi-Output is active)
        if isMulti {
            antiEchoDelayAlignmentCard(physicalDevices: physicalDevices)
        }
    }

    private func physicalOutputDeviceRow(device: AudioDeviceInfo, allPhysical: [AudioDeviceInfo]) -> some View {
        let isMulti = routing.isMultiOutputActive
        let isMember = routing.isMemberSelected(device.uid)
        let isSelectedSingle = !isMulti && device.isDefaultOutput
        let isActive = isMulti ? isMember : isSelectedSingle
        let isClockMaster = isMulti && routing.multiOutputState.clockMasterUID == device.uid
        let isDriftCompensated = isMulti && isMember && !isClockMaster

        let devVol: Float = isMulti
            ? (routing.multiOutputState.deviceVolumesByUID[device.uid] ?? device.volume)
            : device.volume
        let devMuted: Bool = isMulti
            ? (routing.multiOutputState.deviceMutesByUID[device.uid] ?? device.isMuted)
            : device.isMuted
        let devPercent = devMuted ? 0 : Int((devVol * 100).rounded())
        let softwareGainAvailable = !device.canControlVolume && routing.isEnhancedEngineEnabled && isMember

        let wellShape = RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Button {
                    if isMulti {
                        routing.toggleMultiOutputMember(uid: device.uid, availableDevices: allPhysical)
                    } else {
                        state.systemControls.selectOutputDevice(device.id)
                    }
                } label: {
                    HStack(spacing: 7) {
                        if isMulti {
                            Image(systemName: isMember ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(isMember ? theme.primaryFill.opacity(0.88) : theme.inkTertiary)
                        }

                        Image(systemName: audioDeviceSymbol(for: device))
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundStyle(isActive ? theme.inkPrimary : theme.inkSecondary)
                            .frame(width: 16)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name)
                                .font(.system(size: 11.2, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? theme.inkPrimary : theme.inkSecondary)
                                .lineLimit(1)

                            HStack(spacing: 5) {
                                if isClockMaster {
                                    Text(l10n.tr("主时钟", "Clock"))
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(glass.bareGlassSecondaryInk)
                                } else if isDriftCompensated {
                                    Text(l10n.tr("漂移校正", "Drift Sync"))
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(glass.bareGlassSecondaryInk)
                                }

                                if !device.canControlVolume {
                                    Text(
                                        softwareGainAvailable
                                            ? l10n.tr("增强软调音", "SW Gain")
                                            : l10n.tr("无硬件音量", "Fixed Out")
                                    )
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(softwareGainAvailable ? theme.primaryInk : theme.warningInk)
                                }
                            }
                        }

                        Spacer(minLength: 4)

                        if !isMulti && isSelectedSingle {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.primaryInk)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isMulti && !isSelectedSingle && allPhysical.count >= 2 {
                    Button {
                        routing.toggleMultiOutputMember(uid: device.uid, availableDevices: allPhysical)
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "plus")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text(l10n.tr("同出", "Sync"))
                                .font(.system(size: 9.2, weight: .medium))
                        }
                    }
                    .buttonStyle(HUDGlassPillButtonStyle(emphasis: .neutral, horizontalPadding: 6.5, verticalPadding: 2.5))
                    .help(l10n.tr("与当前输出设备组成多输出", "Combine into Multi-Output"))
                }

                if isMulti && isMember && (device.canControlVolume || softwareGainAvailable) {
                    Text(devMuted ? l10n.tr("静音", "Mute") : "\(devPercent)%")
                        .font(.system(size: 10.2, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(devMuted ? theme.inkTertiary : theme.inkPrimary)
                        .frame(minWidth: 32, alignment: .trailing)
                }
            }

            // Per-device independent volume slider & mute button for active Multi-Output members
            if isMulti && isMember {
                if device.canControlVolume || softwareGainAvailable {
                    HUDCompactDeviceSlider(
                        value: devVol,
                        isMuted: devMuted,
                        isEnabled: true,
                        canMute: device.canControlMute || softwareGainAvailable,
                        onToggleMute: {
                            routing.toggleDeviceMute(uid: device.uid, currentlyMuted: devMuted)
                        },
                        onChange: { newVal in
                            routing.setDeviceVolume(uid: device.uid, volume: newVal)
                        }
                    )
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(theme.warningInk)
                        Text(
                            l10n.tr(
                                "HDMI / DAC 数字直通不支持硬件调音，可在「应用音量」开启增强引擎软控",
                                "Fixed HDMI/DAC output — enable Enhanced Engine for software volume"
                            )
                        )
                        .font(.system(size: 9.2, weight: .regular))
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                        .lineLimit(2)
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            isActive
                ? (hudUsesLiquidGlass
                    ? (theme.isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.20))
                    : theme.primarySoft.opacity(0.32))
                : (hudUsesLiquidGlass ? Color.clear : glass.wellFill),
            in: wellShape
        )
        .overlay(
            wellShape.strokeBorder(
                contrast == .increased
                    ? theme.controlBorder
                    : (isActive ? glass.wellStroke : .clear),
                lineWidth: contrast == .increased ? 1.0 : 0.5
            )
        )
    }

    // MARK: - Anti-Echo Millisecond Delay Alignment Card (0–300 ms)

    private func antiEchoDelayAlignmentCard(physicalDevices: [AudioDeviceInfo]) -> some View {
        let byUID = Dictionary(uniqueKeysWithValues: physicalDevices.map { ($0.uid, $0) })
        let activeMembers = routing.multiOutputState.memberUIDs.compactMap { byUID[$0] }
        let anyDelay = routing.routingPreferences.hasAnyNonZeroDelay(for: routing.multiOutputState.memberUIDs)
        let maxDelay = activeMembers.map { routing.delayMs(for: $0.uid) }.max() ?? 0

        return PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                            routing.isDelayAlignmentExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(theme.inkSecondary)

                            Text(l10n.tr("防回声延迟对齐", "Anti-Echo Delay Sync"))
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(theme.inkPrimary)

                            Text(anyDelay ? l10n.tr("+\(maxDelay) ms", "+\(maxDelay) ms") : "0 ms")
                                .font(.system(size: 9.6, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(anyDelay ? theme.inkPrimary : glass.bareGlassSecondaryInk)

                            Spacer(minLength: 4)

                            Image(systemName: routing.isDelayAlignmentExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(theme.inkTertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if anyDelay {
                        Button {
                            routing.resetAllDelays()
                        } label: {
                            Text(l10n.tr("归零", "Reset"))
                                .font(.system(size: 9.4, weight: .medium))
                        }
                        .buttonStyle(HUDGlassPillButtonStyle(emphasis: .neutral, horizontalPadding: 6.5, verticalPadding: 2))
                    }
                }

                if routing.isDelayAlignmentExpanded {
                    VStack(spacing: 8) {
                        ForEach(Array(activeMembers.enumerated()), id: \.element.id) { idx, dev in
                            if idx > 0 {
                                Rectangle()
                                    .fill(glass.hairlineSeparator)
                                    .frame(height: 0.5)
                            }
                            delayMemberRow(device: dev)
                        }

                        HStack(spacing: 5) {
                            Image(systemName: routing.isEnhancedEngineEnabled ? "checkmark.seal" : "sparkles")
                                .font(.system(size: 9.2, weight: .medium))
                                .foregroundStyle(theme.inkTertiary)
                            Text(
                                routing.isEnhancedEngineEnabled
                                    ? l10n.tr("有线音箱 +120–180 ms 即可与蓝牙耳机同声无回声", "Add ~120–180 ms to wired speakers to sync with Bluetooth")
                                    : l10n.tr("调节非零延迟时将按需启用系统音频捕获（纯本地对齐）", "Non-zero delay enables System Audio Capture on demand (local-only)")
                            )
                            .font(.system(size: 9.2, weight: .regular))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                        }
                        .padding(.top, 2)
                    }
                    .padding(.top, 3)
                }
            }
        }
    }

    private func delayMemberRow(device: AudioDeviceInfo) -> some View {
        let currentMs = routing.delayMs(for: device.uid)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: audioDeviceSymbol(for: device))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                    .frame(width: 15)

                Text(device.name)
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(currentMs) ms")
                    .font(.system(size: 10.6, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(currentMs > 0 ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                    .frame(minWidth: 44, alignment: .trailing)
            }

            HUDDelayRangeSlider(
                delayMs: currentMs,
                maxDelayMs: AudioRoutingPreferences.maxDelayMs,
                onChange: { newMs in
                    routing.setDeviceDelayMs(uid: device.uid, delayMs: newMs)
                }
            )

            HStack(spacing: 4) {
                delayStepButton("-5", delta: -5, uid: device.uid)
                delayStepButton("-1", delta: -1, uid: device.uid)
                delayStepButton("+1", delta: 1, uid: device.uid)
                delayStepButton("+5", delta: 5, uid: device.uid)
                Spacer(minLength: 4)
                if currentMs > 0 {
                    Button {
                        routing.setDeviceDelayMs(uid: device.uid, delayMs: 0)
                    } label: {
                        Text(l10n.tr("清零", "0 ms"))
                            .font(.system(size: 9.2, weight: .medium))
                            .monospacedDigit()
                    }
                    .buttonStyle(HUDGlassPillButtonStyle(emphasis: .neutral, horizontalPadding: 6.5, verticalPadding: 2))
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func delayStepButton(_ label: String, delta: Int, uid: String) -> some View {
        Button {
            routing.nudgeDeviceDelayMs(uid: uid, delta: delta)
        } label: {
            Text(label)
                .font(.system(size: 9.2, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.inkPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - TAB 2: Per-App Mixer & Routing (Opt-In Process Tap)

    @ViewBuilder
    private var perAppMixerTabContent: some View {
        perAppEngineBannerCard

        if routing.isEnhancedEngineEnabled {
            activeAppsMixerCard

            let inactiveSavedRules = routing.savedPerAppRulesSorted.filter { rule in
                !routing.activeAudioApps.contains(where: { $0.bundleID == rule.bundleID })
            }
            if !inactiveSavedRules.isEmpty {
                savedRulesCard(rules: inactiveSavedRules)
            }
        } else if !routing.savedPerAppRulesSorted.isEmpty {
            savedRulesCard(rules: routing.savedPerAppRulesSorted)
        }
    }

    @ViewBuilder
    private var perAppEngineBannerCard: some View {
        if routing.tapPermissionState == .unsupportedOS {
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                HStack(spacing: 9) {
                    HUDNeutralIconPlate(systemImage: "exclamationmark.triangle", size: 26, iconSize: 12, tint: theme.warningInk)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("需要 macOS 14.2 或更高版本", "Requires macOS 14.2 or later"))
                            .font(.system(size: 11.4, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                        Text(l10n.tr("当前系统不支持原生 CoreAudio Process Tap，多输出协同仍可正常使用。", "Native Process Tap requires macOS 14.2+. Multi-Output remains available."))
                            .font(.system(size: 9.8, weight: .regular))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                    }
                }
            }
        } else if case .denied(let detail) = routing.tapPermissionState {
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top, spacing: 8) {
                        HUDNeutralIconPlate(systemImage: "lock.shield", size: 26, iconSize: 12, tint: theme.warningInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.tr("需要「系统音频录制」权限", "System Audio Recording Needed"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.warningInk)
                            Text(l10n.tr("请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许 MoleDesktop。", "Allow MoleDesktop in System Settings → Privacy & Security → Screen & System Audio Recording."))
                                .font(.system(size: 9.8, weight: .regular))
                                .foregroundStyle(glass.bareGlassSecondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 9.2, weight: .regular))
                            .foregroundStyle(theme.inkTertiary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 7) {
                        Button {
                            routing.openSystemAudioCapturePrivacySettings()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 10, weight: .medium))
                                Text(l10n.tr("打开系统设置", "Open Privacy Settings"))
                                    .font(.system(size: 10.8, weight: .medium))
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .medium))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(HUDGlassActionButtonStyle(emphasis: .subtleCaution, cornerRadius: 8, horizontalPadding: 10, height: 28))

                        Button {
                            routing.reconcileProcessTaps()
                        } label: {
                            Text(l10n.tr("重试", "Retry"))
                                .font(.system(size: 10.8, weight: .medium))
                        }
                        .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 8, horizontalPadding: 11, height: 28))
                    }

                    Rectangle()
                        .fill(glass.hairlineSeparator)
                        .frame(height: 0.5)

                    SystemPermissionAppDragGuideView(style: .compactHUD)
                }
            }
        } else if !routing.isEnhancedEngineEnabled {
            // Strict Opt-In Welcome & Guidance Card
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 9) {
                        HUDNeutralIconPlate(systemImage: "slider.vertical.3", size: 26, iconSize: 12.5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.tr("分应用音量与专属输出路由", "Per-App Volume & Output Routing"))
                                .font(.system(size: 11.8, weight: .semibold))
                                .foregroundStyle(theme.inkPrimary)
                            Text(l10n.tr("按需启用 · 零虚拟驱动 · 绝不录音或上传", "On-demand · Zero virtual driver · Never records"))
                                .font(.system(size: 9.6, weight: .regular))
                                .foregroundStyle(glass.bareGlassSecondaryInk)
                        }
                    }

                    Text(
                        l10n.tr(
                            "使用 macOS 原生 Process Tap 实时接管单个应用音频流，支持 0%–200% 柔限幅增益、独立静音、指定输出设备，以及多输出防回声毫秒级对齐。",
                            "Uses native macOS Process Tap for 0%–200% soft-limited per-app gain, instant mute, dedicated output routing, and multi-output ms delay sync."
                        )
                    )
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(glass.bareGlassSecondaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                    Rectangle()
                        .fill(glass.hairlineSeparator)
                        .frame(height: 0.5)

                    VStack(alignment: .leading, spacing: 5.5) {
                        featureBullet(
                            icon: "speaker.wave.3",
                            text: l10n.tr("单应用 0%–200% 独立音量与柔限幅防破音", "Per-app 0%–200% gain with smooth soft limiter")
                        )
                        featureBullet(
                            icon: "arrow.triangle.branch",
                            text: l10n.tr("音乐走音箱、会议走耳机：应用级独立输出路由", "Route music to speakers and calls to headphones")
                        )
                        featureBullet(
                            icon: "checkmark.shield",
                            text: l10n.tr("关闭引擎或退出 Mole 时自动彻底卸载，无残留静音", "Clean automatic teardown on disable or quit")
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        routing.setEnhancedAudioEngineEnabled(true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.horizontal.circle")
                                .font(.system(size: 11.2, weight: .medium))
                            Text(l10n.tr("按需启用应用音频引擎", "Enable App Audio Engine"))
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(HUDGlassActionButtonStyle(emphasis: .subtleAccent, cornerRadius: 9, horizontalPadding: 12, height: 30))
                }
            }
        } else {
            // Active Engine Status Strip
            PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
                HStack(spacing: 8) {
                    PrismPulseIndicator(color: theme.successFill.opacity(0.82), size: 5.5, isActive: !suppressMotion)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text(l10n.tr("应用音频引擎运行中", "App Audio Engine Active"))
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(theme.inkPrimary)
                            if routing.activeCustomAppRuleCount > 0 {
                                Text(l10n.tr("\(routing.activeCustomAppRuleCount) 条规则", "\(routing.activeCustomAppRuleCount) rules"))
                                    .font(.system(size: 9.4, weight: .medium))
                                    .foregroundStyle(glass.bareGlassSecondaryInk)
                            }
                        }
                        Text(l10n.tr("双击滑杆快速复位 100% · 关闭立即释放全部 Tap", "Double-click slider to reset 100% · Disabling releases all taps"))
                            .font(.system(size: 9.4, weight: .regular))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HUDLiquidToggle(
                        isOn: Binding(
                            get: { routing.isEnhancedEngineEnabled },
                            set: { routing.setEnhancedAudioEngineEnabled($0) }
                        ),
                        isDisabled: false
                    )
                }
            }
        }
    }

    private func featureBullet(icon: String, text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(theme.inkSecondary)
                .frame(width: 14)
            Text(text)
                .font(.system(size: 9.8, weight: .regular))
                .foregroundStyle(theme.inkPrimary.opacity(0.86))
                .lineLimit(2)
        }
    }

    private var activeAppsMixerCard: some View {
        let apps = routing.activeAudioApps
        let physicalDevices = audio.physicalOutputDevices

        return PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label(l10n.tr("正在播放的应用", "Now Playing Apps"), systemImage: "waveform.badge.magnifyingglass")
                        .font(.system(size: 11.2, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    if !apps.isEmpty && routing.activeCustomAppRuleCount > 0 {
                        Button {
                            routing.resetAllAppRules()
                        } label: {
                            Text(l10n.tr("全部复位", "Reset All"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(theme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if apps.isEmpty {
                    VStack(spacing: 7) {
                        Image(systemName: "waveform.circle")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(theme.inkTertiary)
                        Text(l10n.tr("当前没有正在发声的应用", "No active audio apps right now"))
                            .font(.system(size: 11.2, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                        Text(l10n.tr("在音乐、浏览器或会议应用中开始播放音频后，将实时出现在这里。", "Start playback in any music, browser, or call app to control it here."))
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(theme.inkTertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                } else {
                    VStack(spacing: 6) {
                        ForEach(Array(apps.enumerated()), id: \.element.id) { idx, app in
                            if idx > 0 {
                                Rectangle()
                                    .fill(glass.hairlineSeparator)
                                    .frame(height: 0.5)
                            }
                            perAppMixerRow(app: app, physicalDevices: physicalDevices)
                        }
                    }
                }
            }
        }
    }

    private func perAppMixerRow(app: ActiveAudioAppInfo, physicalDevices: [AudioDeviceInfo]) -> some View {
        let rule = routing.rule(for: app)
        let effectivePercent = rule.isMuted ? 0 : Int((rule.volume * 100).rounded())
        let isBoosted = !rule.isMuted && rule.volume > 1.01
        let selectedDeviceName: String = {
            if let uid = rule.preferredOutputUID,
               let dev = physicalDevices.first(where: { $0.uid == uid })
            {
                return compactOutputChipLabel(dev.name)
            }
            return l10n.tr("跟随系统", "System")
        }()
        let wellShape = RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                appIconBadge(app: app)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4.5) {
                        Text(app.displayName)
                            .font(.system(size: 11.2, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                            .lineLimit(1)
                        if app.isRunningOutput {
                            Circle()
                                .fill(rule.isMuted ? theme.inkTertiary.opacity(0.5) : theme.successFill)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }

                    // Compact per-app output route selector
                    Menu {
                        Button {
                            routing.setAppPreferredOutput(bundleID: app.bundleID, displayName: app.displayName, outputUID: nil)
                        } label: {
                            HStack {
                                Text(l10n.tr("跟随系统默认输出", "Follow System Default"))
                                if rule.preferredOutputUID == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        Divider()
                        ForEach(physicalDevices) { dev in
                            Button {
                                routing.setAppPreferredOutput(bundleID: app.bundleID, displayName: app.displayName, outputUID: dev.uid)
                            } label: {
                                HStack {
                                    Text(dev.name)
                                    if rule.preferredOutputUID == dev.uid {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: rule.preferredOutputUID == nil ? "arrow.turn.down.right" : "arrow.triangle.branch")
                                .font(.system(size: 8.2, weight: .medium))
                            Text(selectedDeviceName)
                                .font(.system(size: 9.3, weight: .regular))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 7.2, weight: .medium))
                                .opacity(0.7)
                        }
                        .foregroundStyle(rule.preferredOutputUID == nil ? glass.bareGlassSecondaryInk : theme.primaryInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            glass.wellFill,
                            in: Capsule(style: .continuous)
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Spacer(minLength: 4)

                Text(rule.isMuted ? l10n.tr("静音", "Muted") : "\(effectivePercent)%")
                    .font(.system(size: 10.6, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        rule.isMuted
                            ? theme.dangerInk
                            : (isBoosted ? theme.warningInk : theme.inkPrimary)
                    )
                    .frame(minWidth: 38, alignment: .trailing)
            }

            HUDPerAppGainSlider(
                gain: rule.volume,
                isMuted: rule.isMuted,
                onToggleMute: {
                    routing.toggleAppMute(bundleID: app.bundleID, displayName: app.displayName)
                },
                onChange: { newGain in
                    routing.setAppVolume(bundleID: app.bundleID, displayName: app.displayName, volume: newGain)
                },
                onResetToUnity: {
                    routing.setAppVolume(bundleID: app.bundleID, displayName: app.displayName, volume: 1.0)
                }
            )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .overlay(
            wellShape.strokeBorder(
                contrast == .increased ? theme.controlBorder : .clear,
                lineWidth: contrast == .increased ? 1.0 : 0
            )
        )
    }

    private func savedRulesCard(rules: [PerAppAudioRule]) -> some View {
        let byUID = Dictionary(uniqueKeysWithValues: audio.physicalOutputDevices.map { ($0.uid, $0.name) })

        return PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label(l10n.tr("已保存的应用规则", "Saved App Rules"), systemImage: "bookmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    Button {
                        routing.resetAllAppRules()
                    } label: {
                        Text(l10n.tr("一键重置", "Clear All"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 4) {
                    ForEach(Array(rules.enumerated()), id: \.element.id) { idx, rule in
                        if idx > 0 {
                            Rectangle()
                                .fill(glass.hairlineSeparator)
                                .frame(height: 0.5)
                        }
                        HStack(spacing: 7) {
                            Text(rule.displayName.isEmpty ? rule.bundleID : rule.displayName)
                                .font(.system(size: 10.6, weight: .medium))
                                .foregroundStyle(theme.inkPrimary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            let volText = rule.isMuted ? l10n.tr("静音", "Muted") : "\(Int((rule.volume * 100).rounded()))%"
                            Text(volText)
                                .font(.system(size: 9.6, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(rule.isMuted ? theme.dangerInk : glass.bareGlassSecondaryInk)

                            if let uid = rule.preferredOutputUID {
                                Text(compactOutputChipLabel(byUID[uid] ?? l10n.tr("指定设备", "Custom")))
                                    .font(.system(size: 9.2, weight: .regular))
                                    .foregroundStyle(theme.inkSecondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(glass.wellFill, in: Capsule(style: .continuous))
                            }

                            Button {
                                routing.resetAppRule(bundleID: rule.bundleID)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(theme.inkTertiary)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help(l10n.tr("移除该应用规则", "Remove rule"))
                        }
                        .padding(.vertical, 3.5)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func appIconBadge(app: ActiveAudioAppInfo) -> some View {
        if let path = app.bundlePath, FileManager.default.fileExists(atPath: path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        } else {
            let symbol = fallbackAppSymbol(for: app.bundleID)
            HUDNeutralIconPlate(systemImage: symbol, size: 22, iconSize: 10.5)
        }
    }

    private func fallbackAppSymbol(for bundleID: String) -> String {
        let lower = bundleID.lowercased()
        if lower.contains("netease") || lower.contains("music") || lower.contains("spotify") || lower.contains("qqmusic") {
            return "music.note"
        }
        if lower.contains("chrome") || lower.contains("safari") || lower.contains("firefox") || lower.contains("arc") || lower.contains("edge") {
            return "globe"
        }
        if lower.contains("iina") || lower.contains("vlc") || lower.contains("quicktime") || lower.contains("infuse") {
            return "play.rectangle"
        }
        if lower.contains("zoom") || lower.contains("teams") || lower.contains("meet") || lower.contains("feishu") || lower.contains("wechat") || lower.contains("tencent") {
            return "video"
        }
        return "app"
    }

    // MARK: - TAB 3: Microphone Input & System Sound Settings

    @ViewBuilder
    private var inputTabContent: some View {
        let percent = audio.isInputMuted ? 0 : Int((audio.inputVolume * 100).rounded())

        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label(l10n.tr("麦克风输入", "Microphone Input"), systemImage: "mic")
                        .font(.system(size: 11.4, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer()
                    Text(audio.isInputMuted ? l10n.tr("已静音", "Muted") : "\(percent)%")
                        .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(audio.isInputMuted ? theme.dangerInk : theme.inkPrimary)
                }

                HUDCapsuleVolumeSlider(
                    value: audio.inputVolume,
                    isMuted: audio.isInputMuted,
                    isEnabled: audio.canSetInputVolume,
                    iconName: audio.isInputMuted ? "mic.slash.fill" : "mic.fill",
                    muteTint: theme.dangerFill,
                    onToggleMute: { state.systemControls.toggleInputMute() },
                    onChange: { state.systemControls.setInputVolume($0) }
                )

                if audio.inputDevices.isEmpty {
                    Text(l10n.tr("未检测到可用音频输入设备", "No audio input devices found"))
                        .workbenchCaption()
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(audio.inputDevices) { device in
                            inputDeviceRow(device: device, isActive: device.isDefaultInput) {
                                state.systemControls.selectInputDevice(device.id)
                            }
                        }
                    }
                }
            }
        }

        openSoundSettingsButton
    }

    private func inputDeviceRow(
        device: AudioDeviceInfo,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: device.transportType == .bluetooth ? "airpodspro" : "mic")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isActive ? theme.inkPrimary : theme.inkSecondary)
                    .frame(width: 18)

                Text(device.name)
                    .font(.system(size: 11.2, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? theme.inkPrimary : theme.inkSecondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isActive {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .prismHoverRow(
                isSelected: false,
                cornerRadius: 8,
                baseFill: isActive
                    ? (hudUsesLiquidGlass
                        ? (theme.isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.20))
                        : theme.primarySoft.opacity(0.32))
                    : (hudUsesLiquidGlass ? Color.clear : glass.wellFill)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var openSoundSettingsButton: some View {
        Button {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "gearshape")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                Text(l10n.tr("打开系统声音设置", "Open Sound Settings"))
                    .font(.system(size: 11.2, weight: .medium))
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 9, horizontalPadding: 11, height: 30))
    }

    // MARK: - Small UI Helpers

    private func compactOutputChipLabel(_ name: String) -> String {
        if name.count <= 18 { return name }
        return String(name.prefix(17)) + "…"
    }
}

// MARK: - Smart Transport Icon Heuristic

private func audioDeviceSymbol(for device: AudioDeviceInfo?) -> String {
    guard let device else { return "speaker.wave.2" }
    let lower = device.name.lowercased()
    if lower.contains("airpods max") { return "airpodsmax" }
    if lower.contains("airpods") { return "airpodspro" }
    if lower.contains("headphone") || lower.contains("earphone") || lower.contains("耳机") || lower.contains("beats") {
        return "headphones"
    }
    if lower.contains("homepod") { return "homepodmini.fill" }
    if lower.contains("speaker") || lower.contains("扬声器") || lower.contains("音箱") {
        return device.transportType == .builtIn ? "laptopcomputer" : "hifispeaker.fill"
    }
    return device.transportType.systemImage
}

// MARK: - macOS Control Center Capsule Volume Slider (0%–100%)

private struct HUDCapsuleVolumeSlider: View {
    let value: Float
    let isMuted: Bool
    let isEnabled: Bool
    let iconName: String
    var muteTint: Color? = nil
    let onToggleMute: () -> Void
    let onChange: (Float) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var dragValue: Float?
    @State private var isHoveringTrack = false
    @State private var isHoveringMute = false
    @State private var lastDispatchedValue: Float = -1

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    private var displayedLevel: CGFloat {
        if let dragValue {
            return CGFloat(min(1, max(0, dragValue)))
        }
        return isMuted ? 0 : CGFloat(min(1, max(0, value)))
    }

    var body: some View {
        let trackHeight: CGFloat = 22
        let thumbDiameter: CGFloat = 18

        HStack(spacing: 7) {
            Button(action: onToggleMute) {
                Image(systemName: iconName)
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundStyle(
                        isMuted
                            ? (muteTint ?? theme.inkTertiary)
                            : (isHoveringMute ? theme.inkPrimary : theme.inkSecondary)
                    )
                    .frame(width: 24, height: trackHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isHoveringMute ? theme.hoverFill : glass.neutralIconPlate)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isHoveringMute = $0 }
            .onDisappear { isHoveringMute = false }
            .help(isMuted ? "Unmute" : "Mute")

            GeometryReader { proxy in
                let width = max(trackHeight, proxy.size.width)
                let fillWidth = max(thumbDiameter + 4, width * displayedLevel)
                let trackShape = Capsule(style: .continuous)
                let fillColor: Color = {
                    if !isEnabled { return theme.inkTertiary.opacity(0.26) }
                    if isMuted && dragValue == nil { return theme.inkTertiary.opacity(0.22) }
                    if hudUsesLiquidGlass {
                        return theme.isDark
                            ? Color.white.opacity(0.70)
                            : Color.white.opacity(0.86)
                    }
                    return theme.primaryFill.opacity(0.82)
                }()

                ZStack(alignment: .leading) {
                    trackShape
                        .fill(
                            hudUsesLiquidGlass
                                ? (theme.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.085))
                                : glass.recessedTrackFill
                        )
                        .overlay(
                            trackShape.strokeBorder(
                                isHoveringTrack && isEnabled ? theme.controlBorder.opacity(0.45) : glass.wellStroke,
                                lineWidth: 0.5
                            )
                        )

                    if displayedLevel > 0.005 || dragValue != nil {
                        trackShape
                            .fill(fillColor)
                            .frame(width: min(width, fillWidth), height: trackHeight)
                            .animation(
                                dragValue != nil ? nil : WorkbenchMotion.dataMeter(reduceMotion: suppressMotion),
                                value: displayedLevel
                            )
                    }

                    let thumbOffset = max(2, min(width - thumbDiameter - 2, (width - thumbDiameter - 4) * displayedLevel + 2))
                    Circle()
                        .fill(isEnabled ? Color.white : theme.card)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(theme.isDark ? 0.30 : 0.16), radius: 2.2, x: 0, y: 1)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.black.opacity(theme.isDark ? 0.08 : 0.06), lineWidth: 0.5)
                        )
                        .offset(x: thumbOffset)
                        .animation(
                            dragValue != nil ? nil : WorkbenchMotion.dataMeter(reduceMotion: suppressMotion),
                            value: thumbOffset
                        )
                }
                .contentShape(trackShape)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            let raw = Float(min(1, max(0, gesture.location.x / width)))
                            dragValue = raw
                            if abs(raw - lastDispatchedValue) >= 0.015 {
                                lastDispatchedValue = raw
                                onChange(raw)
                            }
                        }
                        .onEnded { gesture in
                            guard isEnabled else { return }
                            let final = Float(min(1, max(0, gesture.location.x / width)))
                            lastDispatchedValue = final
                            onChange(final)
                            dragValue = nil
                        }
                )
            }
            .frame(height: trackHeight)
            .opacity(isEnabled ? 1.0 : 0.65)
            .onHover { isHoveringTrack = $0 }
            .onDisappear { isHoveringTrack = false }
            .accessibilityElement(children: .ignore)
            .accessibilityValue("\(Int((displayedLevel * 100).rounded()))%")
        }
    }
}

// MARK: - Compact Per-Device Slider (for Multi-Output Member Rows)

private struct HUDCompactDeviceSlider: View {
    let value: Float
    let isMuted: Bool
    let isEnabled: Bool
    let canMute: Bool
    let onToggleMute: () -> Void
    let onChange: (Float) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var dragValue: Float?
    @State private var lastDispatched: Float = -1

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    private var level: CGFloat {
        if let dragValue { return CGFloat(min(1, max(0, dragValue))) }
        return isMuted ? 0 : CGFloat(min(1, max(0, value)))
    }

    var body: some View {
        let trackHeight: CGFloat = 18
        let thumbDiameter: CGFloat = 14

        HStack(spacing: 6) {
            Button(action: onToggleMute) {
                Image(systemName: isMuted || value <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(isMuted ? theme.dangerInk : theme.inkSecondary)
                    .frame(width: 22, height: trackHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isMuted ? theme.dangerFill.opacity(0.14) : glass.neutralIconPlate)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canMute)

            GeometryReader { proxy in
                let width = max(trackHeight, proxy.size.width)
                let fillWidth = max(thumbDiameter + 4, width * level)
                let shape = Capsule(style: .continuous)
                let activeFill: Color = {
                    if isMuted && dragValue == nil { return theme.inkTertiary.opacity(0.24) }
                    if hudUsesLiquidGlass {
                        return theme.isDark ? Color.white.opacity(0.68) : Color.white.opacity(0.86)
                    }
                    return theme.primaryFill.opacity(0.82)
                }()

                ZStack(alignment: .leading) {
                    shape
                        .fill(
                            hudUsesLiquidGlass
                                ? (theme.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.085))
                                : glass.recessedTrackFill
                        )
                        .overlay(shape.strokeBorder(glass.wellStroke, lineWidth: 0.5))

                    if level > 0.005 || dragValue != nil {
                        shape
                            .fill(activeFill)
                            .frame(width: min(width, fillWidth), height: trackHeight)
                    }

                    let thumbOffset = max(2, min(width - thumbDiameter - 2, (width - thumbDiameter - 4) * level + 2))
                    Circle()
                        .fill(Color.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.14), radius: 1.8, x: 0, y: 0.8)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))
                        .offset(x: thumbOffset)
                        .animation(dragValue != nil ? nil : WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: thumbOffset)
                }
                .contentShape(shape)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            let raw = Float(min(1, max(0, gesture.location.x / width)))
                            dragValue = raw
                            if abs(raw - lastDispatched) >= 0.015 {
                                lastDispatched = raw
                                onChange(raw)
                            }
                        }
                        .onEnded { gesture in
                            guard isEnabled else { return }
                            let final = Float(min(1, max(0, gesture.location.x / width)))
                            lastDispatched = final
                            onChange(final)
                            dragValue = nil
                        }
                )
            }
            .frame(height: trackHeight)
        }
    }
}

// MARK: - Per-App 0%–200% Capsule Gain Slider (100% Tick Notch + Double-Click Reset)

private struct HUDPerAppGainSlider: View {
    let gain: Float
    let isMuted: Bool
    let onToggleMute: () -> Void
    let onChange: (Float) -> Void
    let onResetToUnity: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var dragGain: Float?
    @State private var lastDispatched: Float = -1

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    private var normalizedFraction: CGFloat {
        let activeGain: Float = {
            if let dragGain { return dragGain }
            return isMuted ? 0 : gain
        }()
        return CGFloat(min(1.0, max(0.0, activeGain / 2.0)))
    }

    var body: some View {
        let trackHeight: CGFloat = 20
        let thumbDiameter: CGFloat = 16
        let currentGain = dragGain ?? (isMuted ? 0 : gain)
        let isBoost = currentGain > 1.01

        HStack(spacing: 6) {
            Button(action: onToggleMute) {
                Image(systemName: isMuted || currentGain <= 0.005 ? "speaker.slash.fill" : (isBoost ? "speaker.wave.3.fill" : "speaker.wave.2.fill"))
                    .font(.system(size: 9.8, weight: .medium))
                    .foregroundStyle(isMuted ? theme.dangerInk : (isBoost ? theme.warningInk : theme.inkSecondary))
                    .frame(width: 24, height: trackHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(isMuted ? theme.dangerFill.opacity(0.14) : glass.neutralIconPlate)
                    )
            }
            .buttonStyle(.plain)

            GeometryReader { proxy in
                let width = max(trackHeight, proxy.size.width)
                let fillWidth = max(thumbDiameter + 4, width * normalizedFraction)
                let shape = Capsule(style: .continuous)
                let activeFill: Color = {
                    if isMuted && dragGain == nil { return theme.inkTertiary.opacity(0.24) }
                    if isBoost { return theme.warningFill.opacity(0.78) }
                    if hudUsesLiquidGlass {
                        return theme.isDark ? Color.white.opacity(0.70) : Color.white.opacity(0.86)
                    }
                    return theme.primaryFill.opacity(0.82)
                }()

                ZStack(alignment: .leading) {
                    shape
                        .fill(
                            hudUsesLiquidGlass
                                ? (theme.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.085))
                                : glass.recessedTrackFill
                        )
                        .overlay(shape.strokeBorder(glass.wellStroke, lineWidth: 0.5))

                    if normalizedFraction > 0.005 || dragGain != nil {
                        shape
                            .fill(activeFill)
                            .frame(width: min(width, fillWidth), height: trackHeight)
                    }

                    // Crisp 100% unity-gain center notch
                    Rectangle()
                        .fill(theme.inkPrimary.opacity(theme.isDark ? 0.36 : 0.24))
                        .frame(width: 1.2, height: trackHeight - 7)
                        .offset(x: width * 0.5 - 0.6)
                        .allowsHitTesting(false)

                    let thumbOffset = max(2, min(width - thumbDiameter - 2, (width - thumbDiameter - 4) * normalizedFraction + 2))
                    Circle()
                        .fill(Color.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.16), radius: 2, x: 0, y: 0.8)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))
                        .offset(x: thumbOffset)
                        .animation(dragGain != nil ? nil : WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: thumbOffset)
                }
                .contentShape(shape)
                .onTapGesture(count: 2) {
                    dragGain = nil
                    onResetToUnity()
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let rawFrac = Float(min(1, max(0, gesture.location.x / width)))
                            var rawGain = rawFrac * 2.0
                            // Subtle magnetic detent near 100% (0.97...1.03) for effortless unity reset
                            if abs(rawGain - 1.0) < 0.035 {
                                rawGain = 1.0
                            }
                            dragGain = rawGain
                            if abs(rawGain - lastDispatched) >= 0.02 {
                                lastDispatched = rawGain
                                onChange(rawGain)
                            }
                        }
                        .onEnded { gesture in
                            let rawFrac = Float(min(1, max(0, gesture.location.x / width)))
                            var finalGain = rawFrac * 2.0
                            if abs(finalGain - 1.0) < 0.035 {
                                finalGain = 1.0
                            }
                            lastDispatched = finalGain
                            onChange(finalGain)
                            dragGain = nil
                        }
                )
            }
            .frame(height: trackHeight)
        }
    }
}

// MARK: - Liquid Glass Capsule Switch Toggle

private struct HUDLiquidToggle: View {
    @Binding var isOn: Bool
    let isDisabled: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        let width: CGFloat = 34
        let height: CGFloat = 20
        let knobSize: CGFloat = 16
        let shape = Capsule(style: .continuous)

        Button {
            guard !isDisabled else { return }
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                shape
                    .fill(isOn ? theme.primaryFill.opacity(0.84) : glass.recessedTrackFill)
                    .overlay(
                        shape.strokeBorder(
                            isOn ? Color.white.opacity(theme.isDark ? 0.14 : 0.20) : glass.wellStroke,
                            lineWidth: 0.55
                        )
                    )

                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(theme.isDark ? 0.34 : 0.18), radius: 2, x: 0, y: 1)
                    .padding(2)
            }
            .frame(width: width, height: height)
            .opacity(isDisabled ? 0.45 : 1.0)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Tick-Free Anti-Echo Delay Capsule Slider (0–300 ms)

private struct HUDDelayRangeSlider: View {
    let delayMs: Int
    let maxDelayMs: Int
    let onChange: (Int) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var dragMs: Int?

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    private var activeFraction: CGFloat {
        let current = dragMs ?? delayMs
        guard maxDelayMs > 0 else { return 0 }
        return CGFloat(min(maxDelayMs, max(0, current))) / CGFloat(maxDelayMs)
    }

    var body: some View {
        let trackHeight: CGFloat = 14
        let thumbDiameter: CGFloat = 12

        GeometryReader { proxy in
            let width = max(trackHeight, proxy.size.width)
            let fillWidth = max(thumbDiameter + 2, width * activeFraction)
            let shape = Capsule(style: .continuous)

            ZStack(alignment: .leading) {
                shape
                    .fill(
                        hudUsesLiquidGlass
                            ? (theme.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.085))
                            : glass.recessedTrackFill
                    )
                    .overlay(shape.strokeBorder(glass.wellStroke, lineWidth: 0.5))

                if activeFraction > 0.005 || dragMs != nil {
                    shape
                        .fill(
                            hudUsesLiquidGlass
                                ? (theme.isDark ? Color.white.opacity(0.66) : Color.white.opacity(0.84))
                                : theme.primaryFill.opacity(0.82)
                        )
                        .frame(width: min(width, fillWidth), height: trackHeight)
                }

                let thumbOffset = max(1, min(width - thumbDiameter - 1, (width - thumbDiameter - 2) * activeFraction + 1))
                Circle()
                    .fill(Color.white)
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.16), radius: 1.5, x: 0, y: 0.7)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))
                    .offset(x: thumbOffset)
                    .animation(dragMs != nil ? nil : WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: thumbOffset)
            }
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let frac = min(1.0, max(0.0, gesture.location.x / width))
                        let ms = Int((frac * Double(maxDelayMs)).rounded())
                        dragMs = ms
                        onChange(ms)
                    }
                    .onEnded { gesture in
                        let frac = min(1.0, max(0.0, gesture.location.x / width))
                        let ms = Int((frac * Double(maxDelayMs)).rounded())
                        onChange(ms)
                        dragMs = nil
                    }
            )
        }
        .frame(height: trackHeight)
    }
}
