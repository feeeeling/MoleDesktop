import AppKit
import SwiftUI
import MoleDesktopCore

/// Five plain-language top-bar navigation destinations aligned strictly left-to-right with `⌘1`–`⌘5` (Spec §2.2).
enum MeridianTopDestination: Int, CaseIterable, Identifiable {
    case overview = 1
    case clean = 2
    case disk = 3
    case apps = 4
    case care = 5

    var id: Int { rawValue }

    var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .clean: return "sparkles"
        case .disk: return "circle.hexagongrid"
        case .apps: return "square.stack.3d.up"
        case .care: return "wrench.and.screwdriver"
        }
    }

    var shortcutDisplay: String { "⌘\(rawValue)" }

    func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .overview: return L10n.navOverview(lang)
        case .clean: return L10n.navClean(lang)
        case .disk: return L10n.navDisk(lang)
        case .apps: return L10n.navApps(lang)
        case .care: return L10n.navCare(lang)
        }
    }

    var route: WorkbenchRoute {
        switch self {
        case .overview: return .home
        case .clean: return .storage(.caches)
        case .disk: return .storage(.diskMap)
        case .apps: return .software(.applications)
        case .care: return .maintenance
        }
    }

    @MainActor
    static func active(for nav: WorkbenchNavigationStore) -> MeridianTopDestination? {
        guard !nav.isSettingsPresented else { return nil }
        switch nav.selectedDomain {
        case .home:
            return .overview
        case .storage:
            return nav.storageTab == .diskMap ? .disk : .clean
        case .software:
            return .apps
        case .maintenance:
            return .care
        }
    }
}

/// Isolated 1-second leaf view for top-bar Keep Screen On countdown pill.
/// Prevents 1Hz ticks from invalidating the top bar or main workspace.
struct KeepAwakeCountdownPill: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let keepAwake: KeepAwakeStore

    var body: some View {
        if keepAwake.isActive {
            let label = keepAwake.remainingText.isEmpty ? "∞" : keepAwake.remainingText
            Button { keepAwake.disable() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .frame(minWidth: 38, alignment: .center)
                }
                .frame(height: 18)
            }
            .buttonStyle(PrismSoftPillButtonStyle(tone: .caution, horizontalPadding: 9, verticalPadding: 4))
            .fixedSize()
            .transition(
                reduceMotion
                    ? .opacity
                    : .scale(scale: 0.90).combined(with: .opacity)
            )
            .animation(WorkbenchMotion.panelSpring(reduceMotion: reduceMotion), value: label)
            .help(l10n.tr("屏幕常亮已开启（点击关闭）", "Keep Screen On active (click to turn off)"))
            .accessibilityLabel(l10n.tr("屏幕常亮 \(label)", "Keep Screen On \(label)"))
        }
    }
}

/// Lightweight tactile press feedback for individual top-bar navigation capsules.
private struct TopCapsulePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// Native AppKit drag surface mounted in the top bar background so empty top-bar
/// space drags (and double-click zooms/minimizes) the window without intercepting
/// any foreground SwiftUI capsules or buttons.
private struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragHandleNSView {
        DragHandleNSView()
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {}

    final class DragHandleNSView: NSView {
        override var isOpaque: Bool { false }
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                switch action {
                case "Minimize":
                    window?.miniaturize(nil)
                case "None":
                    break
                default:
                    window?.performZoom(nil)
                }
                return
            }
            window?.performDrag(with: event)
        }
    }
}

/// Unified de-sidebarred 52pt Meridian × Prism Top Chrome Bar (Spec §2.2).
/// Left: clean typographic `Mole` wordmark + compact hardware subtitle, optically aligned with native traffic lights.
/// Center: 5-pill plain-language sliding capsule rail (`⌘1`–`⌘5`).
/// Right: isolated KeepAwake pill, engine status pill, `⌘K`, `⌘R`, `⌘,`.
struct MeridianTopBarView: View {
    let state: AppState
    let showTrafficLightPlaceholder: Bool
    let isCompact: Bool
    var trafficLightTrailingInset: CGFloat? = nil
    var trafficLightCenterYFromTop: CGFloat? = nil

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var capsuleNamespace
    @State private var hoveredDestination: MeridianTopDestination?
    @State private var refreshSpinDegrees: Double = 0

