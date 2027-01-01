import Foundation
import Darwin
import AppKit
import ApplicationServices

// MARK: - Trash & System Quick Action Models

public struct TrashStatusSnapshot: Sendable, Equatable {
    public let itemCount: Int
    public let totalBytes: Int64
    public let sampledAt: Date

    public init(itemCount: Int = 0, totalBytes: Int64 = 0, sampledAt: Date = Date()) {
        self.itemCount = max(0, itemCount)
        self.totalBytes = max(0, totalBytes)
        self.sampledAt = sampledAt
    }

    public static let empty = TrashStatusSnapshot()
}

public enum SystemDarkModeSetting: String, Sendable, Equatable {
    case light
    case dark
    case auto
}

public enum QuickActionOutcome: Sendable, Equatable {
    case performed(message: String)
    case openedSettings(message: String)
    case requiresPermission(permission: String, message: String)
    case failed(message: String)

    public var succeeded: Bool {
        switch self {
        case .performed, .openedSettings: return true
        case .requiresPermission, .failed: return false
        }
    }
}

public struct NightShiftState: Sendable, Equatable {
    public let isSupported: Bool
    public let isEnabled: Bool

    public init(isSupported: Bool, isEnabled: Bool) {
        self.isSupported = isSupported
        self.isEnabled = isEnabled
    }

    public static let unsupported = NightShiftState(isSupported: false, isEnabled: false)
}

/// Safe native service for macOS quick actions (Dark Mode, Lock Screen, Screen Saver, Night Shift,
/// Low Power Mode guidance, Accessibility checks, and Finder-safe Trash inspection/emptying).
public final class QuickActionsService: @unchecked Sendable {
    private let homeDirectory: String

    public init(homeDirectory: String = NSHomeDirectory()) {
        self.homeDirectory = homeDirectory
    }

    // MARK: - Dark Mode

