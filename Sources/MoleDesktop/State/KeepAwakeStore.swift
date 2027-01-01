import Foundation
import Observation
import MoleDesktopCore

/// Supported wake-assertion duration presets (30m / 1h / 2h / 4h / ∞).
enum KeepAwakePreset: String, CaseIterable, Identifiable, Sendable {
    case minutes30 = "30m"
    case hour1 = "1h"
    case hour2 = "2h"
    case hour4 = "4h"
    case indefinite = "∞"

    var id: String { rawValue }

    var durationMinutes: Int? {
        switch self {
        case .minutes30: return 30
        case .hour1: return 60
        case .hour2: return 120
        case .hour4: return 240
        case .indefinite: return nil
        }
    }

    var displayTitle: String {
        switch self {
        case .minutes30: return "30 Minutes"
        case .hour1: return "1 Hour"
        case .hour2: return "2 Hours"
        case .hour4: return "4 Hours"
        case .indefinite: return "Indefinite"
        }
    }

    func localizedTitle(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .minutes30: return lang == .zhHans ? "30 分钟" : "30m"
        case .hour1: return lang == .zhHans ? "1 小时" : "1h"
        case .hour2: return lang == .zhHans ? "2 小时" : "2h"
        case .hour4: return lang == .zhHans ? "4 小时" : "4h"
        case .indefinite: return lang == .zhHans ? "不限时" : "∞"
        }
    }

    init(durationMinutes: Int?) {
        switch durationMinutes {
        case 30: self = .minutes30
        case 60: self = .hour1
        case 120: self = .hour2
        case 240: self = .hour4
        default: self = .indefinite
        }
    }
}

/// Owns BOTH independent IOKit assertions with isolated 1-second countdown timers:
/// 1. **Keep Screen On** (`displaySleep` assertion: prevents display + system sleep)
/// 2. **Keep System Awake** (`systemIdleSleep` assertion: allows display sleep while keeping tasks running)
/// Automatically releases all assertions on app termination.
@Observable
@MainActor
final class KeepAwakeStore {
    // MARK: - Keep Screen On (Display + System Sleep) — Existing Public Contract Preserved
    var isActive: Bool = false
    var activePreset: KeepAwakePreset? = nil
    var lastRequestedPreset: KeepAwakePreset? = nil
    var endsAt: Date? = nil
    var durationMinutes: Int? = nil
    var remainingSeconds: Int = 0
    var lastError: String? = nil

    // MARK: - Keep System Awake (System Idle Sleep Only)
    var isSystemAwakeActive: Bool = false
    var systemAwakePreset: KeepAwakePreset? = nil
    var lastRequestedSystemPreset: KeepAwakePreset? = nil
    var systemAwakeEndsAt: Date? = nil
    var systemAwakeDurationMinutes: Int? = nil
    var systemAwakeRemainingSeconds: Int = 0
    var systemAwakeLastError: String? = nil

    @ObservationIgnored private let powerService: PowerAssertionService
    @ObservationIgnored private var displayCountdownTask: Task<Void, Never>?
    @ObservationIgnored private var systemCountdownTask: Task<Void, Never>?

    init(powerService: PowerAssertionService = PowerAssertionService()) {
        self.powerService = powerService
    }

    deinit {
        displayCountdownTask?.cancel()
        systemCountdownTask?.cancel()
    }

    var isAnyAwakeActive: Bool {
        isActive || isSystemAwakeActive
    }

    var remainingText: String {
        Self.formatRemaining(isActive: isActive, endsAt: endsAt, remainingSeconds: remainingSeconds)
    }

    var systemAwakeRemainingText: String {
        Self.formatRemaining(
            isActive: isSystemAwakeActive,
            endsAt: systemAwakeEndsAt,
            remainingSeconds: systemAwakeRemainingSeconds
        )
    }

    // MARK: - Keep Screen On Controls

    func enable(preset: KeepAwakePreset) {
        lastRequestedPreset = preset
        enable(durationMinutes: preset.durationMinutes)
        if isActive {
            activePreset = preset
        }
    }

    func retryLastRequestedPreset() {
        enable(preset: lastRequestedPreset ?? activePreset ?? .indefinite)
    }

    func enable(durationMinutes minutes: Int? = nil) {
        displayCountdownTask?.cancel()
        displayCountdownTask = nil
        lastError = nil
        lastRequestedPreset = KeepAwakePreset(durationMinutes: minutes)

        let acquired = powerService.enable(.displaySleep)
        isActive = acquired
        guard acquired else {
            resetDisplayTimingState()
            lastError = "Unable to acquire macOS display-sleep assertion for \((lastRequestedPreset ?? .indefinite).displayTitle). Check system power policies and retry."
            return
        }

        if let minutes, minutes > 0 {
            durationMinutes = minutes
            activePreset = KeepAwakePreset(durationMinutes: minutes)
            let deadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
            endsAt = deadline
            remainingSeconds = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
            startDisplayCountdownLoop()
        } else {
            durationMinutes = nil
            activePreset = .indefinite
            endsAt = nil
            remainingSeconds = 0
        }
    }

