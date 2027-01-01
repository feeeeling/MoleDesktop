import Foundation

/// Explicit availability wrapper for telemetry subsystems that may be absent or degraded (`R3-20`).
/// Prevents missing metrics (e.g. when falling back from CLI to native Mach/sysctl mode) from being
/// silently masqueraded as `0 KB/s` network traffic or `"Thermal nominal"`.
public enum TelemetryFieldAvailability<Value: Sendable & Equatable>: Sendable, Equatable {
    case available(Value)
    case unavailable(reason: String)

    public var value: Value? {
        if case .available(let val) = self {
            return val
        }
        return nil
    }

    public var isAvailable: Bool {
        if case .available = self {
            return true
        }
        return false
    }

    public var unavailableReason: String? {
        if case .unavailable(let reason) = self {
            return reason
        }
        return nil
    }
}

/// Aggregated network throughput across sampled interfaces when network telemetry is available (`R3-20`).
public struct NetworkThroughputSummary: Sendable, Equatable {
    public let rxRateMBs: Double
    public let txRateMBs: Double
    public let interfaceCount: Int

    public init(rxRateMBs: Double, txRateMBs: Double, interfaceCount: Int) {
        self.rxRateMBs = rxRateMBs
        self.txRateMBs = txRateMBs
        self.interfaceCount = interfaceCount
    }
}

public struct StatusSnapshot: Codable, Sendable, Equatable {
    public var collectedAt: String?
    public var host: String
    public var platform: String
    public var uptime: String
    public var uptimeSeconds: Int64?
    public var procs: Int
    public var hardware: HardwareInfo
    public var healthScore: Int
    public var healthScoreMsg: String
    public var cpu: CPUMetrics
    public var gpu: [GPUMetric]?
    public var memory: MemoryMetrics
    public var disks: [DiskMetric]
    public var trashSize: Int64?
    public var diskIO: DiskIOMetrics?
    public var network: [NetworkMetric]?
    public var proxy: ProxyInfo?
    public var batteries: [BatteryMetric]?
    public var thermal: ThermalMetrics?
    public var topProcesses: [ProcessMetric]?
    public var isFromCLI: Bool

    enum CodingKeys: String, CodingKey {
        case collectedAt = "collected_at"
        case host
        case platform
        case uptime
        case uptimeSeconds = "uptime_seconds"
        case procs
        case hardware
        case healthScore = "health_score"
        case healthScoreMsg = "health_score_msg"
        case cpu
        case gpu
        case memory
        case disks
        case trashSize = "trash_size"
        case diskIO = "disk_io"
        case network
        case proxy
        case batteries
        case thermal
        case topProcesses = "top_processes"
    }

    public init(
        collectedAt: String? = nil,
        host: String,
        platform: String,
        uptime: String,
        uptimeSeconds: Int64? = nil,
        procs: Int,
        hardware: HardwareInfo,
        healthScore: Int,
        healthScoreMsg: String,
        cpu: CPUMetrics,
        gpu: [GPUMetric]? = nil,
        memory: MemoryMetrics,
        disks: [DiskMetric],
        trashSize: Int64? = nil,
        diskIO: DiskIOMetrics? = nil,
        network: [NetworkMetric]? = nil,
        proxy: ProxyInfo? = nil,
        batteries: [BatteryMetric]? = nil,
        thermal: ThermalMetrics? = nil,
        topProcesses: [ProcessMetric]? = nil,
        isFromCLI: Bool = true
    ) {
        self.collectedAt = collectedAt
        self.host = host
        self.platform = platform
        self.uptime = uptime
        self.uptimeSeconds = uptimeSeconds
        self.procs = procs
        self.hardware = hardware
        self.healthScore = healthScore
        self.healthScoreMsg = healthScoreMsg
        self.cpu = cpu
        self.gpu = gpu
        self.memory = memory
        self.disks = disks
        self.trashSize = trashSize
        self.diskIO = diskIO
        self.network = network
        self.proxy = proxy
        self.batteries = batteries
        self.thermal = thermal
        self.topProcesses = topProcesses
        self.isFromCLI = isFromCLI
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        collectedAt = try container.decodeIfPresent(String.self, forKey: .collectedAt)
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? Host.current().localizedName ?? "Mac"
        platform = try container.decodeIfPresent(String.self, forKey: .platform) ?? "darwin"
        uptime = try container.decodeIfPresent(String.self, forKey: .uptime) ?? "—"
        uptimeSeconds = try container.decodeIfPresent(Int64.self, forKey: .uptimeSeconds)
        procs = try container.decodeIfPresent(Int.self, forKey: .procs) ?? 0
        hardware = try container.decodeIfPresent(HardwareInfo.self, forKey: .hardware) ?? .placeholder
        healthScore = try container.decodeIfPresent(Int.self, forKey: .healthScore) ?? 0
        healthScoreMsg = try container.decodeIfPresent(String.self, forKey: .healthScoreMsg) ?? "Checking"
        cpu = try container.decodeIfPresent(CPUMetrics.self, forKey: .cpu) ?? .empty
        gpu = try container.decodeIfPresent([GPUMetric].self, forKey: .gpu)
        memory = try container.decodeIfPresent(MemoryMetrics.self, forKey: .memory) ?? .empty
        disks = try container.decodeIfPresent([DiskMetric].self, forKey: .disks) ?? []
        trashSize = try container.decodeIfPresent(Int64.self, forKey: .trashSize)
        diskIO = try container.decodeIfPresent(DiskIOMetrics.self, forKey: .diskIO)
        network = try container.decodeIfPresent([NetworkMetric].self, forKey: .network)
        proxy = try container.decodeIfPresent(ProxyInfo.self, forKey: .proxy)
        batteries = try container.decodeIfPresent([BatteryMetric].self, forKey: .batteries)
        thermal = try container.decodeIfPresent(ThermalMetrics.self, forKey: .thermal)
        topProcesses = try container.decodeIfPresent([ProcessMetric].self, forKey: .topProcesses)
        isFromCLI = true
    }

