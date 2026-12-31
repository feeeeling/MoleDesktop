import AppKit
import SwiftUI

/// Non-invasive AppKit bridge mounted inside the main window to optically center
/// macOS traffic-light buttons (`.closeButton`, `.miniaturizeButton`, `.zoomButton`)
/// along the 52pt Meridian top bar centerline (`y = 26pt`) across macOS 14–27,
/// while preserving Apple's native horizontal origin, inter-button spacing, and hover-group tracking.
/// Always reports back the measured `(trailingInset, centerYFromTop)` in window coordinates
/// so `MeridianTopBarView` stays self-calibrated on the exact same centerline.
struct WindowTrafficLightAligner: NSViewRepresentable {
    let topBarHeight: CGFloat
    var onMetricsChange: ((_ trailingInset: CGFloat, _ centerYFromTop: CGFloat?) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(topBarHeight: topBarHeight, onMetricsChange: onMetricsChange)
    }

    func makeNSView(context: Context) -> TrafficLightObserverHostView {
        let view = TrafficLightObserverHostView()
        view.onWindowAttached = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: TrafficLightObserverHostView, context: Context) {
        context.coordinator.topBarHeight = topBarHeight
        context.coordinator.onMetricsChange = onMetricsChange
        if let window = nsView.window {
            context.coordinator.attach(to: window)
            context.coordinator.scheduleAlign(resetRetryBudget: false)
        }
    }

    static func dismantleNSView(_ nsView: TrafficLightObserverHostView, coordinator: Coordinator) {
        coordinator.detach()
    }

    // MARK: - Invisible Host View

    final class TrafficLightObserverHostView: NSView {
        var onWindowAttached: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowAttached?(window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator {
        var topBarHeight: CGFloat
        var onMetricsChange: ((_ trailingInset: CGFloat, _ centerYFromTop: CGFloat?) -> Void)?

        private weak var observedWindow: NSWindow?
        private var observers: [NSObjectProtocol] = []
        private var observedFrameViewIDs: Set<ObjectIdentifier> = []
        private var isAligning = false
        private var alignScheduled = false
        private var consecutiveLayoutRetries = 0
        private var lastMutationTimestamp: TimeInterval = 0
        private var lastReportedTrailingInset: CGFloat?
        private var lastReportedCenterYFromTop: CGFloat?

        init(
            topBarHeight: CGFloat,
            onMetricsChange: ((_ trailingInset: CGFloat, _ centerYFromTop: CGFloat?) -> Void)?
        ) {
            self.topBarHeight = topBarHeight
            self.onMetricsChange = onMetricsChange
        }

        deinit {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func attach(to window: NSWindow?) {
            guard observedWindow !== window else { return }
            detach()
            guard let window else { return }
            observedWindow = window

            configureWindowChrome(window)

            let center = NotificationCenter.default
            let names: [NSNotification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didEndLiveResizeNotification,
                NSWindow.didBecomeKeyNotification,
                NSWindow.didResignKeyNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didEnterFullScreenNotification
            ]

            for name in names {
                let token = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.scheduleAlign(resetRetryBudget: true)
                    }
                }
                observers.append(token)
            }

            attachTitlebarFrameObservers(in: window)
            scheduleAlign(resetRetryBudget: true)
        }

        func detach() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers.removeAll()
            observedFrameViewIDs.removeAll()
            observedWindow = nil
            alignScheduled = false
            consecutiveLayoutRetries = 0
        }

        func scheduleAlign(resetRetryBudget: Bool = false) {
            if resetRetryBudget {
                consecutiveLayoutRetries = 0
            }
            guard !alignScheduled else { return }
            alignScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.alignScheduled = false
                self.alignTrafficLights()
                // Second settlement pass catches late AppKit NSThemeFrame / AutoLayout passes.
                DispatchQueue.main.async { [weak self] in
                    self?.alignTrafficLights()
                }
            }
        }

        private func configureWindowChrome(_ window: NSWindow) {
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if !window.titlebarAppearsTransparent {
                window.titlebarAppearsTransparent = true
            }
            if window.titleVisibility != .hidden {
                window.titleVisibility = .hidden
            }
        }

        private func attachTitlebarFrameObservers(in window: NSWindow) {
            guard let closeButton = window.standardWindowButton(.closeButton) else { return }
            observeFrameChanges(of: closeButton)
            if let titlebarView = closeButton.superview {
                observeFrameChanges(of: titlebarView)
                if let titlebarContainer = titlebarView.superview {
                    observeFrameChanges(of: titlebarContainer)
                }
            }
        }

