import Foundation
import Darwin
import IOKit

// MARK: - 90-Point Ring Buffer & Multi-Series HUD History

public struct TelemetryRingBuffer<Element: Sendable & Equatable>: Sendable, Equatable {
    public let capacity: Int
    public private(set) var values: [Element]

    public init(capacity: Int = 90, initialValues: [Element] = []) {
        let cap = max(1, capacity)
        self.capacity = cap
        if initialValues.count > cap {
            self.values = Array(initialValues.suffix(cap))
        } else {
            self.values = initialValues
        }
    }

    public var count: Int { values.count }
    public var isEmpty: Bool { values.isEmpty }
    public var last: Element? { values.last }

    public mutating func append(_ element: Element) {
        values.append(element)
        if values.count > capacity {
            values.removeFirst(values.count - capacity)
        }
    }

    public mutating func removeAll() {
        values.removeAll(keepingCapacity: true)
    }
}

public struct HUDTelemetryPoint: Sendable, Equatable {
    public let timestamp: Date
    public let cpuPercent: Double
    public let gpuPercent: Double?
    public let memoryPercent: Double
    public let networkRxBytesPerSec: Double
    public let networkTxBytesPerSec: Double
    public let diskReadBytesPerSec: Double
    public let diskWriteBytesPerSec: Double
    public let peakTemperatureC: Double?

    public init(
        timestamp: Date = Date(),
        cpuPercent: Double,
        gpuPercent: Double? = nil,
        memoryPercent: Double,
        networkRxBytesPerSec: Double = 0,
        networkTxBytesPerSec: Double = 0,
        diskReadBytesPerSec: Double = 0,
        diskWriteBytesPerSec: Double = 0,
        peakTemperatureC: Double? = nil
    ) {
        self.timestamp = timestamp
        self.cpuPercent = min(100, max(0, cpuPercent))
        self.gpuPercent = gpuPercent.flatMap { ($0.isFinite && $0 >= 0) ? min(100, $0) : nil }
        self.memoryPercent = min(100, max(0, memoryPercent))
        self.networkRxBytesPerSec = max(0, networkRxBytesPerSec)
        self.networkTxBytesPerSec = max(0, networkTxBytesPerSec)
        self.diskReadBytesPerSec = max(0, diskReadBytesPerSec)
        self.diskWriteBytesPerSec = max(0, diskWriteBytesPerSec)
        self.peakTemperatureC = peakTemperatureC.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
    }
}

public struct HUDTelemetryHistory: Sendable, Equatable {
    public static let defaultCapacity = 90

    public private(set) var cpu: TelemetryRingBuffer<Double>
    public private(set) var gpu: TelemetryRingBuffer<Double>
    public private(set) var memory: TelemetryRingBuffer<Double>
    public private(set) var networkRxBps: TelemetryRingBuffer<Double>
    public private(set) var networkTxBps: TelemetryRingBuffer<Double>
    public private(set) var diskReadBps: TelemetryRingBuffer<Double>
    public private(set) var diskWriteBps: TelemetryRingBuffer<Double>
    public private(set) var peakTempC: TelemetryRingBuffer<Double>
    public private(set) var timestamps: TelemetryRingBuffer<Date>

    public init(capacity: Int = HUDTelemetryHistory.defaultCapacity) {
        self.cpu = TelemetryRingBuffer(capacity: capacity)
        self.gpu = TelemetryRingBuffer(capacity: capacity)
        self.memory = TelemetryRingBuffer(capacity: capacity)
        self.networkRxBps = TelemetryRingBuffer(capacity: capacity)
        self.networkTxBps = TelemetryRingBuffer(capacity: capacity)
        self.diskReadBps = TelemetryRingBuffer(capacity: capacity)
        self.diskWriteBps = TelemetryRingBuffer(capacity: capacity)
        self.peakTempC = TelemetryRingBuffer(capacity: capacity)
        self.timestamps = TelemetryRingBuffer(capacity: capacity)
    }

