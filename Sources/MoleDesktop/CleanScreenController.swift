import AppKit
import ApplicationServices
import CoreGraphics
import QuartzCore
import SwiftUI
import MoleDesktopCore

/// Supported hardware cleaning lock modes.
enum CleanInputMode: Equatable, Sendable {
    /// Full-screen black overlay across all displays; locks keyboard & pointer, hold Esc 1.5s to exit.
    case cleanScreen
    /// Transparent non-blocking visual floating badge locking keyboard (and optionally pointer/trackpad);
    /// requires Accessibility permission for global event tap, hold Esc 3.0s or ⌃⌥Esc to exit.
    case cleanKeyboard(blockPointer: Bool)

    var escHoldDuration: TimeInterval {
        switch self {
        case .cleanScreen: return 1.5
        case .cleanKeyboard: return 3.0
        }
    }

    var isKeyboardOnly: Bool {
        if case .cleanKeyboard = self { return true }
        return false
    }

    var blocksPointerEvents: Bool {
        switch self {
        case .cleanScreen: return true
        case .cleanKeyboard(let blockPointer): return blockPointer
        }
    }
}

enum CleanInputActivationResult: Equatable, Sendable {
    case activated(isDegradedWindowMode: Bool)
    case requiresAccessibilityPermission
    case alreadyActive
}

/// Multi-display black overlay & transparent Keyboard Clean lock (`R3-13` + v1.2.0).
/// Escape hatches preserved: Hold Esc (1.5s screen / 3.0s keyboard), `⌘Q`, `⌃⌥Esc`, plus clickable Exit.
@MainActor
final class CleanScreenController {
    static let holdDuration: TimeInterval = 1.5

    private var windowsByScreenID: [CGDirectDisplayID: CleanOverlayWindow] = [:]
    private var fadingOutWindows: [CleanOverlayWindow] = []
    private var eventMonitor: Any?
    private var eventTap: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?
    private var screenObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var resignActiveObserver: NSObjectProtocol?
    private var trustMonitorTimer: Timer?
    private var holdTimer: Timer?
    private var escHoldStart: Date?
    private var isEscDown = false
    private var didHideCursor = false
    private var isDegradedMode = false
    private var activeMode: CleanInputMode = .cleanScreen
    private var activeLanguage: ResolvedLanguage = .en
    private let hudModel = CleanScreenHUDModel()
    private var onExitCallback: (() -> Void)?

    var isActive: Bool { !windowsByScreenID.isEmpty }
    var currentMode: CleanInputMode? { isActive ? activeMode : nil }

