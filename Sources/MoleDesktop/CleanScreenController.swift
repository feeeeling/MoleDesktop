import AppKit
import ApplicationServices
import CoreGraphics
import QuartzCore
import SwiftUI

/// Multi-display black overlay for wiping screen/keyboard safely (`R3-13`).
/// Hardened safety guarantees:
/// - Separates display blackout from input interception capability.
/// - When Accessibility is granted, installs a session-level `CGEventTap` + local monitor for full input guard.
/// - Handles tap creation failure, `tapDisabledByTimeout` / `tapDisabledByUserInput`, window focus loss
///   (`didResignActiveNotification`), and runtime permission revocation by immediately restoring the cursor
///   (`NSCursor.unhide()`) and dropping into honest window-layer degraded mode with a clickable Exit button.
/// - Unified 1.5s Esc hold unlock + unconditional `⌘Q` & `⌃⌥Esc` emergency exits.
/// - Honors `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` for overlay transitions.
@MainActor
final class CleanScreenController {
    static let holdDuration: TimeInterval = 1.5

    private var windowsByScreenID: [CGDirectDisplayID: CleanOverlayWindow] = [:]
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
    private let hudModel = CleanScreenHUDModel()
    private var onExitCallback: (() -> Void)?

    var isActive: Bool { !windowsByScreenID.isEmpty }

