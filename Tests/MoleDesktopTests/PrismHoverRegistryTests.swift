import AppKit
import XCTest
@testable import MoleDesktopCore

@MainActor
final class PrismHoverRegistryTests: XCTestCase {
    private final class MockKeyWindow: NSWindow {
        var simulatedKey: Bool = true
        override var isKeyWindow: Bool { simulatedKey }
    }

    private func makeWindow(isKey: Bool = true) -> MockKeyWindow {
        let window = MockKeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.simulatedKey = isKey
        return window
    }

    func testSingleActiveExclusivityPerWindowAndMultiWindowIsolation() {
        let registry = PrismHoverRegistry()
        let winA = makeWindow(isKey: true)
        let winB = makeWindow(isKey: true)
        let winAId = ObjectIdentifier(winA)
        let winBId = ObjectIdentifier(winB)

        let row1 = UUID()
        let row2 = UUID()
        let row3 = UUID()

        registry.setHovered(row1, in: winA)
        XCTAssertTrue(registry.isHovered(row1, in: winAId))
        XCTAssertFalse(registry.isHovered(row2, in: winAId))

        // Hovering row2 in winA immediately replaces row1 (strict single-active invariant).
        registry.setHovered(row2, in: winA)
        XCTAssertFalse(registry.isHovered(row1, in: winAId))
        XCTAssertTrue(registry.isHovered(row2, in: winAId))

        // Separate window maintains its own independent hover slot.
        registry.setHovered(row3, in: winB)
        XCTAssertTrue(registry.isHovered(row2, in: winAId))
        XCTAssertTrue(registry.isHovered(row3, in: winBId))

        // Clearing non-matching row does not disturb current active row.
        registry.clearIfMatching(row1, in: winA)
        XCTAssertTrue(registry.isHovered(row2, in: winAId))

        // Clearing matching row clears only that window.
        registry.clearIfMatching(row2, in: winA)
        XCTAssertFalse(registry.isHovered(row2, in: winAId))
        XCTAssertTrue(registry.isHovered(row3, in: winBId))
    }

    func testIgnoresNonKeyWindowAndClearsOnResignKeyAndMenuTracking() {
        let registry = PrismHoverRegistry()
        let inactiveWindow = makeWindow(isKey: false)
        let activeWindow = makeWindow(isKey: true)
        let row = UUID()

        registry.setHovered(row, in: inactiveWindow)
        XCTAssertFalse(registry.isHovered(row, in: ObjectIdentifier(inactiveWindow)))

        registry.setHovered(row, in: activeWindow)
        XCTAssertTrue(registry.isHovered(row, in: ObjectIdentifier(activeWindow)))

        // Window resigning key clears hover for that window.
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: activeWindow)
        XCTAssertFalse(registry.isHovered(row, in: ObjectIdentifier(activeWindow)))

        // Opening any NSMenu clears all active hovers.
        registry.setHovered(row, in: activeWindow)
        XCTAssertTrue(registry.isHovered(row, in: ObjectIdentifier(activeWindow)))
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: nil)
        XCTAssertFalse(registry.isHovered(row, in: ObjectIdentifier(activeWindow)))

        // Application resigning active clears all active hovers.
        registry.setHovered(row, in: activeWindow)
        XCTAssertTrue(registry.isHovered(row, in: ObjectIdentifier(activeWindow)))
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        XCTAssertFalse(registry.isHovered(row, in: ObjectIdentifier(activeWindow)))
    }
}