    public var primaryDisk: DiskMetric? {
        disks.first(where: { $0.mount == "/" }) ?? disks.first
    }

    /// First valid, non-negative GPU utilization percentage (filters `-1.0` / NaN sentinel values on Apple Silicon).
    public var primaryValidGPUUsage: Double? {
        gpu?.compactMap(\.validUsage).first
    }

    // MARK: - Explicit Telemetry Availability & Optional Accessors (R3-20)

    /// True when running in basic native fallback mode or when extended CLI sensors are absent.
    public var isBasicTelemetryMode: Bool {
        !isFromCLI
    }

    public var telemetrySourceLabel: String {
        isFromCLI ? "Mole CLI Telemetry" : "Native Basic Telemetry"
    }

    /// Returns `nil` when network rate telemetry was not sampled (never spoofing `0.0` for missing data).
    public var totalRxMBsIfAvailable: Double? {
        guard let network else { return nil }
        return network.reduce(0) { $0 + max(0, $1.rxRateMBs) }
    }

    /// Returns `nil` when network rate telemetry was not sampled (never spoofing `0.0` for missing data).
    public var totalTxMBsIfAvailable: Double? {
        guard let network else { return nil }
        return network.reduce(0) { $0 + max(0, $1.txRateMBs) }
    }

    public var hasNetworkRateTelemetry: Bool {
        network != nil
    }

    public var hasDiskIOTelemetry: Bool {
        diskIO != nil
    }

    public var hasThermalSensorTelemetry: Bool {
        guard let thermal else { return false }
        return thermal.hasAnySensorReading
    }

    public var networkThroughputAvailability: TelemetryFieldAvailability<NetworkThroughputSummary> {
        guard let network else {
            return .unavailable(
                reason: isFromCLI
                    ? "Network interface throughput unavailable in this snapshot."
                    : "Network throughput requires Mole CLI telemetry (unavailable in Native Basic Mode)."
            )
        }
        let rx = network.reduce(0) { $0 + max(0, $1.rxRateMBs) }
        let tx = network.reduce(0) { $0 + max(0, $1.txRateMBs) }
        return .available(NetworkThroughputSummary(rxRateMBs: rx, txRateMBs: tx, interfaceCount: network.count))
    }

    public var diskIOAvailability: TelemetryFieldAvailability<DiskIOMetrics> {
        guard let diskIO else {
            return .unavailable(
                reason: isFromCLI
                    ? "Disk I/O throughput unavailable in this snapshot."
                    : "Disk I/O rate requires Mole CLI telemetry (unavailable in Native Basic Mode)."
            )
        }
        return .available(diskIO)
    }

    public var thermalAvailability: TelemetryFieldAvailability<ThermalMetrics> {
        guard let thermal, thermal.hasAnySensorReading else {
            return .unavailable(
                reason: isFromCLI
                    ? "Hardware thermal sensors did not report readings."
                    : "Hardware thermal sensors unavailable in Native Basic Mode."
            )
        }
        return .available(thermal)
    }

    public var cpuTemperatureAvailability: TelemetryFieldAvailability<Double> {
        guard let temp = thermal?.cpuTemp, temp > 0 else {
            return .unavailable(reason: "CPU die temperature sensor unavailable.")
        }
        return .available(temp)
    }

    // Legacy non-optional getters retained for backward compatibility; prefer `totalRxMBsIfAvailable` / `networkThroughputAvailability`.
    public var totalRxMBs: Double {
        totalRxMBsIfAvailable ?? 0
    }