    public func isSystemDarkModeEnabled() -> Bool {
        let style = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String
        return style?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    public func isSystemAppearanceAuto() -> Bool {
        let auto = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyleSwitchesAutomatically"] as? Bool
        return auto == true
    }

    public func toggleSystemDarkMode() async -> QuickActionOutcome {
        let script = """
        tell application "System Events"
            tell appearance preferences
                set dark mode to not dark mode
            end tell
        end tell
        """
        let ok = await runAppleScript(script)
        return ok
            ? .performed(message: "Toggled system Dark Mode.")
            : .failed(message: "Unable to toggle macOS Dark Mode (Automation permission may be required).")
    }

    public func setSystemDarkMode(_ setting: SystemDarkModeSetting) async -> QuickActionOutcome {
        let script: String
        switch setting {
        case .dark:
            script = "tell application \"System Events\" to tell appearance preferences to set dark mode to true"
        case .light:
            script = "tell application \"System Events\" to tell appearance preferences to set dark mode to false"
        case .auto:
            // Reset auto-switching via defaults & System Events
            _ = await runShell("/usr/bin/defaults", arguments: ["write", "-g", "AppleInterfaceStyleSwitchesAutomatically", "-bool", "true"])
            return .performed(message: "Enabled Automatic Appearance.")
        }
        let ok = await runAppleScript(script)
        return ok
            ? .performed(message: "Updated system appearance.")
            : .failed(message: "Unable to change system appearance.")
    }

    // MARK: - Lock Screen & Screen Saver

    /// Locks the Mac screen immediately using Apple's `login.framework` `SACLockScreenImmediate` symbol (dynamically resolved)
    /// with graceful fallback to `pmset displaysleepnow`.
    public func lockScreenNow() async -> QuickActionOutcome {
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
           let sym = dlsym(handle, "SACLockScreenImmediate")
        {
            typealias LockFn = @convention(c) () -> Int32
            let lockFn = unsafeBitCast(sym, to: LockFn.self)
            _ = lockFn()
            return .performed(message: "Screen locked.")
        }
        let ok = await runShell("/usr/bin/pmset", arguments: ["displaysleepnow"])
        return ok ? .performed(message: "Display sleep triggered.") : .failed(message: "Unable to lock screen.")
    }

    public func startScreenSaver() async -> QuickActionOutcome {
        let ok = await runShell("/usr/bin/open", arguments: ["-a", "ScreenSaverEngine"])
        return ok ? .performed(message: "Screen saver started.") : .failed(message: "Unable to launch ScreenSaverEngine.")
    }

    // MARK: - Night Shift (Safe Dynamic CoreBrightness Bridge)

    public func readNightShiftState() -> NightShiftState {
        guard let client = makeBlueLightClient() else {
            return .unsupported
        }
        // CBBlueLightClient Status struct is 40 bytes on arm64/x86_64:
        // int active (0..3), int enabled (4..7), int sunSchedulePermitted (8..11), ...
        var statusBuffer = [Int32](repeating: 0, count: 16)
        let selector = NSSelectorFromString("getBlueLightStatus:")
        guard client.responds(to: selector) else { return .unsupported }
        let imp = client.method(for: selector)
        typealias GetStatusFn = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
        let fn = unsafeBitCast(imp, to: GetStatusFn.self)
        let ok = statusBuffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return false }
            return fn(client, selector, base)
        }
        guard ok else { return .unsupported }
        let enabled = statusBuffer[1] != 0
        return NightShiftState(isSupported: true, isEnabled: enabled)
    }

    public func setNightShiftEnabled(_ enabled: Bool) async -> QuickActionOutcome {
        if let client = makeBlueLightClient() {
            let selector = NSSelectorFromString("setEnabled:")
            if client.responds(to: selector) {
                let imp = client.method(for: selector)
                typealias SetEnabledFn = @convention(c) (AnyObject, Selector, Bool) -> Bool
                let fn = unsafeBitCast(imp, to: SetEnabledFn.self)
                if fn(client, selector, enabled) {
                    return .performed(message: enabled ? "Night Shift enabled." : "Night Shift disabled.")
                }
            }
        }
        await MainActor.run {
            openDisplaySettings()
        }
        return .openedSettings(message: "Opened Displays settings to toggle Night Shift.")
    }

    // MARK: - Low Power Mode

    public func isLowPowerModeEnabled() -> Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    @MainActor
    public func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Accessibility Permission Helper

    public func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    @MainActor
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Mole HUD Trash Inspection & Finder-Safe Empty

    public func inspectTrashStatus() -> TrashStatusSnapshot {
        let trashPath = (homeDirectory as NSString).appendingPathComponent(".Trash")
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: trashPath) else {
            return TrashStatusSnapshot(itemCount: 0, totalBytes: 0)
        }
        let visible = entries.filter { $0 != ".DS_Store" }
        var totalBytes: Int64 = 0
        for name in visible {
            let fullPath = (trashPath as NSString).appendingPathComponent(name)
            totalBytes += Self.itemSize(atPath: fullPath)
        }
        return TrashStatusSnapshot(itemCount: visible.count, totalBytes: totalBytes)
    }

    /// Safely empties Trash via Finder AppleScript (never `rm -rf`). Caller MUST obtain explicit user confirmation first.
    public func emptyTrashViaFinder() async -> QuickActionOutcome {
        let script = """
        tell application "Finder"
            if (count of items in trash) > 0 then
                empty trash
            end if
        end tell
        """
        let ok = await runAppleScript(script)
        return ok
            ? .performed(message: "Emptied Trash via Finder.")
            : .failed(message: "Unable to empty Trash via Finder (Automation permission may be required).")
    }

    // MARK: - Private Helpers

    private func makeBlueLightClient() -> NSObject? {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        guard let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type else {
            return nil
        }
        return cls.init()
    }

    private static func itemSize(atPath path: String) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
        return DiskAnalyzerService.directorySize(at: path)
    }

    private func runAppleScript(_ source: String) async -> Bool {
        await runShell("/usr/bin/osascript", arguments: ["-e", source])
    }

    private func runShell(_ executable: String, arguments: [String]) async -> Bool {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    cont.resume(returning: proc.terminationStatus == 0)
                } catch {
                    cont.resume(returning: false)
                }
            }
        }
    }
}
