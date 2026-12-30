import Foundation
import Darwin
import IOKit.ps

public final class NativeSystemMetrics: @unchecked Sendable {
    private var previousCPUInfo: [Int32]?
    private let lock = NSLock()

    public init() {}

    /// Captures native Mach/sysctl/IOKit basic telemetry (`isFromCLI = false`).
    /// Unavailable CLI-only subsystems (`network`, `diskIO`, hardware die `cpuTemp`) remain explicitly `nil`
    /// so `StatusSnapshot.networkThroughputAvailability` / `cpuTemperatureAvailability` report `.unavailable`
    /// rather than spoofing `0 KB/s` or fake temperatures (`R3-20`), while real OS `ProcessInfo.thermalState`
    /// is recorded only when explicitly queried.
    public func captureSnapshot(includeOSThermalPressure: Bool = false) -> StatusSnapshot {
        let cpu = sampleCPU()
        let memory = sampleMemory()
        let disks = sampleDisks()
        let batteries = sampleBattery()
        let uptimeSec = Int64(ProcessInfo.processInfo.systemUptime)
        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osStr = "macOS \(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"

        let totalRAMGB = Double(memory.total) / 1_073_741_824.0
        let primaryDisk = disks.first(where: { $0.mount == "/" }) ?? disks.first
        let diskTotalStr = primaryDisk.map { ByteFormatting.formatCompactGB($0.total) } ?? "—"

        let score = computeHealthScore(cpuPercent: cpu.usage, memPercent: memory.usedPercent, diskPercent: primaryDisk?.usedPercent ?? 0)
        let msg: String
        switch score {
        case 85...100: msg = "Excellent"
        case 70..<85: msg = "Good"
        case 50..<70: msg = "Fair"
        default: msg = "Attention"
        }

        let nativeThermal: ThermalMetrics? = includeOSThermalPressure
            ? ThermalMetrics(thermalPressure: Self.describeOSThermalState(ProcessInfo.processInfo.thermalState))
            : nil

        return StatusSnapshot(
            collectedAt: ISO8601DateFormatter().string(from: Date()),
            host: Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
            platform: "darwin \(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)",
            uptime: formatUptime(uptimeSec),
            uptimeSeconds: uptimeSec,
            procs: 0,
            hardware: HardwareInfo(
                model: sysctlString("hw.model") ?? "Mac",
                cpuModel: sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon",
                totalRAM: String(format: "%.1f GB", totalRAMGB),
                diskSize: diskTotalStr,
                osVersion: osStr,
                refreshRate: nil
            ),
            healthScore: score,
            healthScoreMsg: msg,
            cpu: cpu,
            gpu: nil,
            memory: memory,
            disks: disks,
            trashSize: nil,
            diskIO: nil,
            network: nil,
            proxy: nil,
            batteries: batteries,
            thermal: nativeThermal,
            topProcesses: nil,
            isFromCLI: false
        )
    }