    deinit {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    /// Backward-compatible entry point for Clean Screen mode.
    func activate(language: ResolvedLanguage = .en, onExit: @escaping () -> Void) {
        _ = activate(mode: .cleanScreen, language: language, onExit: onExit)
    }

    /// Activates either `.cleanScreen` (black multi-display wipe) or `.cleanKeyboard(blockPointer:)`
    /// (global keyboard lock with optional mouse/trackpad blocking).
    @discardableResult
    func activate(
        mode: CleanInputMode,
        language: ResolvedLanguage = .en,
        onExit: @escaping () -> Void
    ) -> CleanInputActivationResult {
        guard !isActive else { return .alreadyActive }
        let hasAccessibility = AXIsProcessTrusted()

        // Clean Keyboard requires global Accessibility event tap to safely intercept keystrokes across apps.
        if mode.isKeyboardOnly && !hasAccessibility {
            return .requiresAccessibilityPermission
        }

        finishPendingFadeOutImmediately()
        activeMode = mode
        activeLanguage = language
        onExitCallback = onExit
        hudModel.language = language
        hudModel.mode = mode
        hudModel.holdProgress = 0
        hudModel.isHoldingEsc = false

        isDegradedMode = !hasAccessibility
        hudModel.isDegradedMode = isDegradedMode
        if mode.isKeyboardOnly {
            hudModel.statusDetail = mode.blocksPointerEvents
                ? (language == .zhHans
                   ? "已锁定全局键盘、鼠标与触控板，可安全擦拭键盘与掌托。"
                   : "Global keyboard, mouse & trackpad locked for safe cleaning.")
                : (language == .zhHans
                   ? "已锁定全局键盘输入，鼠标与触控板仍可操作。"
                   : "Global keyboard input locked while pointer remains usable.")
        } else {
            hudModel.statusDetail = hasAccessibility
                ? (language == .zhHans
                   ? "已开启全会话输入保护，擦拭时不会误触任何快捷键或窗口。"
                   : "Full session input guard active while overlay is focused.")
                : (language == .zhHans
                   ? "当前为窗口级护栏模式：未授予辅助功能权限，系统快捷键与指针仍可用。"
                   : "Window-layer guard only: Accessibility permission is not granted, so system shortcuts and pointer remain active.")
        }

        syncWindowsToCurrentScreens(animateIn: true)
        installObservers()

        if !mode.isKeyboardOnly {
            NSApp.activate(ignoringOtherApps: true)
            if !isDegradedMode {
                hideCursorIfNeeded()
            }
        }
        return .activated(isDegradedWindowMode: isDegradedMode)
    }

    func deactivate(immediate: Bool = false) {
        guard isActive || eventMonitor != nil || eventTap != nil || screenObserver != nil || resignActiveObserver != nil else {
            unhideCursorIfNeeded()
            return
        }

        // Release all input guards, observers, and cursor synchronously at t=0ms
        // so escape hatches are never delayed or weakened by visual fade-out.
        stopEscHold()
        removeObservers()
        unhideCursorIfNeeded()

        let outgoingWindows = Array(windowsByScreenID.values)
        windowsByScreenID.removeAll()
        for window in outgoingWindows {
            window.onKeyEvent = nil
            window.ignoresMouseEvents = true
        }

        let callback = onExitCallback
        onExitCallback = nil
        callback?()

        guard !outgoingWindows.isEmpty else { return }

        let shouldAnimateOut = !immediate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldAnimateOut {
            finishPendingFadeOutImmediately()
            fadingOutWindows = outgoingWindows
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                for window in outgoingWindows {
                    window.animator().alphaValue = 0.0
                }
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    for window in outgoingWindows {
                        window.orderOut(nil)
                        window.close()
                    }
                    self?.fadingOutWindows.removeAll { w in
                        outgoingWindows.contains { $0 === w }
                    }
                }
            })
        } else {
            for window in outgoingWindows {
                window.orderOut(nil)
                window.close()
            }
        }
    }

    private func finishPendingFadeOutImmediately() {
        guard !fadingOutWindows.isEmpty else { return }
        for window in fadingOutWindows {
            window.orderOut(nil)
            window.close()
        }
        fadingOutWindows.removeAll()
    }

    private func hideCursorIfNeeded() {
        guard !didHideCursor else { return }
        NSCursor.hide()
        didHideCursor = true
    }

    private func unhideCursorIfNeeded() {
        guard didHideCursor else { return }
        NSCursor.unhide()
        didHideCursor = false
    }

    fileprivate func enterDegradedMode(reason: String) {
        guard isActive else { return }
        teardownEventTap()
        unhideCursorIfNeeded()
        isDegradedMode = true
        hudModel.isDegradedMode = true
        hudModel.statusDetail = reason
        for window in windowsByScreenID.values {
            window.level = .floating
        }
    }

    private func syncWindowsToCurrentScreens(animateIn: Bool) {
        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first
        let primaryID = primaryScreen.flatMap(Self.displayID(for:))
        var activeIDs = Set<CGDirectDisplayID>()
        var primaryWindow: CleanOverlayWindow?
        let shouldAnimate = animateIn && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        let targetScreens = activeMode.isKeyboardOnly
            ? [primaryScreen].compactMap { $0 }
            : screens

        for screen in targetScreens {
            guard let id = Self.displayID(for: screen) else { continue }
            activeIDs.insert(id)
            let isPrimary = (id == primaryID)
            let window: CleanOverlayWindow

            let windowFrame: NSRect
            if activeMode.isKeyboardOnly {
                let width: CGFloat = 390
                let height: CGFloat = 176
                let x = screen.visibleFrame.midX - width / 2
                let y = screen.visibleFrame.maxY - height - 48
                windowFrame = NSRect(x: x, y: y, width: width, height: height)
            } else {
                windowFrame = screen.frame
            }

            if let existing = windowsByScreenID[id] {
                window = existing
                window.setFrame(windowFrame, display: true)
            } else {
                window = makeOverlayWindow(for: screen, frame: windowFrame, animateIn: shouldAnimate)
                windowsByScreenID[id] = window
            }

            let hosting = NSHostingView(
                rootView: CleanScreenOverlayView(
                    model: hudModel,
                    showHint: isPrimary || activeMode.isKeyboardOnly,
                    holdDuration: activeMode.escHoldDuration,
                    onExplicitExit: { [weak self] in self?.deactivate() }
                )
            )
            hosting.frame = NSRect(origin: .zero, size: windowFrame.size)
            window.contentView = hosting

            if isPrimary {
                primaryWindow = window
            } else {
                window.orderFrontRegardless()
            }
        }

        for (id, window) in windowsByScreenID where !activeIDs.contains(id) {
            window.orderOut(nil)
            window.close()
            windowsByScreenID.removeValue(forKey: id)
        }

        (primaryWindow ?? windowsByScreenID.values.first)?.makeKeyAndOrderFront(nil)

        if shouldAnimate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                for window in self.windowsByScreenID.values {
                    window.animator().alphaValue = 1.0
                }
            }
        } else {
            for window in windowsByScreenID.values {
                window.alphaValue = 1.0
            }
        }
    }

    private func makeOverlayWindow(for screen: NSScreen, frame: NSRect, animateIn: Bool) -> CleanOverlayWindow {
        let isKeyboardOnly = activeMode.isKeyboardOnly
        let window = CleanOverlayWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.backgroundColor = isKeyboardOnly ? .clear : .black
        window.isOpaque = !isKeyboardOnly
        window.hasShadow = isKeyboardOnly
        window.alphaValue = animateIn ? 0.0 : 1.0
        window.level = isKeyboardOnly
            ? .floating
            : (isDegradedMode ? .floating : NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = isKeyboardOnly && activeMode.blocksPointerEvents
        window.onKeyEvent = { [weak self] event in self?.handleKeyEvent(event) }
        window.setFrame(frame, display: true)
        return window
    }

    private func installObservers() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                self.syncWindowsToCurrentScreens(animateIn: false)
            }
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.deactivate(immediate: true) }
        }

        if !activeMode.isKeyboardOnly {
            resignActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isActive else { return }
                    let msg = self.activeLanguage == .zhHans
                        ? "窗口焦点已切换：已恢复鼠标指针并降级为可点击退出模式。"
                        : "Window focus changed: switched to window-layer mode with pointer restored."
                    self.enterDegradedMode(reason: msg)
                }
            }
        }

        var eventMask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
        if !isDegradedMode {
            eventMask.formUnion([
                .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                .otherMouseDown, .otherMouseUp, .otherMouseDragged,
                .scrollWheel
            ])
        }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: eventMask) { [weak self] event in
            guard let self else { return event }
            return self.handleEvent(event)
        }

        if eventMonitor == nil {
            let msg = activeLanguage == .zhHans
                ? "未能挂载输入监听：已自动切换为安全可点击退出模式。"
                : "Input monitor could not be attached: running in safe clickable-exit window mode."
            enterDegradedMode(reason: msg)
            return
        }

        if !isDegradedMode {
            if !installSessionEventTap() {
                let msg = activeLanguage == .zhHans
                    ? "会话级输入拦截不可用：已切换为窗口级护栏并显示指针与退出按钮。"
                    : "Session event tap unavailable: switched to window-layer guard with clickable exit."
                enterDegradedMode(reason: msg)
            } else {
                startTrustMonitor()
            }
        }
    }

    private func installSessionEventTap() -> Bool {
        var maskTypes: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        if activeMode.blocksPointerEvents {
            maskTypes.append(contentsOf: [
                .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                .otherMouseDown, .otherMouseUp, .otherMouseDragged,
                .scrollWheel
            ])
        }
        var cgMask: CGEventMask = 0
        for type in maskTypes {
            cgMask |= (1 << type.rawValue)
        }

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: cgMask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let controller = Unmanaged<CleanScreenController>.fromOpaque(refcon).takeUnretainedValue()
                return controller.handleCGEventTap(type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        eventTapRunLoopSource = source
        return true
    }

    private func teardownEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = eventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTapRunLoopSource = nil
        eventTap = nil
    }

    private func startTrustMonitor() {
        trustMonitorTimer?.invalidate()
        trustMonitorTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive, !self.isDegradedMode else { return }
                if !AXIsProcessTrusted() {
                    let msg = self.activeLanguage == .zhHans
                        ? "辅助功能权限已撤销：已恢复指针并切换为可点击退出模式。"
                        : "Accessibility permission revoked: switched to clickable window-layer mode."
                    self.enterDegradedMode(reason: msg)
                } else if let tap = self.eventTap, !CGEvent.tapIsEnabled(tap: tap) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                    if !CGEvent.tapIsEnabled(tap: tap) {
                        let msg = self.activeLanguage == .zhHans
                            ? "系统暂停了输入保护：已恢复指针并切换为可点击退出模式。"
                            : "Input guard was disabled by macOS: switched to clickable exit mode."
                        self.enterDegradedMode(reason: msg)
                    }
                }
            }
        }
    }

    nonisolated private func handleCGEventTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Task { @MainActor [weak self] in
                guard let self, self.isActive else { return }
                if let tap = self.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                    if !CGEvent.tapIsEnabled(tap: tap) {
                        let msg = self.activeLanguage == .zhHans
                            ? "输入保护超时：已恢复指针并切换为可点击退出模式。"
                            : "Input guard timed out: switched to clickable exit mode."
                        self.enterDegradedMode(reason: msg)
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown || type == .keyUp || type == .flagsChanged {
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags

            if type == .keyDown {
                if flags.contains(.maskCommand) && keyCode == 12 {
                    Task { @MainActor [weak self] in self?.deactivate() }
                    return nil
                }
                if keyCode == 53 && flags.contains(.maskControl) && flags.contains(.maskAlternate) {
                    Task { @MainActor [weak self] in self?.deactivate() }
                    return nil
                }
            }

            if keyCode == 53 {
                let isDown = (type == .keyDown)
                let isUp = (type == .keyUp)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if isDown { self.beginEscHoldIfNeeded() }
                    else if isUp { self.stopEscHold() }
                }
                return nil
            }
            return nil
        }

        return nil
    }

    private func removeObservers() {
        teardownEventTap()
        trustMonitorTimer?.invalidate()
        trustMonitorTimer = nil
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        if let obs = terminateObserver {
            NotificationCenter.default.removeObserver(obs)
            terminateObserver = nil
        }
        if let obs = resignActiveObserver {
            NotificationCenter.default.removeObserver(obs)
            resignActiveObserver = nil
        }
    }

    private func handleEvent(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            return handleKeyEvent(event)
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged,
             .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged,
             .scrollWheel:
            return isDegradedMode ? event : nil
        default:
            return isDegradedMode ? event : nil
        }
    }

    @discardableResult
    private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
        if event.type == .keyDown {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "q" {
                deactivate()
                return nil
            }
            if event.keyCode == 53, flags.contains(.control), flags.contains(.option) {
                deactivate()
                return nil
            }
        }

        if event.keyCode == 53 {
            if event.type == .keyDown {
                beginEscHoldIfNeeded()
            } else if event.type == .keyUp {
                stopEscHold()
            }
            return nil
        }

        return nil
    }

    private func beginEscHoldIfNeeded() {
        guard !isEscDown else { return }
        isEscDown = true
        escHoldStart = Date()
        hudModel.isHoldingEsc = true
        startHoldTimer()
    }

    private func startHoldTimer() {
        holdTimer?.invalidate()
        let duration = activeMode.escHoldDuration
        holdTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let start = self.escHoldStart, self.isEscDown else { return }
                let progress = min(1.0, Date().timeIntervalSince(start) / duration)
                self.hudModel.holdProgress = progress
                if progress >= 1.0 {
                    self.deactivate()
                }
            }
        }
    }

    private func stopEscHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        escHoldStart = nil
        isEscDown = false
        hudModel.isHoldingEsc = false
        hudModel.holdProgress = 0
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
}

