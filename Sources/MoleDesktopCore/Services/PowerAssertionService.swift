import Foundation
import IOKit.pwr_mgt

/// Native IOKit power assertion manager for the "Keep Screen On" Menu Bar HUD tool.
/// Automatically releases the display-sleep assertion on disable or process termination.
public final class PowerAssertionService: @unchecked Sendable {
    private let lock = NSLock()
    private var assertionID: IOPMAssertionID = 0
    private var active: Bool = false

    public init() {}

    deinit {
        disable()
    }

    public var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    @discardableResult
    public func enable(reason: String = "MoleDesktop Keep Screen On") -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if active { return true }

        var newID: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &newID
        )
        if result == kIOReturnSuccess {
            assertionID = newID
            active = true
            return true
        }
        return false
    }

    public func disable() {
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        active = false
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