    func clearError() {
        lastError = nil
        systemAwakeLastError = nil
    }

    func disable() {
        displayCountdownTask?.cancel()
        displayCountdownTask = nil
        powerService.disable(.displaySleep)
        isActive = false
        lastError = nil
        resetDisplayTimingState()
    }

    func toggle() {
        if isActive {
            disable()
        } else {
            enable(preset: .indefinite)
        }
    }

    // MARK: - Keep System Awake Controls

    func enableSystemAwake(preset: KeepAwakePreset) {
        lastRequestedSystemPreset = preset
        enableSystemAwake(durationMinutes: preset.durationMinutes)
        if isSystemAwakeActive {
            systemAwakePreset = preset
        }
    }

    func retryLastRequestedSystemPreset() {
        enableSystemAwake(preset: lastRequestedSystemPreset ?? systemAwakePreset ?? .indefinite)
    }

    func enableSystemAwake(durationMinutes minutes: Int? = nil) {
        systemCountdownTask?.cancel()
        systemCountdownTask = nil
        systemAwakeLastError = nil
        lastRequestedSystemPreset = KeepAwakePreset(durationMinutes: minutes)

        let acquired = powerService.enable(.systemIdleSleep)
        isSystemAwakeActive = acquired
        guard acquired else {
            resetSystemTimingState()
            systemAwakeLastError = "Unable to acquire macOS system-idle sleep assertion. Check system power policies and retry."
            return
        }

        if let minutes, minutes > 0 {
            systemAwakeDurationMinutes = minutes
            systemAwakePreset = KeepAwakePreset(durationMinutes: minutes)
            let deadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
            systemAwakeEndsAt = deadline
            systemAwakeRemainingSeconds = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
            startSystemCountdownLoop()
        } else {
            systemAwakeDurationMinutes = nil
            systemAwakePreset = .indefinite
            systemAwakeEndsAt = nil
            systemAwakeRemainingSeconds = 0
        }
    }

    func disableSystemAwake() {
        systemCountdownTask?.cancel()
        systemCountdownTask = nil
        powerService.disable(.systemIdleSleep)
        isSystemAwakeActive = false
        systemAwakeLastError = nil
        resetSystemTimingState()
    }

    func toggleSystemAwake() {
        if isSystemAwakeActive {
            disableSystemAwake()
        } else {
            enableSystemAwake(preset: .indefinite)
        }
    }

    /// Releases both display and system power assertions cleanly (called on `applicationWillTerminate`).
    func disableAll() {
        disable()
        disableSystemAwake()
        powerService.disableAll()
    }

    // MARK: - Private Helpers

    private func resetDisplayTimingState() {
        activePreset = nil
        endsAt = nil
        durationMinutes = nil
        remainingSeconds = 0
    }

    private func resetSystemTimingState() {
        systemAwakePreset = nil
        systemAwakeEndsAt = nil
        systemAwakeDurationMinutes = nil
        systemAwakeRemainingSeconds = 0
    }

    private func startDisplayCountdownLoop() {
        displayCountdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                guard self.isActive, let deadline = self.endsAt else { break }
                let left = Int(ceil(deadline.timeIntervalSinceNow))
                if left <= 0 {
                    self.disable()
                    break
                }
                self.remainingSeconds = left
            }
        }
    }

    private func startSystemCountdownLoop() {
        systemCountdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                guard self.isSystemAwakeActive, let deadline = self.systemAwakeEndsAt else { break }
                let left = Int(ceil(deadline.timeIntervalSinceNow))
                if left <= 0 {
                    self.disableSystemAwake()
                    break
                }
                self.systemAwakeRemainingSeconds = left
            }
        }
    }

    private static func formatRemaining(isActive: Bool, endsAt: Date?, remainingSeconds: Int) -> String {
        guard isActive, endsAt != nil else { return "" }
        let remaining = max(0, remainingSeconds)
        if remaining <= 0 { return "0s" }
        let hours = remaining / 3600
        let minutes = (remaining % 3600) / 60
        let seconds = remaining % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, minutes)
        } else if minutes > 0 {
            return String(format: "%dm %02ds", minutes, seconds)
        } else {
            return "\(seconds)s"
        }
    }
}
