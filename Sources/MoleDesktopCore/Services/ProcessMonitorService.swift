import Foundation
import Darwin
import AppKit

public enum ProcessSortKey: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu = "cpu"
    case memory = "memory"

    public var id: String { rawValue }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .cpu: return lang == .zhHans ? "按 CPU 排序" : "By CPU"
        case .memory: return lang == .zhHans ? "按内存排序" : "By Memory"
        }
    }
}

public struct LiveProcessInfo: Identifiable, Sendable, Equatable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let uid: uid_t
    public let name: String
    public let executablePath: String?
    public let bundleIdentifier: String?
    public let iconPath: String?
    public let cpuPercent: Double
    public let memoryBytes: Int64
    public let isUserTerminable: Bool
    public let protectionReason: String?

    public init(
        pid: Int32,
        uid: uid_t,
        name: String,
        executablePath: String? = nil,
        bundleIdentifier: String? = nil,
        iconPath: String? = nil,
        cpuPercent: Double,
        memoryBytes: Int64,
        isUserTerminable: Bool,
        protectionReason: String? = nil
    ) {
        self.pid = pid
        self.uid = uid
        self.name = name
        self.executablePath = executablePath
        self.bundleIdentifier = bundleIdentifier
        self.iconPath = iconPath
        self.cpuPercent = max(0, cpuPercent)
        self.memoryBytes = max(0, memoryBytes)
        self.isUserTerminable = isUserTerminable
        self.protectionReason = protectionReason
    }

    public var asProcessMetric: ProcessMetric {
        let totalMem = Double(max(1, ProcessInfo.processInfo.physicalMemory))
        let memPct = (Double(memoryBytes) / totalMem) * 100.0
        return ProcessMetric(
            pid: Int(pid),
            ppid: nil,
            name: name,
            command: executablePath,
            cpu: cpuPercent,
            memory: memPct,
            memoryBytes: memoryBytes
        )
    }
}

public enum ProcessTerminationBlockReason: Sendable, Equatable {
    case invalidPID
    case selfProcess
    case differentUser(targetUID: uid_t, currentUID: uid_t)
    case protectedSystemProcess(name: String)

    public func localizedMessage(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .invalidPID:
            return lang == .zhHans ? "拒绝退出无效或内核级 PID。" : "Refused to terminate invalid or kernel PID."
        case .selfProcess:
            return lang == .zhHans ? "不能在此处强制退出 MoleDesktop 自身。" : "Cannot force-quit MoleDesktop itself from process list."
        case .differentUser:
            return lang == .zhHans ? "仅允许退出当前登录用户所属进程。" : "Only processes owned by the current user may be terminated."
        case .protectedSystemProcess(let name):
            return lang == .zhHans
                ? "「\(name)」是受保护的系统核心进程，禁止强制退出。"
                : "\"\(name)\" is a protected macOS system process and cannot be terminated."
        }
    }
}

public enum ProcessTerminationResult: Sendable, Equatable {
    case terminated(pid: Int32, forced: Bool)
    case blocked(reason: ProcessTerminationBlockReason)
    case failed(errnoCode: Int32, message: String)

    public var succeeded: Bool {
        if case .terminated = self { return true }
        return false
    }
}

/// Native macOS process sampler & hardened user-space process terminator.
public final class ProcessMonitorService: @unchecked Sendable {
    public typealias SignalSender = @Sendable (Int32, Int32) -> Int32

    public static let protectedSystemProcessNames: Set<String> = [
        "kernel_task",
        "launchd",
        "windowserver",
        "loginwindow",
        "finder",
        "dock",
        "systemuiserver",
        "controlcenter",
        "notificationcenter",
        "mds",
        "mds_stores",
        "coreaudiod",
        "bluetoothd",
        "airportd",
        "usereventagent",
        "cfprefsd",
        "distnoted",
        "opendirectoryd",
        "securityd",
        "trustd",
        "tccd",
        "hidd",
        "powerd",
        "thermald",
        "watchdogd",
        "syslogd",
        "logd",
        "configd",
        "fseventsd",
        "diskarbitrationd",
        "runningboardd",
        "corebrightnessd",
        "coreduetd"
    ]