    private static let outerHorizontalPadding: CGFloat = 20
    private static let trafficLightBrandGap: CGFloat = 14
    private static let defaultTrafficLightTrailingX: CGFloat = 72 // Matches 20pt left + 52pt cluster (3×12 + 2×8)

    private var activeDestination: MeridianTopDestination? {
        MeridianTopDestination.active(for: state.navigation)
    }

    private var isSettingsActive: Bool {
        state.navigation.isSettingsPresented
    }

    private var cleanReclaimableBytes: Int64 {
        state.storage.cleanResult?.potentialSpaceBytes ?? 0
    }

    private var liveTrafficLightSpacerWidth: CGFloat {
        let measured = trafficLightTrailingInset ?? Self.defaultTrafficLightTrailingX
        if measured <= 0.5 {
            // Native full-screen mode hides traffic lights into the menu bar; slide brand cleanly to outer margin.
            return 0
        }
        return max(0, measured - Self.outerHorizontalPadding)
    }

    /// Self-calibrating vertical micro-offset when macOS forces traffic lights onto a
    /// non-26pt centerline (`measuredCenterY >= 18`). Equals `0` whenever alignment succeeds at `y = 26pt`.
    private var contentVerticalOffset: CGFloat {
        guard !showTrafficLightPlaceholder,
              let measuredCenterY = trafficLightCenterYFromTop,
              measuredCenterY >= 18 else {
            return 0
        }
        let idealCenterY = MeridianMetrics.topBarHeight * 0.5
        let delta = measuredCenterY - idealCenterY
        if abs(delta) <= 0.75 {
            return 0
        }
        return min(max(delta, -8), 8)
    }

    private var compactHardwareTag: String {
        let hw = state.telemetry.snapshot.hardware
        let chip: String = {
            if let range = hw.cpuModel.range(of: "Apple ") {
                let after = hw.cpuModel[range.upperBound...]
                if let paren = after.firstIndex(of: "(") {
                    return String(after[..<paren]).trimmingCharacters(in: .whitespaces)
                }
                return String(after).trimmingCharacters(in: .whitespaces)
            }
            return hw.cpuModel.isEmpty ? "Apple Silicon" : hw.cpuModel
        }()
        let disk = hw.diskSize.replacingOccurrences(of: ".0 ", with: " ")
        return disk.isEmpty ? chip : "\(chip) · \(disk)"
    }

    var body: some View {
        Group {
            if isCompact {
                HStack(spacing: 10) {
                    leftBrand
                    Spacer(minLength: 6)
                    capsuleRail
                    Spacer(minLength: 6)
                    rightControls
                }
            } else {
                ZStack {
                    HStack(spacing: 10) {
                        leftBrand
                        Spacer(minLength: 8)
                        rightControls
                    }

                    capsuleRail
                }
            }
        }
        .offset(y: contentVerticalOffset)
        .padding(.horizontal, Self.outerHorizontalPadding)
        .frame(height: MeridianMetrics.topBarHeight)
        .background {
            ZStack {
                theme.page
                if !showTrafficLightPlaceholder {
                    WindowDragHandle()
                }
            }
        }
        .onDisappear {
            hoveredDestination = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            hoveredDestination = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            hoveredDestination = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            hoveredDestination = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            hoveredDestination = nil
        }
    }