        private func observeFrameChanges(of view: NSView) {
            let id = ObjectIdentifier(view)
            guard !observedFrameViewIDs.contains(id) else { return }
            observedFrameViewIDs.insert(id)
            view.postsFrameChangedNotifications = true
            let token = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: view,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.isAligning else { return }
                    self.scheduleAlign(resetRetryBudget: false)
                }
            }
            observers.append(token)
        }

        private func expandHeightConstraintsIfNeeded(for view: NSView, in hostView: NSView?) -> Bool {
            var mutated = false
            let candidateConstraints = view.constraints + (hostView?.constraints ?? [])
            for constraint in candidateConstraints {
                guard type(of: constraint) == NSLayoutConstraint.self,
                      constraint.isActive,
                      constraint.firstItem === view,
                      constraint.firstAttribute == .height,
                      constraint.secondItem == nil,
                      constraint.relation == .equal,
                      constraint.constant > 0,
                      constraint.constant < topBarHeight - 0.5
                else {
                    continue
                }
                constraint.constant = topBarHeight
                mutated = true
            }
            return mutated
        }

        private func alignTrafficLights() {
            guard !isAligning, let window = observedWindow else { return }
            isAligning = true
            defer { isAligning = false }

            configureWindowChrome(window)

            if window.styleMask.contains(.fullScreen) {
                // Native fullscreen hides traffic lights inside the auto-hiding menu bar.
                reportMetrics(trailingInset: 0, centerYFromTop: nil)
                return
            }

            attachTitlebarFrameObservers(in: window)

            guard let closeButton = window.standardWindowButton(.closeButton),
                  let miniButton = window.standardWindowButton(.miniaturizeButton),
                  let zoomButton = window.standardWindowButton(.zoomButton),
                  let titlebarView = closeButton.superview
            else {
                return
            }

            let now = ProcessInfo.processInfo.systemUptime
            if now - lastMutationTimestamp > 0.35 {
                consecutiveLayoutRetries = 0
            }

            if consecutiveLayoutRetries < 6 {
                var didMutate = false

                // Expand titlebarContainer & titlebarView to at least `topBarHeight` from window top
                // so traffic lights centered at `y = topBarHeight / 2` (26pt) are never clipped.
                if let titlebarContainer = titlebarView.superview,
                   let themeFrame = titlebarContainer.superview {
                    if expandHeightConstraintsIfNeeded(for: titlebarContainer, in: themeFrame) {
                        didMutate = true
                    }
                    if expandHeightConstraintsIfNeeded(for: titlebarView, in: titlebarContainer) {
                        didMutate = true
                    }

                    let desiredHeight = max(titlebarContainer.frame.height, topBarHeight)
                    let targetOriginY: CGFloat = themeFrame.isFlipped
                        ? 0
                        : (themeFrame.bounds.height - desiredHeight)
                    let expectedContainerFrame = CGRect(
                        x: titlebarContainer.frame.origin.x,
                        y: targetOriginY,
                        width: themeFrame.bounds.width,
                        height: desiredHeight
                    )
                    if abs(titlebarContainer.frame.height - expectedContainerFrame.height) > 0.5
                        || abs(titlebarContainer.frame.origin.y - expectedContainerFrame.origin.y) > 0.5 {
                        titlebarContainer.frame = expectedContainerFrame
                        didMutate = true
                    }
                    if abs(titlebarView.frame.height - titlebarContainer.bounds.height) > 0.5
                        || abs(titlebarView.frame.origin.y) > 0.5 {
                        titlebarView.frame = titlebarContainer.bounds
                        didMutate = true
                    }
                }

                // Compute desired vertical center in window coordinates and convert to `titlebarView`,
                // keeping native horizontal origin & spacing untouched.
                let targetCenterFromTop = topBarHeight * 0.5
                let desiredCenterInWindowY = window.frame.height - targetCenterFromTop
                let targetCenterInTitlebar = titlebarView.convert(
                    NSPoint(x: 0, y: desiredCenterInWindowY),
                    from: nil
                )
                let buttons = [closeButton, miniButton, zoomButton]

                for button in buttons {
                    var frame = button.frame
                    let rawTargetY = (targetCenterInTitlebar.y - frame.height * 0.5).rounded()
                    let maxY = max(0, titlebarView.bounds.height - frame.height)
                    let clampedTargetY = min(max(rawTargetY, 0), maxY)

                    if abs(frame.origin.y - clampedTargetY) > 0.5 {
                        frame.origin.y = clampedTargetY
                        button.setFrameOrigin(frame.origin)
                        didMutate = true
                    }
                }

                if didMutate {
                    consecutiveLayoutRetries += 1
                    lastMutationTimestamp = now
                }
            }

            // Always measure actual settled button geometry in window coordinates for self-calibration.
            let closeInWindow = titlebarView.convert(closeButton.frame, to: nil)
            let zoomInWindow = titlebarView.convert(zoomButton.frame, to: nil)
            let measuredCenterYFromTop: CGFloat? = {
                guard window.frame.height > 0, closeInWindow.height > 0 else { return nil }
                let centerFromTop = window.frame.height - closeInWindow.midY
                return centerFromTop > 0 ? (centerFromTop * 2).rounded() / 2 : nil
            }()

            if zoomInWindow.maxX > 20 {
                reportMetrics(
                    trailingInset: zoomInWindow.maxX.rounded(),
                    centerYFromTop: measuredCenterYFromTop
                )
            }
        }

        private func reportMetrics(trailingInset: CGFloat, centerYFromTop: CGFloat?) {
            let trailingUnchanged: Bool = {
                guard let prev = lastReportedTrailingInset else { return false }
                return abs(prev - trailingInset) < 0.4
            }()
            let centerUnchanged: Bool = {
                switch (lastReportedCenterYFromTop, centerYFromTop) {
                case (nil, nil):
                    return true
                case let (prev?, next?):
                    return abs(prev - next) < 0.4
                default:
                    return false
                }
            }()
            if trailingUnchanged && centerUnchanged {
                return
            }
            lastReportedTrailingInset = trailingInset
            lastReportedCenterYFromTop = centerYFromTop
            onMetricsChange?(trailingInset, centerYFromTop)
        }
    }
}