    public mutating func record(_ point: HUDTelemetryPoint) {
        timestamps.append(point.timestamp)
        cpu.append(point.cpuPercent)
        gpu.append(point.gpuPercent ?? 0)
        memory.append(point.memoryPercent)
        networkRxBps.append(point.networkRxBytesPerSec)
        networkTxBps.append(point.networkTxBytesPerSec)
        diskReadBps.append(point.diskReadBytesPerSec)
        diskWriteBps.append(point.diskWriteBytesPerSec)
        if let temp = point.peakTemperatureC {
            peakTempC.append(temp)
        } else if let prev = peakTempC.last {
            peakTempC.append(prev)
        } else {
            peakTempC.append(0)
        }
    }

    public mutating func clear() {
        timestamps.removeAll()
        cpu.removeAll()
        gpu.removeAll()
        memory.removeAll()
        networkRxBps.removeAll()
        networkTxBps.removeAll()
        diskReadBps.removeAll()
        diskWriteBps.removeAll()
        peakTempC.removeAll()
    }
}

// MARK: - Dual-Frequency Cadence Scheduler Logic

public struct HUDTelemetryCadenceSchedule: Sendable, Equatable {
    public let preset: HUDCadencePreset
    public let foregroundConsumerCount: Int
    public let keepBackgroundTrendHistory: Bool

    public init(
        preset: HUDCadencePreset,
        foregroundConsumerCount: Int,
        keepBackgroundTrendHistory: Bool
    ) {
        self.preset = preset
        self.foregroundConsumerCount = max(0, foregroundConsumerCount)
        self.keepBackgroundTrendHistory = keepBackgroundTrendHistory
    }

    public var isForegroundActive: Bool {
        foregroundConsumerCount > 0
    }

    public var pollingIntervalSeconds: TimeInterval {
        isForegroundActive ? preset.foregroundIntervalSeconds : preset.backgroundIntervalSeconds
    }

    public var shouldRecordTrendPoint: Bool {
        isForegroundActive || keepBackgroundTrendHistory
    }
}

// MARK: - Native IOKit Disk I/O Rate Monitor (Zero-Blocking)

public struct DiskIORateSnapshot: Sendable, Equatable {
    public let readBytesPerSec: Double
    public let writeBytesPerSec: Double
    public let cumulativeReadBytes: UInt64
    public let cumulativeWriteBytes: UInt64

    public var readMBs: Double { readBytesPerSec / 1_048_576.0 }
    public var writeMBs: Double { writeBytesPerSec / 1_048_576.0 }

    public var asDiskIOMetrics: DiskIOMetrics {
        DiskIOMetrics(readRate: readMBs, writeRate: writeMBs)
    }

    public init(
        readBytesPerSec: Double,
        writeBytesPerSec: Double,
        cumulativeReadBytes: UInt64,
        cumulativeWriteBytes: UInt64
    ) {
        self.readBytesPerSec = max(0, readBytesPerSec)
        self.writeBytesPerSec = max(0, writeBytesPerSec)
        self.cumulativeReadBytes = cumulativeReadBytes
        self.cumulativeWriteBytes = cumulativeWriteBytes
    }
}

public final class NativeDiskIOMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var previousReadBytes: UInt64?
    private var previousWriteBytes: UInt64?
    private var previousTimestamp: TimeInterval?

    public init() {}

    public func sample() -> DiskIORateSnapshot? {
        guard let totals = Self.readCumulativeBlockStorageBytes() else {
            return nil
        }
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        defer { lock.unlock() }

        defer {
            previousReadBytes = totals.read
            previousWriteBytes = totals.write
            previousTimestamp = now
        }

        guard let prevRead = previousReadBytes,
              let prevWrite = previousWriteBytes,
              let prevTime = previousTimestamp
        else {
            return DiskIORateSnapshot(
                readBytesPerSec: 0,
                writeBytesPerSec: 0,
                cumulativeReadBytes: totals.read,
                cumulativeWriteBytes: totals.write
            )
        }

        let dt = now - prevTime
        guard dt > 0.05 else {
            return DiskIORateSnapshot(
                readBytesPerSec: 0,
                writeBytesPerSec: 0,
                cumulativeReadBytes: totals.read,
                cumulativeWriteBytes: totals.write
            )
        }

        let deltaRead = totals.read >= prevRead ? (totals.read - prevRead) : 0
        let deltaWrite = totals.write >= prevWrite ? (totals.write - prevWrite) : 0

        return DiskIORateSnapshot(
            readBytesPerSec: Double(deltaRead) / dt,
            writeBytesPerSec: Double(deltaWrite) / dt,
            cumulativeReadBytes: totals.read,
            cumulativeWriteBytes: totals.write
        )
    }

    public static func readCumulativeBlockStorageBytes() -> (read: UInt64, write: UInt64)? {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else { return nil }
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var foundAny = false

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = propsRef?.takeRetainedValue() as? [String: Any],
               let stats = dict["Statistics"] as? [String: Any]
            {
                if let r = stats["Bytes (Read)"] as? NSNumber {
                    totalRead &+= r.uint64Value
                    foundAny = true
                }
                if let w = stats["Bytes (Write)"] as? NSNumber {
                    totalWrite &+= w.uint64Value
                    foundAny = true
                }
            }
        }

        return foundAny ? (totalRead, totalWrite) : nil
    }
}

