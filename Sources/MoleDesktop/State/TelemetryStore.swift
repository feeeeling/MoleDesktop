import Foundation
import Observation
import MoleDesktopCore

/// Alias matching Phase 6 design specification while keeping `StatusSnapshot` canonical.
typealias SystemStatusSnapshot = StatusSnapshot

/// Owns live 5-second system telemetry and rolling CPU/Memory trend buffers.
/// Only Home and MenuBar HUD subscribe to this store; Storage/Software/Maintenance trees stay isolated.
@Observable
@MainActor
final class TelemetryStore {
    private static let metricStyleDefaultsKey = "MoleDesktop.MenuBarMetricStyle"
    private static let pollIntervalNanoseconds: UInt64 = 5_000_000_000
    private static let maxHistorySamples = 36

    var snapshot: SystemStatusSnapshot
    var cpuHistory: [Double] = []
    var memoryHistory: [Double] = []
    var isRefreshing: Bool = false
    var isAutoRefreshEnabled: Bool = true
    var lastUpdatedAt: Date = Date()

    var menuBarMetricStyle: MenuBarMetricStyle {
        didSet {
            UserDefaults.standard.set(menuBarMetricStyle.rawValue, forKey: Self.metricStyleDefaultsKey)
        }
    }

    @ObservationIgnored private let statusService: SystemStatusService
    @ObservationIgnored private var pollingTask: Task<Void, Never>?

    init(statusService: SystemStatusService = SystemStatusService()) {
        self.statusService = statusService
        let savedStyle = UserDefaults.standard.string(forKey: Self.metricStyleDefaultsKey)
            .flatMap(MenuBarMetricStyle.init(rawValue:)) ?? .diskFree
        self.menuBarMetricStyle = savedStyle

        let initial = statusService.instantNativeSnapshot()
        self.snapshot = initial
        appendHistorySample(from: initial)
        startPolling()
    }

    deinit {
        pollingTask?.cancel()
    }

    var menuBarLabelText: String {
        let cpu = Int(snapshot.cpu.usage.rounded())
        let ram = Int(snapshot.memory.usedPercent.rounded())
        let freeStr = snapshot.primaryDisk.map { ByteFormatting.formatCompactGB($0.free) } ?? "—"

        switch menuBarMetricStyle {
        case .diskFree:
            return freeStr
        case .cpuAndMemory:
            return "CPU \(cpu)% · RAM \(ram)%"
        case .compactAll:
            return "\(cpu)% · \(ram)% · \(freeStr)"
        case .iconOnly:
            return ""
        }
    }

    func setAutoRefresh(_ enabled: Bool) {
        isAutoRefreshEnabled = enabled
        if enabled {
            startPolling()
        } else {
            stopPolling()
        }
    }

    func startPolling() {
        pollingTask?.cancel()
        guard isAutoRefreshEnabled else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isAutoRefreshEnabled {
                    await self.refreshNow()
                }
                try? await Task.sleep(nanoseconds: Self.pollIntervalNanoseconds)
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let updated = await statusService.fetchSnapshot()
        snapshot = updated
        lastUpdatedAt = Date()
        appendHistorySample(from: updated)
        isRefreshing = false
    }

    private func appendHistorySample(from sample: SystemStatusSnapshot) {
        cpuHistory.append(min(100, max(0, sample.cpu.usage)))
        memoryHistory.append(min(100, max(0, sample.memory.usedPercent)))
        if cpuHistory.count > Self.maxHistorySamples {
            cpuHistory.removeFirst(cpuHistory.count - Self.maxHistorySamples)
        }
        if memoryHistory.count > Self.maxHistorySamples {
            memoryHistory.removeFirst(memoryHistory.count - Self.maxHistorySamples)
        }
    }
}
