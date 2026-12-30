import Foundation
import Observation
import MoleDesktopCore

/// Supported display-sleep prevention duration presets.
enum KeepAwakePreset: String, CaseIterable, Identifiable, Sendable {
    case minutes30 = "30m"
    case hour1 = "1h"
    case hour2 = "2h"
    case indefinite = "∞"

    var id: String { rawValue }

    var durationMinutes: Int? {
        switch self {
        case .minutes30: return 30
        case .hour1: return 60
        case .hour2: return 120
        case .indefinite: return nil
        }
    }

    var displayTitle: String {
        switch self {
        case .minutes30: return "30 Minutes"
        case .hour1: return "1 Hour"
        case .hour2: return "2 Hours"
        case .indefinite: return "Indefinite"
        }
    }

    init(durationMinutes: Int?) {
        switch durationMinutes {
        case 30: self = .minutes30
        case 60: self = .hour1
        case 120: self = .hour2
        default: self = .indefinite
        }
    }
}

/// Owns the IOKit display-sleep assertion and isolated 1-second countdown timer.
/// Only dedicated countdown leaf views read `remainingSeconds`; main workbench shells stay unaffected.
@Observable
@MainActor
final class KeepAwakeStore {
    var isActive: Bool = false
    var activePreset: KeepAwakePreset? = nil
    /// Preserves the last preset requested by the user even if assertion acquisition fails so Retry honors it (`R3-20`).
    var lastRequestedPreset: KeepAwakePreset? = nil
    var endsAt: Date? = nil
    var durationMinutes: Int? = nil
    var remainingSeconds: Int = 0
    /// Explicit error surfaced to HUD when IOKit display-sleep assertion acquisition fails (R3-20).
    var lastError: String? = nil

    @ObservationIgnored private let powerService: PowerAssertionService
    @ObservationIgnored private var countdownTask: Task<Void, Never>?

    init(powerService: PowerAssertionService = PowerAssertionService()) {
        self.powerService = powerService
    }

    deinit {
        countdownTask?.cancel()
    }

    var remainingText: String {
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
        countdownTask?.cancel()
        countdownTask = nil
        lastError = nil
        lastRequestedPreset = KeepAwakePreset(durationMinutes: minutes)

        let acquired = powerService.enable()
        isActive = acquired
        guard acquired else {
            resetTimingState()
            lastError = "Unable to acquire macOS display-sleep assertion for \((lastRequestedPreset ?? .indefinite).displayTitle). Check system power policies and retry."
            return
        }

        if let minutes, minutes > 0 {
            durationMinutes = minutes
            activePreset = KeepAwakePreset(durationMinutes: minutes)
            let deadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
            endsAt = deadline
            remainingSeconds = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
            startCountdownLoop()
        } else {
            durationMinutes = nil
            activePreset = .indefinite
            endsAt = nil
            remainingSeconds = 0
        }
    }

    func clearError() {
        lastError = nil
    }

    func disable() {
        countdownTask?.cancel()
        countdownTask = nil
        powerService.disable()
        isActive = false
        lastError = nil
        resetTimingState()
    }

    func toggle() {
        if isActive {
            disable()
        } else {
            enable(preset: .indefinite)
        }
    }

    private func resetTimingState() {
        activePreset = nil
        endsAt = nil
        durationMinutes = nil
        remainingSeconds = 0
    }

    private func startCountdownLoop() {
        countdownTask = Task { [weak self] in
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
}