    public static func describeOSThermalState(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal:
            return "Nominal"
        case .fair:
            return "Fair"
        case .serious:
            return "Serious"
        case .critical:
            return "Critical"
        @unknown default:
            return "Unknown"
        }
    }

    private func computeHealthScore(cpuPercent: Double, memPercent: Double, diskPercent: Double) -> Int {
        var score = 100.0
        if cpuPercent > 60 { score -= (cpuPercent - 60) * 0.4 }
        if memPercent > 80 { score -= (memPercent - 80) * 0.8 }
        if diskPercent > 85 { score -= (diskPercent - 85) * 1.2 }
        return max(10, min(100, Int(score.rounded())))
    }

    private func sampleCPU() -> CPUMetrics {
        var numCPUs: natural_t = 0
        var cpuInfoPtr: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfoPtr,
            &numCPUInfo
        )

        var overallUsage: Double = 0
        var perCoreUsage: [Double] = []

        if kr == KERN_SUCCESS, let info = cpuInfoPtr {
            let count = Int(numCPUInfo)
            let current = Array(UnsafeBufferPointer(start: info, count: count))
            vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: info),
                vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride)
            )

            lock.lock()
            let prev = previousCPUInfo
            previousCPUInfo = current
            lock.unlock()

            let cores = Int(numCPUs)
            var totalActive: Double = 0
            var totalAll: Double = 0

            for i in 0..<cores {
                let base = Int(CPU_STATE_MAX) * i
                let user = Double(current[base + Int(CPU_STATE_USER)])
                let sys = Double(current[base + Int(CPU_STATE_SYSTEM)])
                let nice = Double(current[base + Int(CPU_STATE_NICE)])
                let idle = Double(current[base + Int(CPU_STATE_IDLE)])

                let active: Double
                let total: Double
                if let prev, prev.count == current.count {
                    let dUser = user - Double(prev[base + Int(CPU_STATE_USER)])
                    let dSys = sys - Double(prev[base + Int(CPU_STATE_SYSTEM)])
                    let dNice = nice - Double(prev[base + Int(CPU_STATE_NICE)])
                    let dIdle = idle - Double(prev[base + Int(CPU_STATE_IDLE)])
                    active = max(0, dUser + dSys + dNice)
                    total = max(1, active + max(0, dIdle))
                } else {
                    active = max(0, user + sys + nice)
                    total = max(1, active + max(0, idle))
                }

                perCoreUsage.append((active / total) * 100.0)
                totalActive += active
                totalAll += total
            }
            overallUsage = totalAll > 0 ? (totalActive / totalAll) * 100.0 : 0
        }

        var loadAvg = [Double](repeating: 0, count: 3)
        getloadavg(&loadAvg, 3)

        let logical = ProcessInfo.processInfo.processorCount
        return CPUMetrics(
            usage: overallUsage,
            perCore: perCoreUsage.isEmpty ? nil : perCoreUsage,
            load1: loadAvg[0],
            load5: loadAvg[1],
            load15: loadAvg[2],
            coreCount: logical,
            logicalCPU: logical
        )
    }

    private func sampleMemory() -> MemoryMetrics {
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            return MemoryMetrics(used: 0, total: total, available: total, usedPercent: 0)
        }
        let pageSize = Int64(vm_kernel_page_size)
        let active = Int64(vmStats.active_count) * pageSize
        let wired = Int64(vmStats.wire_count) * pageSize
        let compressed = Int64(vmStats.compressor_page_count) * pageSize
        let cached = Int64(vmStats.external_page_count) * pageSize
        let used = min(total, active + wired + compressed)
        let available = max(0, total - used)
        let percent = total > 0 ? (Double(used) / Double(total)) * 100.0 : 0
        let pressure: String
        if percent >= 88 { pressure = "critical" }
        else if percent >= 76 { pressure = "warn" }
        else { pressure = "normal" }

        return MemoryMetrics(
            used: used,
            total: total,
            available: available,
            usedPercent: percent,
            cached: cached,
            pressure: pressure
        )
    }

    private func sampleDisks() -> [DiskMetric] {
        let rootURL = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let values = try? rootURL.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity
        else { return [] }

        let free: Int64
        if let important = values.volumeAvailableCapacityForImportantUsage {
            free = important
        } else if let avail = values.volumeAvailableCapacity {
            free = Int64(avail)
        } else {
            free = 0
        }
        let total64 = Int64(total)
        let used = max(0, total64 - free)
        let pct = total64 > 0 ? (Double(used) / Double(total64)) * 100.0 : 0

        return [
            DiskMetric(
                mount: "/",
                device: "/dev/disk",
                used: used,
                total: total64,
                usedPercent: pct,
                fstype: "apfs",
                external: false,
                smartStatus: nil
            )
        ]
    }

    private func sampleBattery() -> [BatteryMetric]? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty
        else { return nil }

        var results: [BatteryMetric] = []
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let cur = desc[kIOPSCurrentCapacityKey as String] as? Double
            let maxCap = desc[kIOPSMaxCapacityKey as String] as? Double
            let pct = (cur != nil && maxCap != nil && maxCap! > 0) ? (cur! / maxCap!) * 100.0 : nil
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let powerState = desc[kIOPSPowerSourceStateKey as String] as? String
            let status: String
            if isCharging {
                status = "Charging"
            } else if powerState == kIOPSACPowerValue {
                status = "AC Power"
            } else {
                status = "On Battery"
            }
            results.append(BatteryMetric(percent: pct, status: status, timeLeft: nil, health: nil, cycleCount: nil))
        }
        return results.isEmpty ? nil : results
    }

    private func sysctlString(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    private func formatUptime(_ seconds: Int64) -> String {
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let mins = (seconds % 3600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        }
        return "\(hours)h \(mins)m"
    }
}