// MARK: - Native getifaddrs Network Traffic & Session Counter Monitor

public struct NetworkTrafficSnapshot: Sendable, Equatable {
    public let rxBytesPerSec: Double
    public let txBytesPerSec: Double
    public let sessionRxBytes: UInt64
    public let sessionTxBytes: UInt64
    public let primaryInterfaceName: String?
    public let primaryIPAddress: String?
    public let interfaces: [NetworkMetric]

    public var rxMBs: Double { rxBytesPerSec / 1_048_576.0 }
    public var txMBs: Double { txBytesPerSec / 1_048_576.0 }

    public init(
        rxBytesPerSec: Double,
        txBytesPerSec: Double,
        sessionRxBytes: UInt64,
        sessionTxBytes: UInt64,
        primaryInterfaceName: String?,
        primaryIPAddress: String?,
        interfaces: [NetworkMetric]
    ) {
        self.rxBytesPerSec = max(0, rxBytesPerSec)
        self.txBytesPerSec = max(0, txBytesPerSec)
        self.sessionRxBytes = sessionRxBytes
        self.sessionTxBytes = sessionTxBytes
        self.primaryInterfaceName = primaryInterfaceName
        self.primaryIPAddress = primaryIPAddress
        self.interfaces = interfaces
    }
}

public final class NativeNetworkTrafficMonitor: @unchecked Sendable {
    private struct InterfaceCounters {
        var rxBytes: UInt64 = 0
        var txBytes: UInt64 = 0
        var ipAddress: String = ""
        var isUp: Bool = false
    }

    private let lock = NSLock()
    private var previousByInterface: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var previousTimestamp: TimeInterval?
    private var sessionRxBytes: UInt64 = 0
    private var sessionTxBytes: UInt64 = 0

    public init() {}

    public func resetSessionTotals() {
        lock.lock()
        sessionRxBytes = 0
        sessionTxBytes = 0
        lock.unlock()
    }

