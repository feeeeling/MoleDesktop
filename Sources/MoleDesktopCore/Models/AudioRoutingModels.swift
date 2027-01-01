import Foundation

// MARK: - Per-Application Audio Rule (Persisted by Bundle ID)

public struct PerAppAudioRule: Codable, Sendable, Equatable, Identifiable {
    public static let minVolume: Float = 0.0
    public static let maxVolume: Float = 2.0
    public static let defaultVolume: Float = 1.0

    public var bundleID: String
    public var displayName: String
    /// Linear gain multiplier in `0.0...2.0` (`1.0` = 100%, `2.0` = 200% soft-limited boost).
    public var volume: Float
    public var isMuted: Bool
    /// `nil` means follow current system default output (or active Multi-Output group).
    public var preferredOutputUID: String?

    public var id: String { bundleID }

    public init(
        bundleID: String,
        displayName: String = "",
        volume: Float = PerAppAudioRule.defaultVolume,
        isMuted: Bool = false,
        preferredOutputUID: String? = nil
    ) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.volume = Self.clampVolume(volume)
        self.isMuted = isMuted
        self.preferredOutputUID = preferredOutputUID?.isEmpty == true ? nil : preferredOutputUID
    }

    public static func clampVolume(_ raw: Float) -> Float {
        guard raw.isFinite else { return defaultVolume }
        return min(maxVolume, max(minVolume, raw))
    }

    /// True if this rule deviates from transparent passthrough (needs active DSP or routing).
    public var hasCustomEffect: Bool {
        isMuted || abs(volume - Self.defaultVolume) > 0.005 || preferredOutputUID != nil
    }
}

// MARK: - Persisted Audio Routing Preferences

public struct AudioRoutingPreferences: Codable, Sendable, Equatable {
    public static let currentSchemaVersion: Int = 1
    public static let minDelayMs: Int = 0
    public static let maxDelayMs: Int = 300

    public var schemaVersion: Int
    public var multiOutputEnabled: Bool
    public var multiOutputDeviceUIDs: [String]
    /// Per-output-device anti-echo delay alignment in milliseconds (`0...300 ms`).
    public var deviceDelayMsByUID: [String: Int]
    /// Strict opt-in flag for macOS Process Tap engine (per-app mixer + ms delay alignment).
    public var enhancedAudioEngineEnabled: Bool
    /// Saved per-application volume/mute/output routing rules keyed by Bundle ID.
    public var perAppRulesByBundleID: [String: PerAppAudioRule]

    public init(
        schemaVersion: Int = AudioRoutingPreferences.currentSchemaVersion,
        multiOutputEnabled: Bool = false,
        multiOutputDeviceUIDs: [String] = [],
        deviceDelayMsByUID: [String: Int] = [:],
        enhancedAudioEngineEnabled: Bool = false,
        perAppRulesByBundleID: [String: PerAppAudioRule] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.multiOutputEnabled = multiOutputEnabled
        var seen = Set<String>()
        self.multiOutputDeviceUIDs = multiOutputDeviceUIDs.filter { !$0.isEmpty && seen.insert($0).inserted }
        self.deviceDelayMsByUID = deviceDelayMsByUID.reduce(into: [:]) { acc, pair in
            let clamped = Self.clampDelayMs(pair.value)
            if !pair.key.isEmpty && clamped > 0 {
                acc[pair.key] = clamped
            }
        }
        self.enhancedAudioEngineEnabled = enhancedAudioEngineEnabled
        self.perAppRulesByBundleID = perAppRulesByBundleID.reduce(into: [:]) { acc, pair in
            guard !pair.key.isEmpty else { return }
            var normalized = pair.value
            normalized.bundleID = pair.key
            normalized.volume = PerAppAudioRule.clampVolume(normalized.volume)
            if normalized.hasCustomEffect {
                acc[pair.key] = normalized
            }
        }
    }

    public static func clampDelayMs(_ raw: Int) -> Int {
        min(maxDelayMs, max(minDelayMs, raw))
    }

    public func delayMs(for uid: String) -> Int {
        Self.clampDelayMs(deviceDelayMsByUID[uid] ?? 0)
    }

    public func hasAnyNonZeroDelay(for memberUIDs: [String]) -> Bool {
        memberUIDs.contains { delayMs(for: $0) > 0 }
    }

    public var activeCustomRuleCount: Int {
        perAppRulesByBundleID.values.filter(\.hasCustomEffect).count
    }

    public static let `default` = AudioRoutingPreferences()
}

// MARK: - Active Audio Process Metadata (Read-Only CoreAudio Query)

public struct ActiveAudioAppInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let bundleID: String
    public let displayName: String
    public let pids: [Int32]
    public let processObjectIDs: [UInt32]
    public let isRunningOutput: Bool
    public let bundlePath: String?

    public init(
        bundleID: String,
        displayName: String,
        pids: [Int32],
        processObjectIDs: [UInt32],
        isRunningOutput: Bool,
        bundlePath: String? = nil
    ) {
        self.id = bundleID
        self.bundleID = bundleID
        self.displayName = displayName
        self.pids = pids
        self.processObjectIDs = processObjectIDs
        self.isRunningOutput = isRunningOutput
        self.bundlePath = bundlePath
    }
}

// MARK: - Process Tap Permission & Runtime State

public enum AudioTapPermissionState: Sendable, Equatable {
    case notRequested
    case active
    case denied(detail: String)
    case unsupportedOS

    public var isDenied: Bool {
        if case .denied = self { return true }
        return false
    }

    public static let systemAudioCapturePrivacyURLString =
        "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
}

// MARK: - Multi-Output Session Snapshot

public struct MultiOutputSessionState: Sendable, Equatable {
    public let isActive: Bool
    public let aggregateDeviceID: UInt32?
    public let memberUIDs: [String]
    public let clockMasterUID: String?
    public let masterVolume: Float
    public let isMasterMuted: Bool
    public let deviceVolumesByUID: [String: Float]
    public let deviceMutesByUID: [String: Bool]
    public let lastNotice: String?

    public init(
        isActive: Bool = false,
        aggregateDeviceID: UInt32? = nil,
        memberUIDs: [String] = [],
        clockMasterUID: String? = nil,
        masterVolume: Float = 0.5,
        isMasterMuted: Bool = false,
        deviceVolumesByUID: [String: Float] = [:],
        deviceMutesByUID: [String: Bool] = [:],
        lastNotice: String? = nil
    ) {
        self.isActive = isActive
        self.aggregateDeviceID = aggregateDeviceID
        self.memberUIDs = memberUIDs
        self.clockMasterUID = clockMasterUID
        self.masterVolume = min(1, max(0, masterVolume))
        self.isMasterMuted = isMasterMuted
        self.deviceVolumesByUID = deviceVolumesByUID
        self.deviceMutesByUID = deviceMutesByUID
        self.lastNotice = lastNotice
    }

    public static let inactive = MultiOutputSessionState()
}
