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
    private static let foregroundPollIntervalNanoseconds: UInt64 = 5_000_000_000
    private static let backgroundNativePollIntervalNanoseconds: UInt64 = 10_000_000_000
    private static let backgroundIdlePollIntervalNanoseconds: UInt64 = 30_000_000_000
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
            onLegacyMenuBarStyleChanged?(menuBarMetricStyle)
        }
    }

    @ObservationIgnored private let statusService: SystemStatusService
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var isMainWindowVisible: Bool = true
    @ObservationIgnored private var isHUDVisible: Bool = false
    @ObservationIgnored var menuBarLayoutProvider: @MainActor () -> MenuBarDisplayLayout = { .legacySingleLine }
    @ObservationIgnored var onLegacyMenuBarStyleChanged: ((MenuBarMetricStyle) -> Void)?

    init(
        statusService: SystemStatusService = SystemStatusService(),
        initialMenuBarStyle: MenuBarMetricStyle? = nil
    ) {
        self.statusService = statusService
        let savedStyle = initialMenuBarStyle
            ?? UserDefaults.standard.string(forKey: Self.metricStyleDefaultsKey)
                .flatMap(MenuBarMetricStyle.init(rawValue:))
            ?? .diskFree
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

    /// Computes primary + secondary compact lines and severity tone for upgraded v1.2 Menu Bar styles.
    func menuBarDisplayContent(
        config: MenuBarDisplayConfig,
        thermal: ThermalAndFanSnapshot,
        unit: TemperatureUnit
    ) -> (topLine: String, bottomLine: String?, severity: MenuBarMetricSeverity) {
        let rendered = MenuBarDisplayFormatter.render(
            snapshot: snapshot,
            config: config,
            thermal: thermal,
            unit: unit
        )
        return (rendered.topLine, rendered.bottomLine, rendered.severity)
    }

    /// Merges fast non-blocking native telemetry from `HUDTelemetryCoordinator` while preserving richer CLI hardware metadata.
    func mergeLiveNativeMetrics(
        cpu: CPUMetrics,
        memory: MemoryMetrics,
        diskIO: DiskIOMetrics?,
        network: [NetworkMetric]?,
        thermal: ThermalMetrics?,
        topProcesses: [ProcessMetric]?
    ) {
        var merged = snapshot
        // Preserve P/E core counts from CLI when native sample omitted them
        var updatedCPU = cpu
        if updatedCPU.pCoreCount == nil { updatedCPU.pCoreCount = merged.cpu.pCoreCount }
        if updatedCPU.eCoreCount == nil { updatedCPU.eCoreCount = merged.cpu.eCoreCount }
        merged.cpu = updatedCPU

        var updatedMem = memory
        if updatedMem.swapUsed == nil { updatedMem.swapUsed = merged.memory.swapUsed }
        if updatedMem.swapTotal == nil { updatedMem.swapTotal = merged.memory.swapTotal }
        merged.memory = updatedMem

        if let diskIO { merged.diskIO = diskIO }
        if let network, !network.isEmpty { merged.network = network }
        if let thermal, thermal.hasAnySensorReading { merged.thermal = thermal }
        if let topProcesses, !topProcesses.isEmpty { merged.topProcesses = topProcesses }

        snapshot = merged
        lastUpdatedAt = Date()
        appendHistorySample(from: merged)
    }

    func setMainWindowVisible(_ visible: Bool) {
        guard isMainWindowVisible != visible else { return }
        isMainWindowVisible = visible
        if visible && isAutoRefreshEnabled {
            startPolling()
        }
    }

    func setHUDVisible(_ visible: Bool) {
        guard isHUDVisible != visible else { return }
        isHUDVisible = visible
        if visible && isAutoRefreshEnabled {
            startPolling()
        }
    }

    private var hasVisibleSurface: Bool {
        isMainWindowVisible || isHUDVisible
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
                    if self.hasVisibleSurface {
                        await self.refreshNow()
                        try? await Task.sleep(nanoseconds: Self.foregroundPollIntervalNanoseconds)
                    } else if self.menuBarLayoutProvider() == .iconOnly {
                        // Neither main window nor HUD is open and menu bar shows icon only: skip subprocesses.
                        try? await Task.sleep(nanoseconds: Self.backgroundIdlePollIntervalNanoseconds)
                    } else {
                        // Background menu bar readout: lightweight in-process native sample (zero status-go subprocess).
                        await self.refreshNativeLightweight()
                        try? await Task.sleep(nanoseconds: Self.backgroundNativePollIntervalNanoseconds)
                    }
                } else {
                    try? await Task.sleep(nanoseconds: Self.backgroundNativePollIntervalNanoseconds)
                }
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

    private func refreshNativeLightweight() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let svc = statusService
        let native = await Task.detached(priority: .utility) {
            svc.instantNativeSnapshot()
        }.value
        mergeLiveNativeMetrics(
            cpu: native.cpu,
            memory: native.memory,
            diskIO: nil,
            network: nil,
            thermal: nil,
            topProcesses: nil
        )
        if !native.disks.isEmpty {
            var updated = snapshot
            updated.disks = native.disks
            updated.healthScore = native.healthScore
            updated.healthScoreMsg = native.healthScoreMsg
            updated.uptime = native.uptime
            updated.uptimeSeconds = native.uptimeSeconds
            snapshot = updated
        }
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
