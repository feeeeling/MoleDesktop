import Foundation
import Observation
import MoleDesktopCore

/// Secondary detail drawer / side-by-side pane identifiers for the All-in-One Floating Control Center.
enum HUDDetailPage: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpuAndProcesses = "cpuAndProcesses"
    case memory = "memory"
    case network = "network"
    case diskIO = "diskIO"
    case thermalAndFan = "thermalAndFan"
    case audio = "audio"
    case networkBluetooth = "networkBluetooth"
    case powerBattery = "powerBattery"
    case moleQuickClean = "moleQuickClean"
    case hudSettings = "hudSettings"

    var id: String { rawValue }

    func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .cpuAndProcesses: return lang == .zhHans ? "处理器与进程" : "CPU & Processes"
        case .memory: return lang == .zhHans ? "统一内存详情" : "Memory Details"
        case .network: return lang == .zhHans ? "实时网络速率" : "Network Traffic"
        case .diskIO: return lang == .zhHans ? "磁盘读写吞吐" : "Disk I/O"
        case .thermalAndFan: return lang == .zhHans ? "温度传感器与风扇" : "Thermal & Fan"
        case .audio: return lang == .zhHans ? "音频设备管理" : "Audio Devices"
        case .networkBluetooth: return lang == .zhHans ? "Wi-Fi 与蓝牙" : "Wi-Fi & Bluetooth"
        case .powerBattery: return lang == .zhHans ? "电池与电源详情" : "Battery & Power"
        case .moleQuickClean: return lang == .zhHans ? "Mole 快速清理" : "Mole Quick Clean"
        case .hudSettings: return lang == .zhHans ? "面板外观与模块" : "HUD Preferences"
        }
    }
}

/// Dual-frequency telemetry coordinator for the Floating Control Center:
/// - Foreground (panel/detail visible): refreshes every 1.5s–2.5s depending on `HUDCadencePreset`.
/// - Background (panel closed): drops to 5s–10s while optionally preserving 90-point rolling history.
/// - Samples native Disk I/O, getifaddrs Network throughput & session totals, and Top Processes without blocking on `mo status`.
@Observable
@MainActor
final class HUDTelemetryCoordinator {
    var diskIO: DiskIORateSnapshot?
    var networkTraffic: NetworkTrafficSnapshot?
    var topProcesses: [LiveProcessInfo] = []
    var processSortKey: ProcessSortKey = .cpu {
        didSet {
            Task { await refreshProcessesNow() }
        }
    }
    var history = HUDTelemetryHistory(capacity: HUDTelemetryHistory.defaultCapacity)
    var lastUpdatedAt: Date = Date()
    var lastProcessFeedback: (message: String, isError: Bool)?

    // Panel detail navigation state
    var activeDetailPage: HUDDetailPage? = nil
    private var lastRememberedDetailPage: HUDDetailPage? = nil
    private var activeConsumers: Set<String> = []

    @ObservationIgnored private let preferences: HUDPreferencesStore
    @ObservationIgnored private let telemetry: TelemetryStore
    @ObservationIgnored private let thermalFan: ThermalFanStore
    @ObservationIgnored private let nativeMetrics: NativeSystemMetrics
    @ObservationIgnored private let diskIOMonitor: NativeDiskIOMonitor
    @ObservationIgnored private let networkMonitor: NativeNetworkTrafficMonitor
    @ObservationIgnored private let processMonitor: ProcessMonitorService
    @ObservationIgnored private let languageProvider: @MainActor () -> ResolvedLanguage
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var isRunningLoop = false

    var isForegroundActive: Bool {
        !activeConsumers.isEmpty
    }

    var currentSchedule: HUDTelemetryCadenceSchedule {
        HUDTelemetryCadenceSchedule(
            preset: preferences.cadencePreset,
            foregroundConsumerCount: activeConsumers.count,
            keepBackgroundTrendHistory: preferences.keepBackgroundTrendHistory
        )
    }

    init(
        preferences: HUDPreferencesStore,
        telemetry: TelemetryStore,
        thermalFan: ThermalFanStore,
        nativeMetrics: NativeSystemMetrics = NativeSystemMetrics(),
        diskIOMonitor: NativeDiskIOMonitor = NativeDiskIOMonitor(),
        networkMonitor: NativeNetworkTrafficMonitor = NativeNetworkTrafficMonitor(),
        processMonitor: ProcessMonitorService = ProcessMonitorService(),
        languageProvider: @escaping @MainActor () -> ResolvedLanguage = { .en },
        startLoop: Bool = true
    ) {
        self.preferences = preferences
        self.telemetry = telemetry
        self.thermalFan = thermalFan
        self.nativeMetrics = nativeMetrics
        self.diskIOMonitor = diskIOMonitor
        self.networkMonitor = networkMonitor
        self.processMonitor = processMonitor
        self.languageProvider = languageProvider

        if startLoop {
            startPollingLoop()
        }
    }

    deinit {
        loopTask?.cancel()
    }

    // MARK: - Foreground / Background Consumer Lifecycle

    func registerForegroundConsumer(_ consumerID: String) {
        let wasForeground = isForegroundActive
        activeConsumers.insert(consumerID)
        if !wasForeground {
            if preferences.rememberLastDetailEnabled, activeDetailPage == nil {
                activeDetailPage = lastRememberedDetailPage
            }
            restartPollingLoopImmediately()
        }
    }

    func unregisterForegroundConsumer(_ consumerID: String) {
        activeConsumers.remove(consumerID)
        if !isForegroundActive {
            if preferences.rememberLastDetailEnabled {
                lastRememberedDetailPage = activeDetailPage
            } else {
                lastRememberedDetailPage = nil
                activeDetailPage = nil
            }
            // Release transient process table when HUD is closed to minimize idle memory
            topProcesses.removeAll(keepingCapacity: false)
            restartPollingLoopImmediately()
        }
    }