    public var totalTxMBs: Double {
        totalTxMBsIfAvailable ?? 0
    }
}

public struct HardwareInfo: Codable, Sendable, Equatable {
    public var model: String
    public var cpuModel: String
    public var totalRAM: String
    public var diskSize: String
    public var osVersion: String
    public var refreshRate: String?

    enum CodingKeys: String, CodingKey {
        case model
        case cpuModel = "cpu_model"
        case totalRAM = "total_ram"
        case diskSize = "disk_size"
        case osVersion = "os_version"
        case refreshRate = "refresh_rate"
    }

    public init(model: String, cpuModel: String, totalRAM: String, diskSize: String, osVersion: String, refreshRate: String? = nil) {
        self.model = model
        self.cpuModel = cpuModel
        self.totalRAM = totalRAM
        self.diskSize = diskSize
        self.osVersion = osVersion
        self.refreshRate = refreshRate
    }

    public static let placeholder = HardwareInfo(
        model: "Mac",
        cpuModel: "Apple Silicon",
        totalRAM: "—",
        diskSize: "—",
        osVersion: "macOS",
        refreshRate: nil
    )
}

public struct CPUMetrics: Codable, Sendable, Equatable {
    public var usage: Double
    public var perCore: [Double]?
    public var load1: Double
    public var load5: Double
    public var load15: Double
    public var coreCount: Int
    public var logicalCPU: Int
    public var pCoreCount: Int?
    public var eCoreCount: Int?

    enum CodingKeys: String, CodingKey {
        case usage
        case perCore = "per_core"
        case load1, load5, load15
        case coreCount = "core_count"
        case logicalCPU = "logical_cpu"
        case pCoreCount = "p_core_count"
        case eCoreCount = "e_core_count"
    }

    public init(usage: Double, perCore: [Double]? = nil, load1: Double = 0, load5: Double = 0, load15: Double = 0, coreCount: Int = 0, logicalCPU: Int = 0, pCoreCount: Int? = nil, eCoreCount: Int? = nil) {
        self.usage = usage
        self.perCore = perCore
        self.load1 = load1
        self.load5 = load5
        self.load15 = load15
        self.coreCount = coreCount
        self.logicalCPU = logicalCPU
        self.pCoreCount = pCoreCount
        self.eCoreCount = eCoreCount
    }

    public static let empty = CPUMetrics(usage: 0)
}

public struct GPUMetric: Codable, Sendable, Equatable {
    public var name: String
    public var usage: Double
    public var coreCount: Int?

    enum CodingKeys: String, CodingKey {
        case name
        case usage
        case coreCount = "core_count"
    }

    public init(name: String, usage: Double, coreCount: Int? = nil) {
        self.name = name
        self.usage = usage
        self.coreCount = coreCount
    }

    /// Returns clamped GPU usage in `[0, 100]` when reported as a valid non-negative reading, or `nil` for unavailable sentinels (e.g. `-1.0`).
    public var validUsage: Double? {
        guard usage.isFinite && usage >= 0 else { return nil }
        return min(100.0, usage)
    }
}

public struct MemoryMetrics: Codable, Sendable, Equatable {
    public var used: Int64
    public var total: Int64
    public var available: Int64
    public var usedPercent: Double
    public var swapUsed: Int64?
    public var swapTotal: Int64?
    public var cached: Int64?
    public var pressure: String

    enum CodingKeys: String, CodingKey {
        case used, total, available
        case usedPercent = "used_percent"
        case swapUsed = "swap_used"
        case swapTotal = "swap_total"
        case cached, pressure
    }

    public init(used: Int64, total: Int64, available: Int64, usedPercent: Double, swapUsed: Int64? = nil, swapTotal: Int64? = nil, cached: Int64? = nil, pressure: String = "normal") {
        self.used = used
        self.total = total
        self.available = available
        self.usedPercent = usedPercent
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.cached = cached
        self.pressure = pressure
    }

    public static let empty = MemoryMetrics(used: 0, total: 0, available: 0, usedPercent: 0)
}

public struct DiskMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: String { mount }
    public var mount: String
    public var device: String
    public var used: Int64
    public var total: Int64
    public var usedPercent: Double
    public var fstype: String
    public var external: Bool
    public var smartStatus: String?

    public var free: Int64 { max(0, total - used) }

    public var displayName: String {
        if mount == "/" {
            return "Macintosh HD"
        }
        return URL(fileURLWithPath: mount).lastPathComponent
    }

    enum CodingKeys: String, CodingKey {
        case mount, device, used, total
        case usedPercent = "used_percent"
        case fstype, external
        case smartStatus = "smart_status"
    }

    public init(mount: String, device: String, used: Int64, total: Int64, usedPercent: Double, fstype: String, external: Bool, smartStatus: String? = nil) {
        self.mount = mount
        self.device = device
        self.used = used
        self.total = total
        self.usedPercent = usedPercent
        self.fstype = fstype
        self.external = external
        self.smartStatus = smartStatus
    }
}