    private var leftBrand: some View {
        // Left: Pure typographic brand + hardware subtitle aligned on the 52pt traffic-light centerline
        HStack(spacing: 0) {
            if showTrafficLightPlaceholder {
                trafficLightCluster
                Spacer().frame(width: Self.trafficLightBrandGap)
            } else if liveTrafficLightSpacerWidth > 0 {
                Spacer().frame(width: liveTrafficLightSpacerWidth + Self.trafficLightBrandGap)
            }

            VStack(alignment: .leading, spacing: 0.5) {
                Text("Mole")
                    .font(.system(size: 13.5, weight: .bold))
                    .tracking(-0.2)
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
                if !isCompact {
                    Text(compactHardwareTag)
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkTertiary)
                        .lineLimit(1)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .animation(WorkbenchMotion.stageTransition(reduceMotion: reduceMotion), value: liveTrafficLightSpacerWidth)
    }

    private var rightControls: some View {
        // Right: Status & Global Quick Actions
        HStack(spacing: 6) {
            KeepAwakeCountdownPill(keepAwake: state.keepAwake)

            engineStatusPill

            chromeIconButton(
                symbol: "command",
                tooltip: "\(L10n.commandPaletteEllipsis(l10n.resolved)) (⌘K)",
                action: {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: reduceMotion)) {
                        state.navigation.toggleCommandPalette()
                    }
                }
            )

            chromeIconButton(
                symbol: "arrow.clockwise",
                tooltip: "\(L10n.refresh(l10n.resolved)) (⌘R)",
                symbolRotationDegrees: refreshSpinDegrees,
                rotationAnimation: WorkbenchMotion.dataMeter(reduceMotion: reduceMotion),
                action: {
                    if !reduceMotion {
                        refreshSpinDegrees += 360
                    }
                    state.refreshCurrentView()
                }
            )

            chromeIconButton(
                symbol: isSettingsActive ? "gearshape.fill" : "gearshape",
                tooltip: isSettingsActive
                    ? l10n.tr("返回工作台 (Esc)", "Return to Workbench (Esc)")
                    : "\(L10n.settingsEllipsis(l10n.resolved)) (⌘,)",
                isActive: isSettingsActive,
                symbolRotationDegrees: isSettingsActive ? 45 : 0,
                rotationAnimation: WorkbenchMotion.tabSlide(reduceMotion: reduceMotion),
                action: {
                    withAnimation(WorkbenchMotion.stageTransition(reduceMotion: reduceMotion)) {
                        state.toggleSettings()
                    }
                }
            )
        }
        .fixedSize(horizontal: true, vertical: false)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: reduceMotion), value: state.keepAwake.isActive)
    }

    private var trafficLightCluster: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(red: 1.0, green: 0.373, blue: 0.341))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
                .frame(width: 12, height: 12)
            Circle()
                .fill(Color(red: 0.996, green: 0.737, blue: 0.180))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
                .frame(width: 12, height: 12)
            Circle()
                .fill(Color(red: 0.157, green: 0.784, blue: 0.251))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
                .frame(width: 12, height: 12)
        }
        .accessibilityHidden(true)
    }

    private var capsuleRail: some View {
        HStack(spacing: 3) {
            ForEach(MeridianTopDestination.allCases) { dest in
                capsuleButton(dest)
            }
        }
        .padding(3)
        .frame(height: 36)
        .prismGlassSurface(
            cornerRadius: 12,
            tintOpacity: theme.isDark ? 0.65 : 0.62,
            rimColor: theme.inkPrimary.opacity(0.08)
        )
        .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 8, x: 0, y: 2)
    }

    private func capsuleButton(_ dest: MeridianTopDestination) -> some View {
        let isSelected = (dest == activeDestination)
        let isHovered = (hoveredDestination == dest)
        let pillShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let activeFill = theme.isDark ? theme.inset : theme.card
        let title = dest.title(l10n.resolved)
        let showCleanBadgeDot = (dest == .clean && cleanReclaimableBytes > 0)
        let tooltipText: String = {
            if showCleanBadgeDot {
                let formatted = ByteFormatting.formatCompactGB(cleanReclaimableBytes)
                return l10n.tr(
                    "\(title) · 可回收 \(formatted) (\(dest.shortcutDisplay))",
                    "\(title) · \(formatted) reclaimable (\(dest.shortcutDisplay))"
                )
            }
            return "\(title) (\(dest.shortcutDisplay))"
        }()

        return Button {
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion)) {
                state.navigation.apply(route: dest.route)
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: dest.systemImage)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? theme.primaryInk : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                    .frame(width: 14, height: 14)
                    .overlay(alignment: .topTrailing) {
                        if showCleanBadgeDot {
                            Circle()
                                .fill(theme.primaryFill)
                                .frame(width: 5.5, height: 5.5)
                                .overlay(
                                    Circle()
                                        .stroke(theme.card, lineWidth: 1)
                                )
                                .offset(x: 2, y: -1.5)
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .scale(scale: 0.6).combined(with: .opacity)
                                )
                        }
                    }
                    .animation(WorkbenchMotion.panelSpring(reduceMotion: reduceMotion), value: showCleanBadgeDot)

                ZStack {
                    Text(title)
                        .font(.system(size: 12.2, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.system(size: 12.2, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? theme.inkPrimary : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, isCompact ? 9 : 11)
            .frame(height: 30)
            .background {
                if isSelected {
                    pillShape
                        .fill(activeFill)
                        .overlay(pillShape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                        .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.06), radius: 4, x: 0, y: 1.5)
                        .matchedGeometryEffect(id: "activeTopCapsule", in: capsuleNamespace)
                } else if isHovered {
                    pillShape.fill(theme.hoverFill)
                }
            }
            .contentShape(pillShape)
        }
        .buttonStyle(TopCapsulePressStyle())
        .onHover { entering in
            withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: reduceMotion)) {
                hoveredDestination = entering ? dest : (hoveredDestination == dest ? nil : hoveredDestination)
            }
        }
        .help(tooltipText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var engineStatusPill: some View {
        let env = state.softwareMaintenance.environmentInfo
        let dotColor: Color = env.isAvailable ? theme.successFill : theme.warningFill
        let text: String = {
            if !env.isAvailable {
                return l10n.tr("未就绪", "No CLI")
            }
            return env.version.hasPrefix("v") ? env.version : "v\(env.version)"
        }()

        return Button {
            withAnimation(WorkbenchMotion.stageTransition(reduceMotion: reduceMotion)) {
                state.openSettings(section: .about)
            }
        } label: {
            HStack(spacing: 5) {
                PrismPulseIndicator(color: dotColor, size: 6, isActive: env.isAvailable)
                Text(text)
                    .font(.system(size: 10.8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.inkSecondary)
                    .lineLimit(1)
                    .frame(minWidth: 44, alignment: .center)
            }
        }
        .buttonStyle(
            PrismSecondaryButtonStyle(
                cornerRadius: 999,
                horizontalPadding: 8.5,
                height: 26,
                surface: .block
            )
        )
        .fixedSize()
        .help(L10n.engineSourceLabel(env.engineSource, l10n.resolved))
        .accessibilityLabel(L10n.engineSourceLabel(env.engineSource, l10n.resolved))
    }

    private func chromeIconButton(
        symbol: String,
        tooltip: String,
        isActive: Bool = false,
        symbolRotationDegrees: Double = 0,
        rotationAnimation: Animation? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                .rotationEffect(.degrees(reduceMotion ? 0 : symbolRotationDegrees))
                .animation(rotationAnimation, value: symbolRotationDegrees)
        }
        .buttonStyle(
            PrismIconButtonStyle(
                size: 28,
                cornerRadius: MeridianMetrics.controlRadius,
                isActive: isActive
            )
        )
        .help(tooltip)
        .accessibilityLabel(tooltip)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