private final class CleanOverlayWindow: NSWindow {
    var onKeyEvent: ((NSEvent) -> NSEvent?)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        _ = onKeyEvent?(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        _ = onKeyEvent?(event)
    }

    override func keyUp(with event: NSEvent) {
        _ = onKeyEvent?(event)
    }
}

@Observable
@MainActor
private final class CleanScreenHUDModel {
    var language: ResolvedLanguage = .en
    var mode: CleanInputMode = .cleanScreen
    var holdProgress: Double = 0
    var isHoldingEsc: Bool = false
    var isDegradedMode: Bool = false
    var statusDetail: String = ""
}

private struct CleanScreenOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var hasAppeared = false

    let model: CleanScreenHUDModel
    let showHint: Bool
    let holdDuration: TimeInterval
    let onExplicitExit: () -> Void

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let settled = hasAppeared || suppressMotion
        let isKeyboardOnly = model.mode.isKeyboardOnly
        ZStack {
            if !isKeyboardOnly {
                Color.black.ignoresSafeArea()
            }
            if showHint {
                VStack(spacing: 14) {
                    progressBadge

                    VStack(spacing: 5) {
                        Text(model.isHoldingEsc
                             ? L10n.cleanScreenHolding(model.language)
                             : (isKeyboardOnly
                                ? (model.language == .zhHans ? "键盘清洁锁定已开启" : "Keyboard Clean Lock Active")
                                : L10n.cleanScreenTitle(model.language)))
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(model.isHoldingEsc ? 0.94 : 0.78))
                        Text(L10n.cleanScreenHint(seconds: holdDuration, model.language))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.58))
                    }

                    if !model.statusDetail.isEmpty {
                        Text(model.statusDetail)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }

                    if model.isDegradedMode || (isKeyboardOnly && !model.mode.blocksPointerEvents) {
                        Button(action: onExplicitExit) {
                            Label(
                                isKeyboardOnly
                                    ? (model.language == .zhHans ? "解锁键盘" : "Unlock Keyboard")
                                    : L10n.cleanScreenExitButton(model.language),
                                systemImage: "xmark.circle.fill"
                            )
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(CleanScreenExitButtonStyle())
                        .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            isKeyboardOnly
                                ? Color.black.opacity(0.84)
                                : Color.white.opacity(model.isHoldingEsc ? 0.10 : 0.06)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(model.isHoldingEsc ? 0.28 : 0.14), lineWidth: 1)
                )
                .scaleEffect(settled ? 1.0 : 0.97)
                .opacity(settled ? 1.0 : 0.0)
                .animation(suppressMotion ? nil : .easeOut(duration: 0.14), value: model.isHoldingEsc)
                .onAppear {
                    if suppressMotion {
                        hasAppeared = true
                    } else if !hasAppeared {
                        withAnimation(.easeOut(duration: 0.22)) {
                            hasAppeared = true
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var progressBadge: some View {
        let trimAnimation: Animation? = suppressMotion
            ? nil
            : (model.isHoldingEsc ? .linear(duration: 1.0 / 60.0) : .easeOut(duration: 0.18))

        ZStack {
            if model.isHoldingEsc && !suppressMotion {
                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: 6)
                    .frame(width: 48, height: 48)
                    .transition(.opacity)
            }

            Circle()
                .stroke(Color.white.opacity(model.isHoldingEsc ? 0.28 : 0.16), lineWidth: 2)
                .frame(width: 48, height: 48)

            if !suppressMotion {
                Circle()
                    .trim(from: 0, to: CGFloat(model.holdProgress))
                    .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 48, height: 48)
                    .animation(trimAnimation, value: model.holdProgress)
            }

            if model.isHoldingEsc {
                if suppressMotion {
                    Text("\(Int((model.holdProgress * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.92))
                } else {
                    let remaining = max(0, holdDuration * (1.0 - model.holdProgress))
                    Text(String(format: "%.1fs", remaining))
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.94))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.linear(duration: 0.08), value: Int((remaining * 10).rounded()))
                }
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.72))
            }
        }
        .scaleEffect(model.isHoldingEsc && !suppressMotion ? 1.04 : 1.0)
        .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: model.isHoldingEsc)
    }
}

private struct CleanScreenExitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration)
    }

    private struct BodyView: View {
        let configuration: Configuration

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
        @State private var isHovered = false

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            let pressed = configuration.isPressed
            let shape = Capsule(style: .continuous)

            configuration.label
                .foregroundStyle(Color.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 6.5)
                .background(
                    Color.white.opacity(pressed ? 0.80 : (isHovered ? 1.0 : 0.92)),
                    in: shape
                )
                .contentShape(shape)
                .scaleEffect(pressed && !suppressMotion ? 0.97 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
        }
    }
}