public struct DiskIOMetrics: Codable, Sendable, Equatable {
    public var readRate: Double
    public var writeRate: Double

    enum CodingKeys: String, CodingKey {
        case readRate = "read_rate"
        case writeRate = "write_rate"
    }

    public init(readRate: Double, writeRate: Double) {
        self.readRate = readRate
        self.writeRate = writeRate
    }
}

public struct NetworkMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var rxRateMBs: Double
    public var txRateMBs: Double
    public var ip: String

    enum CodingKeys: String, CodingKey {
        case name
        case rxRateMBs = "rx_rate_mbs"
        case txRateMBs = "tx_rate_mbs"
        case ip
    }

    public init(name: String, rxRateMBs: Double, txRateMBs: Double, ip: String) {
        self.name = name
        self.rxRateMBs = rxRateMBs
        self.txRateMBs = txRateMBs
        self.ip = ip
    }
}

public struct ProxyInfo: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var type: String
    public var host: String

    public init(enabled: Bool, type: String, host: String) {
        self.enabled = enabled
        self.type = type
        self.host = host
    }
}

public struct BatteryMetric: Codable, Sendable, Equatable {
    public var percent: Double?
    public var status: String?
    public var timeLeft: String?
    public var health: String?
    public var cycleCount: Int?

    enum CodingKeys: String, CodingKey {
        case percent, status
        case timeLeft = "time_left"
        case health
        case cycleCount = "cycle_count"
    }

    public init(
        percent: Double? = nil,
        status: String? = nil,
        timeLeft: String? = nil,
        health: String? = nil,
        cycleCount: Int? = nil
    ) {
        self.percent = percent
        self.status = status
        self.timeLeft = timeLeft
        self.health = health
        self.cycleCount = cycleCount
    }
}

public struct ThermalMetrics: Codable, Sendable, Equatable {
    public var cpuTemp: Double?
    public var gpuTemp: Double?
    public var batteryTemp: Double?
    public var fanSpeed: Double?
    public var fanCount: Int?
    public var systemPower: Double?
    public var adapterPower: Double?
    public var batteryPower: Double?
    public var thermalPressure: String?

    enum CodingKeys: String, CodingKey {
        case cpuTemp = "cpu_temp"
        case gpuTemp = "gpu_temp"
        case batteryTemp = "battery_temp"
        case fanSpeed = "fan_speed"
        case fanCount = "fan_count"
        case systemPower = "system_power"
        case adapterPower = "adapter_power"
        case batteryPower = "battery_power"
        case thermalPressure = "thermal_pressure"
    }

    public init(
        cpuTemp: Double? = nil,
        gpuTemp: Double? = nil,
        batteryTemp: Double? = nil,
        fanSpeed: Double? = nil,
        fanCount: Int? = nil,
        systemPower: Double? = nil,
        adapterPower: Double? = nil,
        batteryPower: Double? = nil,
        thermalPressure: String? = nil
    ) {
        self.cpuTemp = cpuTemp
        self.gpuTemp = gpuTemp
        self.batteryTemp = batteryTemp
        self.fanSpeed = fanSpeed
        self.fanCount = fanCount
        self.systemPower = systemPower
        self.adapterPower = adapterPower
        self.batteryPower = batteryPower
        self.thermalPressure = thermalPressure
    }

    /// True only when at least one hardware thermal/power/fan sensor or OS thermal pressure value was actually sampled (`R3-20`).
    public var hasAnySensorReading: Bool {
        if let cpuTemp, cpuTemp > 0 { return true }
        if let gpuTemp, gpuTemp > 0 { return true }
        if let batteryTemp, batteryTemp > 0 { return true }
        if fanSpeed != nil { return true }
        if let systemPower, systemPower > 0 { return true }
        if let thermalPressure, !thermalPressure.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }
}

public struct ProcessMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { pid }
    public var pid: Int
    public var ppid: Int?
    public var name: String
    public var command: String?
    public var cpu: Double
    public var memory: Double
    public var memoryBytes: Int64?

    enum CodingKeys: String, CodingKey {
        case pid, ppid, name, command, cpu, memory
        case memoryBytes = "memory_bytes"
    }

    public init(
        pid: Int,
        ppid: Int? = nil,
        name: String,
        command: String? = nil,
        cpu: Double,
        memory: Double,
        memoryBytes: Int64? = nil
    ) {
        self.pid = pid
        self.ppid = ppid
        self.name = name
        self.command = command
        self.cpu = cpu
        self.memory = memory
        self.memoryBytes = memoryBytes
    }
}