    public static let protectedBundleIdentifiers: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui"
    ]

    private let lock = NSLock()
    private var previousCPUTimeByPID: [Int32: UInt64] = [:]
    private var previousSampleUptime: TimeInterval?
    private let signalSender: SignalSender

    public init(signalSender: @escaping SignalSender = { pid, sig in Darwin.kill(pid, sig) }) {
        self.signalSender = signalSender
    }

    // MARK: - Hardened Safety Validation (Pure & Testable)

    public static func validateTermination(
        pid: Int32,
        uid: uid_t,
        processName: String,
        bundleIdentifier: String? = nil,
        currentPID: Int32 = getpid(),
        currentUID: uid_t = getuid()
    ) -> ProcessTerminationBlockReason? {
        if pid <= 1 {
            return .invalidPID
        }
        if pid == currentPID {
            return .selfProcess
        }
        if uid != currentUID {
            return .differentUser(targetUID: uid, currentUID: currentUID)
        }
        let normalizedName = processName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if protectedSystemProcessNames.contains(normalizedName) {
            return .protectedSystemProcess(name: processName)
        }
        if let bundleID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           protectedBundleIdentifiers.contains(bundleID)
        {
            return .protectedSystemProcess(name: processName)
        }
        return nil
    }

    // MARK: - Live Process Sampling

    public func sampleTopProcesses(
        limit: Int = 8,
        sortBy: ProcessSortKey = .cpu
    ) -> [LiveProcessInfo] {
        let currentPID = getpid()
        let currentUID = getuid()
        let now = ProcessInfo.processInfo.systemUptime

        // Snapshot NSRunningApplication metadata once for icon & bundle ID enrichment
        let runningAppsByPID: [Int32: (name: String?, bundleID: String?, bundlePath: String?)] = {
            var map: [Int32: (String?, String?, String?)] = [:]
            for app in NSWorkspace.shared.runningApplications {
                map[app.processIdentifier] = (app.localizedName, app.bundleIdentifier, app.bundleURL?.path)
            }
            return map
        }()

        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }
        let capacity = Int(estimatedCount) + 64
        var pids = [Int32](repeating: 0, count: capacity)
        let bytesFilled = proc_listallpids(&pids, Int32(capacity * MemoryLayout<Int32>.stride))
        guard bytesFilled > 0 else { return [] }
        let pidCount = min(capacity, Int(bytesFilled) / MemoryLayout<Int32>.stride)

        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let numer = Double(max(1, timebase.numer))
        let denom = Double(max(1, timebase.denom))

        lock.lock()
        let prevCPUMap = previousCPUTimeByPID
        let prevTime = previousSampleUptime
        lock.unlock()

        let dt = prevTime.map { now - $0 } ?? 0
        let canComputeDelta = prevTime != nil && dt > 0.05

        var nextCPUMap: [Int32: UInt64] = [:]
        nextCPUMap.reserveCapacity(pidCount)

        var collected: [LiveProcessInfo] = []
        collected.reserveCapacity(min(pidCount, 256))

        for i in 0..<pidCount {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var taskAll = proc_taskallinfo()
            let infoSize = Int32(MemoryLayout<proc_taskallinfo>.stride)
            let got = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &taskAll, infoSize)
            guard got == infoSize else { continue }

            let totalMachTime = taskAll.ptinfo.pti_total_user &+ taskAll.ptinfo.pti_total_system
            nextCPUMap[pid] = totalMachTime

            var cpuPercent: Double = 0
            if canComputeDelta, let prevTicks = prevCPUMap[pid], totalMachTime >= prevTicks {
                let deltaNanos = Double(totalMachTime - prevTicks) * numer / denom
                let deltaSeconds = deltaNanos / 1_000_000_000.0
                cpuPercent = max(0, (deltaSeconds / dt) * 100.0)
            }

            // Prefer accurate physical memory footprint (`ri_phys_footprint`), falling back to resident size.
            var memBytes = Int64(taskAll.ptinfo.pti_resident_size)
            var rusage = rusage_info_v4()
            let rusageResult = withUnsafeMutablePointer(to: &rusage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rPtr)
                }
            }
            if rusageResult == 0 && rusage.ri_phys_footprint > 0 {
                memBytes = Int64(rusage.ri_phys_footprint)
            }

            let rawName: String = withUnsafePointer(to: taskAll.pbsd.pbi_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) * 2) {
                    String(cString: $0)
                }
            }
            let rawComm: String = withUnsafePointer(to: taskAll.pbsd.pbi_comm) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN)) {
                    String(cString: $0)
                }
            }

            let appMeta = runningAppsByPID[pid]
            let displayName = [appMeta?.name, rawName, rawComm]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? "PID \(pid)"

            var pathBuf = [CChar](repeating: 0, count: 4096)
            let pathLen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            let execPath: String? = pathLen > 0 ? String(cString: pathBuf) : nil

            let uid = taskAll.pbsd.pbi_uid
            let blockReason = Self.validateTermination(
                pid: pid,
                uid: uid,
                processName: displayName,
                bundleIdentifier: appMeta?.bundleID,
                currentPID: currentPID,
                currentUID: currentUID
            )

            collected.append(
                LiveProcessInfo(
                    pid: pid,
                    uid: uid,
                    name: displayName,
                    executablePath: execPath,
                    bundleIdentifier: appMeta?.bundleID,
                    iconPath: appMeta?.bundlePath ?? Self.enclosingAppBundlePath(for: execPath),
                    cpuPercent: cpuPercent,
                    memoryBytes: memBytes,
                    isUserTerminable: blockReason == nil,
                    protectionReason: blockReason?.localizedMessage(.en)
                )
            )
        }

        lock.lock()
        previousCPUTimeByPID = nextCPUMap
        previousSampleUptime = now
        lock.unlock()

        let sorted: [LiveProcessInfo]
        switch sortBy {
        case .cpu:
            sorted = collected.sorted { lhs, rhs in
                if abs(lhs.cpuPercent - rhs.cpuPercent) > 0.05 {
                    return lhs.cpuPercent > rhs.cpuPercent
                }
                return lhs.memoryBytes > rhs.memoryBytes
            }
        case .memory:
            sorted = collected.sorted { lhs, rhs in
                if lhs.memoryBytes != rhs.memoryBytes {
                    return lhs.memoryBytes > rhs.memoryBytes
                }
                return lhs.cpuPercent > rhs.cpuPercent
            }
        }

        return Array(sorted.prefix(max(1, limit)))
    }

    // MARK: - Safe User-Space Process Termination

    public func terminateProcess(pid: Int32, force: Bool = false) -> ProcessTerminationResult {
        let currentPID = getpid()
        let currentUID = getuid()

        if pid <= 1 {
            return .blocked(reason: .invalidPID)
        }
        if pid == currentPID {
            return .blocked(reason: .selfProcess)
        }

        var bsdInfo = proc_bsdinfo()
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let got = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, bsdSize)
        guard got == bsdSize else {
            return .failed(errnoCode: ESRCH, message: "Process \(pid) is no longer running or inaccessible.")
        }

        let name: String = withUnsafePointer(to: bsdInfo.pbi_name) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) * 2) {
                let s = String(cString: $0)
                return s.isEmpty ? "PID \(pid)" : s
            }
        }

        let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        if let blocked = Self.validateTermination(
            pid: pid,
            uid: bsdInfo.pbi_uid,
            processName: name,
            bundleIdentifier: bundleID,
            currentPID: currentPID,
            currentUID: currentUID
        ) {
            return .blocked(reason: blocked)
        }

        let sig = force ? SIGKILL : SIGTERM
        if signalSender(pid, sig) == 0 {
            return .terminated(pid: pid, forced: force)
        }
        let err = errno
        let desc = String(cString: strerror(err))
        return .failed(errnoCode: err, message: desc)
    }

    private static func enclosingAppBundlePath(for executablePath: String?) -> String? {
        guard let executablePath, let range = executablePath.range(of: ".app/") else { return nil }
        return String(executablePath[..<range.upperBound].dropLast())
    }
}