    deinit {
        // Best-effort cleanup if controller is released unexpectedly.
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    func activate(onExit: @escaping () -> Void) {
        guard !isActive else { return }
        onExitCallback = onExit
        hudModel.holdProgress = 0
        hudModel.isHoldingEsc = false

        let hasAccessibility = AXIsProcessTrusted()
        isDegradedMode = !hasAccessibility
        hudModel.isDegradedMode = isDegradedMode
        hudModel.statusDetail = hasAccessibility
            ? "Full session input guard active while overlay is focused."
            : "Window-layer guard only: Accessibility permission is not granted, so system shortcuts and pointer remain active."

        syncWindowsToCurrentScreens(animateIn: true)
        installObservers()

        NSApp.activate(ignoringOtherApps: true)
        if !isDegradedMode {
            hideCursorIfNeeded()
        }
    }

    func deactivate() {
        guard isActive || eventMonitor != nil || eventTap != nil || screenObserver != nil || resignActiveObserver != nil else {
            unhideCursorIfNeeded()
            return
        }

        stopEscHold()
        removeObservers()

        for window in windowsByScreenID.values {
            window.orderOut(nil)
            window.close()
        }
        windowsByScreenID.removeAll()

        unhideCursorIfNeeded()

        let callback = onExitCallback
        onExitCallback = nil
        callback?()
    }

    // MARK: - Balanced Cursor Management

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

    // MARK: - Safe Fallback to Degraded Mode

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

    // MARK: - Multi-Display Hot-Plug Synchronization

    private func syncWindowsToCurrentScreens(animateIn: Bool) {
        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first
        let primaryID = primaryScreen.flatMap(Self.displayID(for:))
        var activeIDs = Set<CGDirectDisplayID>()
        var primaryWindow: CleanOverlayWindow?
        let shouldAnimate = animateIn && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        for screen in screens {
            guard let id = Self.displayID(for: screen) else { continue }
            activeIDs.insert(id)
            let isPrimary = (id == primaryID)
            let window: CleanOverlayWindow

            if let existing = windowsByScreenID[id] {
                window = existing
                window.setFrame(screen.frame, display: true)
            } else {
                window = makeOverlayWindow(for: screen, animateIn: shouldAnimate)
                windowsByScreenID[id] = window
            }

            let hosting = NSHostingView(
                rootView: CleanScreenOverlayView(
                    model: hudModel,
                    showHint: isPrimary,
                    holdDuration: Self.holdDuration,
                    onExplicitExit: { [weak self] in self?.deactivate() }
                )
            )
            hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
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
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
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

    private func makeOverlayWindow(for screen: NSScreen, animateIn: Bool) -> CleanOverlayWindow {
        let window = CleanOverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.alphaValue = animateIn ? 0.0 : 1.0
        window.level = isDegradedMode ? .floating : NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = false
        window.onKeyEvent = { [weak self] event in self?.handleKeyEvent(event) }
        window.setFrame(screen.frame, display: true)
        return window
    }

    // MARK: - Observers, Session Event Tap & Recovery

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
            Task { @MainActor in self?.deactivate() }
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                // Never leave cursor hidden or full input guard stuck if another app takes focus.
                self.enterDegradedMode(
                    reason: "Window focus changed: switched to window-layer mode with pointer restored so you cannot be trapped."
                )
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
            enterDegradedMode(
                reason: "Input monitor could not be attached: running in safe clickable-exit window mode."
            )
            return
        }

        if !isDegradedMode {
            if !installSessionEventTap() {
                enterDegradedMode(
                    reason: "Session event tap unavailable: switched to window-layer guard with pointer visible and clickable exit."
                )
            } else {
                startTrustMonitor()
            }
        }
    }

    private func installSessionEventTap() -> Bool {
        let maskTypes: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
            .scrollWheel
        ]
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
                    self.enterDegradedMode(
                        reason: "Accessibility permission was revoked: pointer restored and switched to clickable window-layer mode."
                    )
                } else if let tap = self.eventTap, !CGEvent.tapIsEnabled(tap: tap) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                    if !CGEvent.tapIsEnabled(tap: tap) {
                        self.enterDegradedMode(
                            reason: "Input guard was disabled by macOS: pointer restored and switched to clickable exit mode."
                        )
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
                        self.enterDegradedMode(
                            reason: "Input guard timed out: pointer restored and switched to clickable exit mode."
                        )
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown || type == .keyUp || type == .flagsChanged {
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags

            // Emergency Cmd+Q (keyCode 12 = Q) or Ctrl+Option+Esc (keyCode 53)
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

        // Swallow pointer/scroll events while full session tap is active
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
        let duration = Self.holdDuration
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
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
    var holdProgress: Double = 0
    var isHoldingEsc: Bool = false
    var isDegradedMode: Bool = false
    var statusDetail: String = ""
}

private struct CleanScreenOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: CleanScreenHUDModel
    let showHint: Bool
    let holdDuration: TimeInterval
    let onExplicitExit: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if showHint {
                VStack(spacing: 14) {
                    progressBadge

                    VStack(spacing: 4) {
                        Text(model.isHoldingEsc ? "Keep Holding Esc…" : "Clean Screen Active")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.white.opacity(model.isHoldingEsc ? 0.90 : 0.72))
                        Text(String(format: "Hold Esc for %.1fs · Instant exit: ⌘Q or ⌃⌥Esc", holdDuration))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.54))
                    }

                    if !model.statusDetail.isEmpty {
                        Text(model.statusDetail)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 340)
                    }

                    if model.isDegradedMode {
                        Button(action: onExplicitExit) {
                            Label("Exit Clean Screen", systemImage: "xmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.92), in: Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(model.isHoldingEsc ? 0.09 : 0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(model.isHoldingEsc ? 0.24 : 0.14), lineWidth: 1)
                )
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.isHoldingEsc)
            }
        }
    }

    @ViewBuilder
    private var progressBadge: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(model.isHoldingEsc ? 0.28 : 0.16), lineWidth: 2)
                .frame(width: 48, height: 48)
            if !reduceMotion {
                Circle()
                    .trim(from: 0, to: CGFloat(model.holdProgress))
                    .stroke(Color.white.opacity(0.92), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 48, height: 48)
            }

            if model.isHoldingEsc {
                if reduceMotion {
                    Text("\(Int((model.holdProgress * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.92))
                } else {
                    let remaining = max(0, holdDuration * (1.0 - model.holdProgress))
                    Text(String(format: "%.1fs", remaining))
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.68))
            }
        }
    }
}
