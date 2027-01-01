import Foundation
import IOKit.pwr_mgt

public enum PowerAssertionKind: String, CaseIterable, Sendable, Equatable {
    /// Prevents both display sleep and system idle sleep (`PreventUserIdleDisplaySleep`).
    case displaySleep
    /// Allows display to dim/sleep while keeping CPU/tasks awake (`PreventUserIdleSystemSleep`).
    case systemIdleSleep

    var iokitType: String {
        switch self {
        case .displaySleep:
            return kIOPMAssertionTypePreventUserIdleDisplaySleep
        case .systemIdleSleep:
            return kIOPMAssertionTypePreventUserIdleSystemSleep
        }
    }

    var defaultReason: String {
        switch self {
        case .displaySleep:
            return "MoleDesktop Keep Screen On"
        case .systemIdleSleep:
            return "MoleDesktop Keep System Awake"
        }
    }
}

/// Native IOKit power assertion manager supporting both independent "Keep Screen On"
/// (display + system sleep) and "Keep System Awake" (system idle sleep only) assertions.
/// Automatically releases all active assertions on disable or process termination.
public final class PowerAssertionService: @unchecked Sendable {
    private let lock = NSLock()
    private var activeIDs: [PowerAssertionKind: IOPMAssertionID] = [:]

    public init() {}

    deinit {
        disableAll()
    }

    // MARK: - Kind-Specific API

    public func isActive(_ kind: PowerAssertionKind) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeIDs[kind] != nil
    }

    @discardableResult
    public func enable(_ kind: PowerAssertionKind, reason: String? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if activeIDs[kind] != nil { return true }

        var newID: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kind.iokitType as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            (reason ?? kind.defaultReason) as CFString,
            &newID
        )
        if result == kIOReturnSuccess {
            activeIDs[kind] = newID
            return true
        }
        return false
    }

    public func disable(_ kind: PowerAssertionKind) {
        lock.lock()
        defer { lock.unlock() }
        guard let id = activeIDs.removeValue(forKey: kind) else { return }
        IOPMAssertionRelease(id)
    }

    public func disableAll() {
        lock.lock()
        let ids = Array(activeIDs.values)
        activeIDs.removeAll()
        lock.unlock()
        for id in ids {
            IOPMAssertionRelease(id)
        }
    }

    // MARK: - Backward-Compatible Display Sleep API

    public var isActive: Bool {
        isActive(.displaySleep)
    }

    @discardableResult
    public func enable(reason: String = "MoleDesktop Keep Screen On") -> Bool {
        enable(.displaySleep, reason: reason)
    }

    public func disable() {
        disable(.displaySleep)
    }

    @discardableResult
    public func toggle() -> Bool {
        if isActive {
            disable()
            return false
        } else {
            return enable()
        }
    }
}