    func selectDetailPage(_ page: HUDDetailPage?) {
        activeDetailPage = page
        if preferences.rememberLastDetailEnabled {
            lastRememberedDetailPage = page
        }
    }

    func toggleDetailPage(_ page: HUDDetailPage) {
        if activeDetailPage == page {
            selectDetailPage(nil)
        } else {
            selectDetailPage(page)
        }
    }

    // MARK: - Polling Control

    func startPollingLoop() {
        loopTask?.cancel()
        isRunningLoop = true
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                await self.sampleTick()
                let interval = self.currentSchedule.pollingIntervalSeconds
                let nanos = UInt64(max(0.5, interval) * 1_000_000_000.0)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func stopPollingLoop() {
        isRunningLoop = false
        loopTask?.cancel()
        loopTask = nil
    }

    func restartPollingLoopImmediately() {
        guard isRunningLoop else { return }
        startPollingLoop()
    }

    func sampleTick() async {
        let schedule = currentSchedule
        let sortKey = processSortKey
        let isForeground = schedule.isForegroundActive
        let shouldRecordTrend = schedule.shouldRecordTrendPoint
        let menuBarLayout = preferences.menuBarConfig.layout
        let menuBarNeedsThermal = (menuBarLayout == .thermalAndFan || menuBarLayout == .trioIntegrated)
        let fanNeedsBackgroundCurve = !thermalFan.mode.isAutomatic
        let shouldSampleThermal = isForeground || menuBarNeedsThermal || fanNeedsBackgroundCurve || shouldRecordTrend
        let shouldSampleIOAndNet = isForeground || shouldRecordTrend

        guard shouldSampleIOAndNet || shouldSampleThermal else {
            return
        }

        if shouldSampleIOAndNet {
            let diskMon = diskIOMonitor
            let netMon = networkMonitor
            let procMon = processMonitor
            let native = nativeMetrics

            let sampled = await Task.detached(priority: .utility) {
                let io = diskMon.sample()
                let net = netMon.sample()
                let procs = isForeground ? procMon.sampleTopProcesses(limit: 10, sortBy: sortKey) : nil
                let base = native.captureEnrichedNativeSnapshot(
                    diskIO: io,
                    networkTraffic: net,
                    topProcesses: procs?.map(\.asProcessMetric)
                )
                return (io, net, procs, base)
            }.value

            self.diskIO = sampled.0
            self.networkTraffic = sampled.1
            if let procs = sampled.2 {
                self.topProcesses = procs
            }

            if shouldSampleThermal {
                await thermalFan.refreshNow()
            }

            let thermalMetrics = thermalFan.snapshot.asThermalMetrics
            if isForeground {
                telemetry.mergeLiveNativeMetrics(
                    cpu: sampled.3.cpu,
                    memory: sampled.3.memory,
                    diskIO: sampled.0?.asDiskIOMetrics,
                    network: sampled.1?.interfaces,
                    thermal: thermalMetrics,
                    topProcesses: sampled.2?.map(\.asProcessMetric)
                )
            }

            if shouldRecordTrend {
                let point = HUDTelemetryPoint(
                    timestamp: Date(),
                    cpuPercent: sampled.3.cpu.usage,
                    gpuPercent: telemetry.snapshot.primaryValidGPUUsage,
                    memoryPercent: sampled.3.memory.usedPercent,
                    networkRxBytesPerSec: sampled.1?.rxBytesPerSec ?? 0,
                    networkTxBytesPerSec: sampled.1?.txBytesPerSec ?? 0,
                    diskReadBytesPerSec: sampled.0?.readBytesPerSec ?? 0,
                    diskWriteBytesPerSec: sampled.0?.writeBytesPerSec ?? 0,
                    peakTemperatureC: thermalFan.snapshot.peakCPUTempC ?? thermalFan.snapshot.peakOverallTempC
                )
                history.record(point)
            }
        } else if shouldSampleThermal {
            await thermalFan.refreshNow()
        }

        lastUpdatedAt = Date()
    }

    func refreshProcessesNow() async {
        let sortKey = processSortKey
        let procMon = processMonitor
        let procs = await Task.detached(priority: .userInitiated) {
            procMon.sampleTopProcesses(limit: 10, sortBy: sortKey)
        }.value
        topProcesses = procs
    }

    func resetNetworkSessionTotals() {
        networkMonitor.resetSessionTotals()
        Task { await sampleTick() }
    }

    // MARK: - Safe User-Space Process Termination

    @discardableResult
    func terminateProcess(pid: Int32, force: Bool = false) async -> ProcessTerminationResult {
        let lang = languageProvider()
        let procMon = processMonitor
        let result = await Task.detached(priority: .userInitiated) {
            procMon.terminateProcess(pid: pid, force: force)
        }.value

        switch result {
        case .terminated(let targetPID, let forced):
            let msg = lang == .zhHans
                ? (forced ? "已强制退出进程 PID \(targetPID)。" : "已发送退出信号至进程 PID \(targetPID)。")
                : (forced ? "Force-quit process PID \(targetPID)." : "Sent quit signal to PID \(targetPID).")
            lastProcessFeedback = (msg, false)
            try? await Task.sleep(nanoseconds: 250_000_000)
            await refreshProcessesNow()
        case .blocked(let reason):
            lastProcessFeedback = (reason.localizedMessage(lang), true)
        case .failed(_, let message):
            lastProcessFeedback = (
                lang == .zhHans ? "无法退出进程：\(message)" : "Failed to quit process: \(message)",
                true
            )
        }
        return result
    }
}
