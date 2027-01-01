import SwiftUI
import MoleDesktopCore

// MARK: - HUD Network & Bluetooth Main Card

/// System Triad (2/3): Balanced dual-column compact card pairing Wi-Fi / live network speed
/// on the left with Bluetooth status & primary peripheral battery on the right.
struct HUDNetworkBluetoothModuleCard: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var isWiFiHovered = false
    @State private var isWiFiToggleHovered = false
    @State private var isBluetoothHovered = false
    @State private var isTogglingWiFi = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }
    private var wifi: WiFiSnapshot { state.systemControls.wifi }
    private var bluetooth: BluetoothSnapshot { state.systemControls.bluetooth }
    private var netTraffic: NetworkTrafficSnapshot? { state.hudTelemetry.networkTraffic }
    private var isDetailOpen: Bool { state.hudTelemetry.activeDetailPage == .networkBluetooth }

    var body: some View {
        HStack(spacing: 8) {
            wifiCompactTile
            bluetoothCompactTile
        }
    }

    private var wifiCompactTile: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous)
        let activeNetwork = wifi.isConnected || wifi.hasActiveEthernet
        let subtitle: String = {
            if let traffic = netTraffic, traffic.rxBytesPerSec > 1024 || traffic.txBytesPerSec > 1024 {
                return "↓ \(ByteFormatting.formatRateMBs(traffic.rxMBs))"
            }
            if let rssi = wifi.rssi {
                return signalQualityLabel(rssi: rssi)
            }
            if wifi.hasActiveEthernet {
                return wifi.ethernetInterfaceName ?? l10n.tr("有线网络", "Ethernet")
            }
            return wifi.isPoweredOn
                ? l10n.tr("待连接", "Idle")
                : l10n.tr("已关闭", "Off")
        }()

        return HStack(spacing: 8) {
            Button {
                guard !isTogglingWiFi else { return }
                isTogglingWiFi = true
                Task {
                    await state.systemControls.toggleWiFiPower()
                    isTogglingWiFi = false
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            wifi.isPoweredOn
                                ? theme.primaryFill.opacity(theme.isDark ? 0.22 : 0.14)
                                : glass.neutralIconPlate
                        )
                        .frame(width: 26, height: 26)
                    if isTogglingWiFi {
                        PrismScanningRing(size: 12, lineWidth: 1.6, tint: wifi.isPoweredOn ? theme.primaryInk : theme.inkSecondary)
                    } else {
                        Image(systemName: wifi.isPoweredOn ? (wifi.isConnected ? "wifi" : "wifi.exclamationmark") : "wifi.slash")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(wifi.isPoweredOn ? theme.primaryInk : theme.inkTertiary)
                    }
                }
                .overlay(
                    Circle()
                        .strokeBorder(
                            wifi.isPoweredOn
                                ? theme.primaryFill.opacity(isWiFiToggleHovered ? 0.45 : 0.24)
                                : (isWiFiToggleHovered ? glass.wellStroke : .clear),
                            lineWidth: 0.65
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(!wifi.isAvailable || isTogglingWiFi)
            .onHover { isWiFiToggleHovered = $0 }
            .onDisappear { isWiFiToggleHovered = false }
            .help(wifi.isPoweredOn ? l10n.tr("关闭 Wi-Fi", "Turn Wi-Fi Off") : l10n.tr("开启 Wi-Fi", "Turn Wi-Fi On"))

            Button {
                state.hudTelemetry.toggleDetailPage(.networkBluetooth)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(wifi.displayNetworkName(l10n.resolved))
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(activeNetwork ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if let rssi = wifi.rssi {
                            Circle()
                                .fill(signalColor(rssi: rssi))
                                .frame(width: 4.5, height: 4.5)
                        }
                        Text(subtitle)
                            .font(.system(size: 9.8, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(glass.cardFill)
                if isWiFiHovered {
                    shape.fill(theme.hoverFill)
                }
            }
        }
        .overlay {
            if isDetailOpen {
                shape.strokeBorder(theme.primaryFill.opacity(0.42), lineWidth: 1.0)
            } else if hudUsesLiquidGlass && contrast != .increased {
                shape.strokeBorder(glass.cardBorderGradient, lineWidth: 0.5)
            } else {
                shape.strokeBorder(
                    contrast == .increased ? theme.controlBorder : theme.cardOpticalStroke,
                    lineWidth: contrast == .increased ? 1.0 : 0.75
                )
            }
        }
        .animation(WorkbenchMotion.hover(entering: isWiFiHovered, reduceMotion: suppressMotion), value: isWiFiHovered)
        .onHover { isWiFiHovered = $0 }
        .onDisappear { isWiFiHovered = false }
    }

    private var bluetoothCompactTile: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous)
        let authStatus = bluetooth.authorizationStatus
        let isRequestingAuth = state.systemControls.isRequestingBluetoothAuthorization
        let connected = bluetooth.connectedDevices
        let firstWithBattery = connected.first(where: { primaryBatteryPercent(for: $0) != nil })
        let firstBattery = firstWithBattery.flatMap { primaryBatteryPercent(for: $0) }
        let subtitle: String = {
            if !authStatus.isAuthorized {
                if isRequestingAuth {
                    return l10n.tr("等待系统授权…", "Waiting for prompt…")
                }
                if let authSubtitle = authStatus.compactSubtitle(l10n.resolved) {
                    return authSubtitle
                }
            }
            if let dev = firstWithBattery {
                return dev.name
            }
            if !connected.isEmpty {
                return l10n.count(connected.count, zhUnit: "台已连接", enSingular: "connected", enPlural: "connected")
            }
            return bluetooth.isPoweredOn
                ? l10n.tr("未连接设备", "No devices")
                : l10n.tr("蓝牙已关闭", "Bluetooth Off")
        }()

        let btCircleFill: Color = {
            if !authStatus.isAuthorized {
                return glass.neutralIconPlate
            }
            return glass.neutralIconPlate
        }()
        let btIconTint: Color = {
            if !authStatus.isAuthorized {
                return authStatus == .notDetermined ? theme.inkSecondary : theme.warningInk
            }
            return bluetooth.isPoweredOn
                ? theme.inkPrimary.opacity(0.84)
                : theme.inkTertiary
        }()

        return HStack(spacing: 8) {
            Button {
                state.hudTelemetry.toggleDetailPage(.networkBluetooth)
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(btCircleFill)
                            .frame(width: 26, height: 26)
                        if isRequestingAuth {
                            PrismScanningRing(size: 12, lineWidth: 1.6, tint: theme.inkSecondary)
                        } else {
                            Image(
                                systemName: !authStatus.isAuthorized
                                    ? (authStatus == .notDetermined ? "hand.raised" : "exclamationmark.shield")
                                    : (bluetooth.isPoweredOn ? "wave.3.right" : "wave.3.right.circle")
                            )
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(btIconTint)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4.5) {
                            Text(l10n.tr("蓝牙", "Bluetooth"))
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(theme.inkPrimary)
                                .lineLimit(1)

                            if authStatus.isAuthorized {
                                if let batt = firstBattery {
                                    Text("\(batt)%")
                                        .font(.system(size: 9.6, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(batteryTint(batt))
                                        .fixedSize()
                                } else if !connected.isEmpty {
                                    Text("\(connected.count)")
                                        .font(.system(size: 9.6, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(glass.bareGlassSecondaryInk)
                                }
                            }
                        }

                        Text(subtitle)
                            .font(.system(size: 9.8, weight: .regular))
                            .foregroundStyle(!authStatus.isAuthorized ? (authStatus == .notDetermined ? glass.bareGlassSecondaryInk : theme.warningInk) : glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !authStatus.isAuthorized, let badgeTitle = authStatus.compactBadgeTitle(l10n.resolved) {
                Button {
                    if authStatus == .notDetermined {
                        state.systemControls.requestBluetoothAuthorization()
                    } else {
                        state.systemControls.openBluetoothPrivacySettings()
                    }
                } label: {
                    Text(badgeTitle)
                        .font(.system(size: 9.4, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
                .buttonStyle(
                    HUDGlassPillButtonStyle(
                        emphasis: authStatus == .notDetermined ? .neutral : .subtleCaution,
                        horizontalPadding: 6.5,
                        verticalPadding: 2.5
                    )
                )
                .disabled(isRequestingAuth)
                .help(authStatus.primaryActionTitle(l10n.resolved) ?? "")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(glass.cardFill)
                if isBluetoothHovered {
                    shape.fill(theme.hoverFill)
                }
            }
        }
        .overlay {
            if isDetailOpen {
                shape.strokeBorder(theme.primaryFill.opacity(0.42), lineWidth: 1.0)
            } else if hudUsesLiquidGlass && contrast != .increased {
                shape.strokeBorder(glass.cardBorderGradient, lineWidth: 0.5)
            } else {
                shape.strokeBorder(
                    contrast == .increased ? theme.controlBorder : theme.cardOpticalStroke,
                    lineWidth: contrast == .increased ? 1.0 : 0.75
                )
            }
        }
        .contentShape(shape)
        .animation(WorkbenchMotion.hover(entering: isBluetoothHovered, reduceMotion: suppressMotion), value: isBluetoothHovered)
        .onHover { isBluetoothHovered = $0 }
        .onDisappear { isBluetoothHovered = false }
    }

    private func primaryBatteryPercent(for dev: BluetoothDeviceInfo) -> Int? {
        if let p = dev.batteryPercent { return p }
        if let l = dev.leftBatteryPercent, let r = dev.rightBatteryPercent { return min(l, r) }
        return dev.leftBatteryPercent ?? dev.rightBatteryPercent ?? dev.caseBatteryPercent
    }

    private func signalQualityLabel(rssi: Int) -> String {
        if rssi >= -55 { return l10n.tr("信号极佳 · \(rssi) dBm", "Excellent · \(rssi) dBm") }
        if rssi >= -67 { return l10n.tr("信号良好 · \(rssi) dBm", "Good · \(rssi) dBm") }
        if rssi >= -78 { return l10n.tr("信号一般 · \(rssi) dBm", "Fair · \(rssi) dBm") }
        return l10n.tr("信号较弱 · \(rssi) dBm", "Weak · \(rssi) dBm")
    }

    private func signalColor(rssi: Int) -> Color {
        if rssi >= -67 { return theme.successFill.opacity(0.75) }
        if rssi >= -78 { return theme.warningFill }
        return theme.dangerFill
    }

    private func batteryTint(_ percent: Int) -> Color {
        if percent <= 15 { return theme.dangerInk }
        if percent <= 30 { return theme.warningInk }
        return glass.bareGlassSecondaryInk
    }
}

// MARK: - HUD Network & Bluetooth Detail View

struct HUDNetworkBluetoothDetailView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var wifi: WiFiSnapshot { state.systemControls.wifi }
    private var bluetooth: BluetoothSnapshot { state.systemControls.bluetooth }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeader
            }
            wifiSection
            if wifi.hasActiveEthernet {
                ethernetCard
            }
            bluetoothSection
        }
        .task {
            guard !isOffscreenCapture else { return }
            await state.systemControls.refreshAll()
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
                Text(l10n.tr("Wi-Fi 与蓝牙", "Wi-Fi & Bluetooth"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.inkPrimary)
                Text(l10n.tr("网络诊断、外设电量与一键连断", "Network diagnostics & peripherals"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                Task { await state.systemControls.refreshAll() }
            } label: {
                if state.systemControls.isRefreshing {
                    PrismScanningRing(size: 13, lineWidth: 1.8)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                }
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .disabled(state.systemControls.isRefreshing)
            .help(L10n.refresh(l10n.resolved))
        }
    }

    private var wifiSection: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    HUDNeutralIconPlate(
                        systemImage: wifi.isPoweredOn ? "wifi" : "wifi.slash",
                        size: 24,
                        iconSize: 11.2,
                        tint: wifi.isPoweredOn ? theme.inkPrimary.opacity(0.84) : theme.inkTertiary
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Wi-Fi")
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                        Text(wifi.displayNetworkName(l10n.resolved))
                            .font(.system(size: 10.2, weight: .regular))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { wifi.isPoweredOn },
                        set: { newValue in
                            Task { await state.systemControls.setWiFiPower(newValue) }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(theme.primaryFill)
                    .controlSize(.small)
                    .disabled(!wifi.isAvailable)
                }

                if wifi.isSSIDRedactedByLocationPrivacy {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 7) {
                            Image(systemName: "location.slash")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.warningInk)
                            Text(l10n.tr("macOS 隐私策略已隐藏 Wi-Fi 名称", "macOS Location Privacy hides Wi-Fi SSID"))
                                .font(.system(size: 10.2, weight: .regular))
                                .foregroundStyle(theme.inkSecondary)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            Button(l10n.tr("授予定位", "Grant")) {
                                state.systemControls.openLocationPrivacySettings()
                            }
                            .buttonStyle(HUDGlassPillButtonStyle(emphasis: .subtleCaution, horizontalPadding: 8, verticalPadding: 3))
                            .font(.system(size: 10, weight: .medium))
                        }

                        SystemPermissionAppDragGuideView(style: .compactHUD, showHelperLine: false)
                    }
                    .padding(8)
                    .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.warningInk.opacity(theme.isDark ? 0.26 : 0.20), lineWidth: 0.65)
                    )
                }

                if wifi.isConnected {
                    Rectangle()
                        .fill(glass.hairlineSeparator)
                        .frame(height: 0.5)

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        if let rssi = wifi.rssi {
                            metricTile(
                                label: l10n.tr("信号强度 (RSSI)", "Signal (RSSI)"),
                                value: "\(rssi) dBm"
                            )
                        }
                        if let noise = wifi.noise {
                            metricTile(
                                label: l10n.tr("底噪 (Noise)", "Noise Floor"),
                                value: "\(noise) dBm"
                            )
                        }
                        if let band = wifi.channelBand {
                            let chText = wifi.channel.map { " · Ch \($0)" } ?? ""
                            metricTile(
                                label: l10n.tr("频段 / 信道", "Band / Channel"),
                                value: "\(band)\(chText)"
                            )
                        } else if let ch = wifi.channel {
                            metricTile(label: l10n.tr("信道", "Channel"), value: "Ch \(ch)")
                        }
                        if let rate = wifi.transmitRateMbps {
                            metricTile(
                                label: l10n.tr("协商速率", "Tx Rate"),
                                value: "\(Int(rate.rounded())) Mbps"
                            )
                        }
                        if let ip = wifi.ipAddress {
                            metricTile(
                                label: l10n.tr("IP 地址", "IP Address"),
                                value: ip
                            )
                        }
                        if let iface = wifi.interfaceName {
                            metricTile(
                                label: l10n.tr("网络接口", "Interface"),
                                value: iface
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }

                Button {
                    state.systemControls.openNetworkSettings()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "network")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.inkSecondary)
                        Text(l10n.tr("打开网络设置", "Open Network Settings"))
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundStyle(theme.inkTertiary)
                    }
                }
                .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 8, horizontalPadding: 10, height: 28))
            }
        }
    }

    private var ethernetCard: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            HStack(spacing: 9) {
                HUDNeutralIconPlate(systemImage: "cable.connector.horizontal", size: 24, iconSize: 11.2)
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text(l10n.tr("有线以太网", "Ethernet"))
                            .font(.system(size: 11.6, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                        HUDQuietStatusLabel(
                            text: l10n.tr("已连接", "Active"),
                            dotColor: theme.successFill.opacity(0.80),
                            textColor: glass.bareGlassSecondaryInk,
                            fontSize: 9.8
                        )
                    }
                    Text("\(wifi.ethernetInterfaceName ?? "en") · \(wifi.ethernetIPAddress ?? "—")")
                        .font(.system(size: 10.2, weight: .regular, design: .monospaced))
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var bluetoothSection: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    HUDNeutralIconPlate(systemImage: "wave.3.right", size: 24, iconSize: 11.2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.tr("蓝牙与外设电量", "Bluetooth & Peripherals"))
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                        Text(
                            l10n.tr(
                                "\(bluetooth.connectedDevices.count) 台已连接 · 共 \(bluetooth.devices.count) 台",
                                "\(bluetooth.connectedDevices.count) connected · \(bluetooth.devices.count) total"
                            )
                        )
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                    }
                    Spacer()
                }

                if !bluetooth.authorizationStatus.isAuthorized {
                    bluetoothAuthorizationGuidanceCard(status: bluetooth.authorizationStatus)
                }

                if bluetooth.devices.isEmpty {
                    Text(l10n.tr("暂未检测到已配对蓝牙外设", "No paired Bluetooth peripherals detected"))
                        .font(.system(size: 10.4, weight: .regular))
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(bluetooth.devices) { device in
                            bluetoothDeviceRow(device)
                        }
                    }
                }

                Button {
                    state.systemControls.openBluetoothSettings()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.inkSecondary)
                        Text(l10n.tr("打开蓝牙设置", "Open Bluetooth Settings"))
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundStyle(theme.inkTertiary)
                    }
                }
                .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 8, horizontalPadding: 10, height: 28))
            }
        }
    }

    private func bluetoothDeviceRow(_ device: BluetoothDeviceInfo) -> some View {
        let isPending = state.systemControls.pendingBluetoothAddress == device.address
        let hasSplitEarbuds = device.leftBatteryPercent != nil || device.rightBatteryPercent != nil || device.caseBatteryPercent != nil

        return HStack(spacing: 8) {
            Image(systemName: device.category.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(device.isConnected ? theme.primaryInk : theme.inkTertiary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Text(device.name)
                        .font(.system(size: 11.4, weight: device.isConnected ? .semibold : .medium))
                        .foregroundStyle(device.isConnected ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                    if device.isConnected {
                        Circle()
                            .fill(theme.successFill)
                            .frame(width: 5.5, height: 5.5)
                    }
                }

                if hasSplitEarbuds {
                    HStack(spacing: 4) {
                        if let left = device.leftBatteryPercent {
                            miniBatteryPill(prefix: "L", percent: left)
                        }
                        if let right = device.rightBatteryPercent {
                            miniBatteryPill(prefix: "R", percent: right)
                        }
                        if let box = device.caseBatteryPercent {
                            miniBatteryPill(prefix: l10n.tr("盒", "C"), percent: box)
                        }
                    }
                } else if let primary = device.batteryPercent {
                    miniBatteryPill(prefix: nil, percent: primary)
                }
            }

            Spacer(minLength: 4)

            if bluetooth.authorizationStatus.isAuthorized {
                Button {
                    Task { await state.systemControls.toggleBluetoothDeviceConnection(device) }
                } label: {
                    if isPending {
                        PrismScanningRing(size: 12, lineWidth: 1.7)
                            .frame(minWidth: 44)
                    } else {
                        Text(device.isConnected ? l10n.tr("断开", "Disconnect") : l10n.tr("连接", "Connect"))
                            .font(.system(size: 10, weight: .medium))
                    }
                }
                .buttonStyle(
                    HUDGlassPillButtonStyle(
                        emphasis: device.isConnected ? .neutral : .subtleAccent,
                        horizontalPadding: 8,
                        verticalPadding: 3
                    )
                )
                .disabled(state.systemControls.pendingBluetoothAddress != nil)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .prismHoverRow(
            isSelected: false,
            cornerRadius: 8,
            baseFill: hudUsesLiquidGlass ? glass.wellFill : theme.block.opacity(0.65)
        )
    }

    private func bluetoothAuthorizationGuidanceCard(status: BluetoothAuthorizationStatus) -> some View {
        let isNotDetermined = status == .notDetermined
        let isRequesting = state.systemControls.isRequestingBluetoothAuthorization
        let isRechecking = state.systemControls.isRefreshingBluetooth || state.systemControls.isRefreshing
        let accentInk = isNotDetermined ? theme.inkPrimary : theme.warningInk
        let strokeTint = isNotDetermined ? glass.wellStroke : theme.warningInk.opacity(theme.isDark ? 0.30 : 0.22)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 7.5) {
                Image(systemName: isNotDetermined ? "hand.raised" : "exclamationmark.shield")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isNotDetermined ? theme.inkSecondary : theme.warningInk)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2.5) {
                    if let title = status.guidanceTitle(l10n.resolved) {
                        Text(title)
                            .font(.system(size: 11.2, weight: .semibold))
                            .foregroundStyle(accentInk)
                    }
                    if let message = status.guidanceMessage(l10n.resolved) {
                        Text(message)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            HStack(spacing: 6) {
                if let primaryTitle = status.primaryActionTitle(l10n.resolved) {
                    if isNotDetermined {
                        Button {
                            state.systemControls.requestBluetoothAuthorization()
                        } label: {
                            HStack(spacing: 5) {
                                if isRequesting {
                                    PrismScanningRing(size: 11, lineWidth: 1.6, tint: theme.primaryInk)
                                } else {
                                    Image(systemName: "checkmark.shield")
                                        .font(.system(size: 10, weight: .medium))
                                }
                                Text(isRequesting ? l10n.tr("等待授权…", "Requesting…") : primaryTitle)
                                    .font(.system(size: 10.4, weight: .medium))
                            }
                        }
                        .buttonStyle(HUDGlassActionButtonStyle(emphasis: .subtleAccent, cornerRadius: 7.5, horizontalPadding: 10, height: 26))
                        .disabled(isRequesting)
                    } else {
                        Button {
                            state.systemControls.openBluetoothPrivacySettings()
                        } label: {
                            HStack(spacing: 4.5) {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 10, weight: .medium))
                                Text(primaryTitle)
                                    .font(.system(size: 10.4, weight: .medium))
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 8.6, weight: .medium))
                            }
                        }
                        .buttonStyle(HUDGlassActionButtonStyle(emphasis: .subtleCaution, cornerRadius: 7.5, horizontalPadding: 10, height: 26))
                    }
                }

                Button {
                    Task { await state.systemControls.refreshBluetoothNow() }
                } label: {
                    HStack(spacing: 4) {
                        if isRechecking {
                            PrismScanningRing(size: 10.5, lineWidth: 1.5)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9.6, weight: .medium))
                        }
                        Text(BluetoothAuthorizationStatus.recheckActionTitle(l10n.resolved))
                            .font(.system(size: 10.2, weight: .medium))
                    }
                }
                .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 7.5, horizontalPadding: 9, height: 26))
                .disabled(isRechecking)

                Spacer(minLength: 0)
            }

            if !isNotDetermined {
                Rectangle()
                    .fill(glass.hairlineSeparator)
                    .frame(height: 0.5)

                SystemPermissionAppDragGuideView(style: .compactHUD)
            }
        }
        .padding(9.5)
        .background(glass.wellFill, in: shape)
        .overlay(
            shape.strokeBorder(strokeTint, lineWidth: 0.65)
        )
    }

    private func miniBatteryPill(prefix: String?, percent: Int) -> some View {
        let fg: Color = percent <= 15 ? theme.dangerInk : (percent <= 30 ? theme.warningInk : glass.bareGlassSecondaryInk)
        let label = prefix.map { "\($0) \(percent)%" } ?? "\(percent)%"

        return Text(label)
            .font(.system(size: 9.4, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(fg)
    }

    private func metricTile(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(glass.bareGlassSecondaryInk)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}