    public func sample() -> NetworkTrafficSnapshot? {
        guard let currentMap = Self.readPhysicalInterfaceCounters() else {
            return nil
        }
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        defer { lock.unlock() }

        let prevTime = previousTimestamp
        let prevMap = previousByInterface

        var totalRxRate: Double = 0
        var totalTxRate: Double = 0
        var metrics: [NetworkMetric] = []

        let dt = prevTime.map { now - $0 } ?? 0
        let canComputeRates = prevTime != nil && dt > 0.05

        for (name, cur) in currentMap.sorted(by: { $0.key < $1.key }) {
            var ifaceRxRate: Double = 0
            var ifaceTxRate: Double = 0

            if canComputeRates, let prev = prevMap[name] {
                let dRx = Self.counterDelta(current: cur.rxBytes, previous: prev.rx)
                let dTx = Self.counterDelta(current: cur.txBytes, previous: prev.tx)
                sessionRxBytes &+= dRx
                sessionTxBytes &+= dTx
                ifaceRxRate = Double(dRx) / dt
                ifaceTxRate = Double(dTx) / dt
                totalRxRate += ifaceRxRate
                totalTxRate += ifaceTxRate
            }

            if cur.isUp || !cur.ipAddress.isEmpty || ifaceRxRate > 0 || ifaceTxRate > 0 {
                metrics.append(
                    NetworkMetric(
                        name: name,
                        rxRateMBs: ifaceRxRate / 1_048_576.0,
                        txRateMBs: ifaceTxRate / 1_048_576.0,
                        ip: cur.ipAddress
                    )
                )
            }
        }

        previousByInterface = currentMap.mapValues { ($0.rxBytes, $0.txBytes) }
        previousTimestamp = now

        let primary = metrics.first(where: { !$0.ip.isEmpty && $0.name == "en0" })
            ?? metrics.first(where: { !$0.ip.isEmpty })
            ?? metrics.first

        return NetworkTrafficSnapshot(
            rxBytesPerSec: totalRxRate,
            txBytesPerSec: totalTxRate,
            sessionRxBytes: sessionRxBytes,
            sessionTxBytes: sessionTxBytes,
            primaryInterfaceName: primary?.name,
            primaryIPAddress: primary.flatMap { $0.ip.isEmpty ? nil : $0.ip },
            interfaces: metrics
        )
    }

    /// Handles 32-bit `if_data.ifi_ibytes`/`ifi_obytes` wrap-around safely without negative spikes.
    static func counterDelta(current: UInt64, previous: UInt64) -> UInt64 {
        if current >= previous {
            return current - previous
        }
        // Handle 32-bit counter wraparound if values were below 2^32
        if previous <= UInt64(UInt32.max) && current <= UInt64(UInt32.max) {
            return (UInt64(UInt32.max) - previous) + current + 1
        }
        return 0
    }

    private static func readPhysicalInterfaceCounters() -> [String: InterfaceCounters]? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return nil
        }
        defer { freeifaddrs(ifaddrPtr) }

        var result: [String: InterfaceCounters] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let cName = ptr.pointee.ifa_name else { continue }
            let name = String(cString: cName)

            // Focus on real physical & active Ethernet/Wi-Fi/USB/Thunderbolt interfaces (en*, bridge*)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }

            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
            var entry = result[name] ?? InterfaceCounters()
            if isUp { entry.isUp = true }

            if let addr = ptr.pointee.ifa_addr {
                let family = Int32(addr.pointee.sa_family)
                if family == AF_LINK, let dataPtr = ptr.pointee.ifa_data {
                    let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                    entry.rxBytes = UInt64(data.ifi_ibytes)
                    entry.txBytes = UInt64(data.ifi_obytes)
                } else if family == AF_INET {
                    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let len = socklen_t(addr.pointee.sa_len)
                    if getnameinfo(addr, len, &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostBuffer)
                        if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                            entry.ipAddress = ip
                        }
                    }
                }
            }
            result[name] = entry
        }

        return result
    }
}

// MARK: - NativeSystemMetrics Live HUD Enrichment

extension NativeSystemMetrics {
    /// Captures a fast, non-blocking native telemetry snapshot enriched with native Disk I/O,
    /// native Network throughput, and optional Thermal/Process data — suitable for 1.5s–2.0s HUD polling.
    public func captureEnrichedNativeSnapshot(
        diskIO: DiskIORateSnapshot? = nil,
        networkTraffic: NetworkTrafficSnapshot? = nil,
        thermal: ThermalMetrics? = nil,
        topProcesses: [ProcessMetric]? = nil,
        includeOSThermalPressure: Bool = true
    ) -> StatusSnapshot {
        var snap = captureSnapshot(includeOSThermalPressure: includeOSThermalPressure)
        if let diskIO {
            snap.diskIO = diskIO.asDiskIOMetrics
        }
        if let networkTraffic, !networkTraffic.interfaces.isEmpty {
            snap.network = networkTraffic.interfaces
        }
        if let thermal {
            snap.thermal = thermal
        }
        if let topProcesses {
            snap.topProcesses = topProcesses
            snap.procs = max(snap.procs, topProcesses.count)
        }
        return snap
    }
}
