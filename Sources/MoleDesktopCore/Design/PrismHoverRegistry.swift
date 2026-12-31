import AppKit
import Observation

// MARK: - Window-Scoped Single-Active AppKit Hover Engine

/// Window-scoped, mutually-exclusive hover registry backed by AppKit tracking areas.
/// Guarantees at most one hovered list row per window at any instant and clears
/// hover immediately when the window resigns key, loses focus, opens a menu, or scrolls.
@Observable
@MainActor
public final class PrismHoverRegistry {
    public static let shared = PrismHoverRegistry()

    private var activeRowByWindow: [ObjectIdentifier: UUID] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    internal init() {
        let center = NotificationCenter.default

        observers.append(
            center.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                MainActor.assumeIsolated {
                    if let window = notification.object as? NSWindow {
                        self?.clearWindow(window)
                    } else {
                        self?.clearAll()
                    }
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSWindow.willCloseNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                MainActor.assumeIsolated {
                    if let window = notification.object as? NSWindow {
                        self?.clearWindow(window)
                    }
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.clearAll()
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.clearAll()
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSScrollView.willStartLiveScrollNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                MainActor.assumeIsolated {
                    if let scrollView = notification.object as? NSScrollView,
                       let window = scrollView.window {
                        self?.clearWindow(window)
                    }
                }
            }
        )
    }

    deinit {
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
    }

    public func isHovered(_ rowID: UUID, in windowID: ObjectIdentifier?) -> Bool {
        if let windowID {
            return activeRowByWindow[windowID] == rowID
        }
        return activeRowByWindow.values.contains(rowID)
    }

    public func setHovered(_ rowID: UUID, in window: NSWindow?) {
        guard let window, window.isKeyWindow, window.attachedSheet == nil else { return }
        let key = ObjectIdentifier(window)
        if activeRowByWindow[key] != rowID {
            activeRowByWindow[key] = rowID
        }
    }

    public func clearIfMatching(_ rowID: UUID, in window: NSWindow?) {
        guard let window else {
            clearIfMatching(rowID, inWindowID: nil)
            return
        }
        clearIfMatching(rowID, inWindowID: ObjectIdentifier(window))
    }

    public func clearIfMatching(_ rowID: UUID, inWindowID windowID: ObjectIdentifier?) {
        if let windowID {
            if activeRowByWindow[windowID] == rowID {
                activeRowByWindow.removeValue(forKey: windowID)
            }
            return
        }
        let matchingKeys = activeRowByWindow.compactMap { key, value in
            value == rowID ? key : nil
        }
        for key in matchingKeys {
            activeRowByWindow.removeValue(forKey: key)
        }
    }

    public func clearWindow(_ window: NSWindow) {
        let key = ObjectIdentifier(window)
        if activeRowByWindow[key] != nil {
            activeRowByWindow.removeValue(forKey: key)
        }
    }

    public func clearAll() {
        if !activeRowByWindow.isEmpty {
            activeRowByWindow.removeAll()
        }
    }
}
