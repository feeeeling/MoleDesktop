import Foundation
import Darwin
import IOKit

// MARK: - Thermal Sensor & Fan Data Models

public enum ThermalSensorCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu = "cpu"
    case gpu = "gpu"
    case ssd = "ssd"
    case battery = "battery"
    case powerSupply = "powerSupply"
    case enclosure = "enclosure"
    case other = "other"

    public var id: String { rawValue }

    public func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .cpu: return lang == .zhHans ? "处理器 (CPU)" : "CPU"
        case .gpu: return lang == .zhHans ? "图形核心 (GPU)" : "GPU"
        case .ssd: return lang == .zhHans ? "固态硬盘 (SSD)" : "SSD / NAND"
        case .battery: return lang == .zhHans ? "电池" : "Battery"
        case .powerSupply: return lang == .zhHans ? "电源 / 供电" : "Power Delivery"
        case .enclosure: return lang == .zhHans ? "整机 / 机身" : "Enclosure / Chassis"
        case .other: return lang == .zhHans ? "其他传感器" : "Other Sensors"
        }
    }
}

public enum ThermalSensorSource: String, Codable, Sendable, Equatable {
    case iohid
    case smc
}

public struct ThermalSensorReading: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let category: ThermalSensorCategory
    public let celsius: Double
    public let source: ThermalSensorSource
    public let rawKey: String

    public init(
        id: String,
        name: String,
        category: ThermalSensorCategory,
        celsius: Double,
        source: ThermalSensorSource,
        rawKey: String
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.celsius = celsius
        self.source = source
        self.rawKey = rawKey
    }
}

public struct FanReading: Identifiable, Codable, Sendable, Equatable {
    public var id: Int { index }
    public let index: Int
    public let name: String
    public let currentRPM: Double
    public let minRPM: Double
    public let maxRPM: Double
    public let targetRPM: Double
    public let isManualMode: Bool

    public var percentOfRange: Double {
        let span = max(1.0, maxRPM - minRPM)
        return min(100.0, max(0.0, ((currentRPM - minRPM) / span) * 100.0))
    }

    public var percentOfMax: Double {
        guard maxRPM > 0 else { return 0 }
        return min(100.0, max(0.0, (currentRPM / maxRPM) * 100.0))
    }

    public init(
        index: Int,
        name: String,
        currentRPM: Double,
        minRPM: Double,
        maxRPM: Double,
        targetRPM: Double,
        isManualMode: Bool
    ) {
        self.index = index
        self.name = name
        self.currentRPM = max(0, currentRPM)
        self.minRPM = max(0, minRPM)
        self.maxRPM = max(minRPM, maxRPM)
        self.targetRPM = max(0, targetRPM)
        self.isManualMode = isManualMode
    }
}

public enum FanHardwareCapability: Sendable, Equatable {
    case controllable(fanCount: Int)
    case readOnly(fanCount: Int, reason: String)
    case fanless
    case unavailable(reason: String)

    public var fanCount: Int {
        switch self {
        case .controllable(let n), .readOnly(let n, _): return n
        case .fanless, .unavailable: return 0
        }
    }

    public var supportsControl: Bool {
        if case .controllable = self { return true }
        return false
    }

    public func localizedDescription(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .controllable(let count):
            return lang == .zhHans ? "支持调速 · \(count) 枚风扇" : "Controllable · \(count) fan\(count == 1 ? "" : "s")"
        case .readOnly(let count, let reason):
            return lang == .zhHans ? "只读监控（\(count) 枚风扇）：\(reason)" : "Read-only (\(count) fan\(count == 1 ? "" : "s")): \(reason)"
        case .fanless:
            return lang == .zhHans ? "无风扇机型（被动散热）" : "Fanless Mac (Passive Cooling)"
        case .unavailable(let reason):
            return lang == .zhHans ? "传感器暂不可用：\(reason)" : "Thermal hardware unavailable: \(reason)"
        }
    }
}

public struct ThermalAndFanSnapshot: Sendable, Equatable {
    public let sensors: [ThermalSensorReading]
    public let fans: [FanReading]
    public let capability: FanHardwareCapability
    public let peakCPUTempC: Double?
    public let avgCPUTempC: Double?
    public let peakGPUTempC: Double?
    public let peakOverallTempC: Double?
    public let ssdTempC: Double?
    public let batteryTempC: Double?
    public let systemPowerWatts: Double?
    public let osThermalPressure: String
    public let sampledAt: Date

    public init(
        sensors: [ThermalSensorReading],
        fans: [FanReading],
        capability: FanHardwareCapability,
        systemPowerWatts: Double? = nil,
        osThermalPressure: String = NativeSystemMetrics.describeOSThermalState(ProcessInfo.processInfo.thermalState),
        sampledAt: Date = Date()
    ) {
        self.sensors = sensors
        self.fans = fans
        self.capability = capability
        let cpuTemps = sensors.filter { $0.category == .cpu }.map(\.celsius)
        let gpuTemps = sensors.filter { $0.category == .gpu }.map(\.celsius)
        let ssdTemps = sensors.filter { $0.category == .ssd }.map(\.celsius)
        let battTemps = sensors.filter { $0.category == .battery }.map(\.celsius)
        self.peakCPUTempC = cpuTemps.max()
        self.avgCPUTempC = cpuTemps.isEmpty ? nil : (cpuTemps.reduce(0, +) / Double(cpuTemps.count))
        self.peakGPUTempC = gpuTemps.max()
        self.peakOverallTempC = sensors.map(\.celsius).max()
        self.ssdTempC = ssdTemps.max()
        self.batteryTempC = battTemps.max()
        self.systemPowerWatts = systemPowerWatts
        self.osThermalPressure = osThermalPressure
        self.sampledAt = sampledAt
    }

    public static var empty: ThermalAndFanSnapshot {
        ThermalAndFanSnapshot(
            sensors: [],
            fans: [],
            capability: .unavailable(reason: "Not yet sampled")
        )
    }

    /// Resolves a sensor value for curve targeting (`"cpu.max"`, `"gpu.max"`, `"soc.max"`, `"ssd.max"`, or specific `sensor.id`).
    public func temperatureForCurveSensor(_ sensorID: String) -> Double? {
        switch sensorID {
        case FanCurveRule.cpuPeakSensorID:
            return peakCPUTempC ?? peakOverallTempC
        case FanCurveRule.gpuPeakSensorID:
            return peakGPUTempC ?? peakCPUTempC ?? peakOverallTempC
        case FanCurveRule.overallPeakSensorID:
            return peakOverallTempC
        case FanCurveRule.ssdSensorID:
            return ssdTempC
        default:
            return sensors.first(where: { $0.id == sensorID })?.celsius ?? peakOverallTempC
        }
    }

    public var asThermalMetrics: ThermalMetrics {
        ThermalMetrics(
            cpuTemp: peakCPUTempC ?? peakOverallTempC,
            gpuTemp: peakGPUTempC,
            batteryTemp: batteryTempC,
            fanSpeed: fans.first?.currentRPM,
            fanCount: fans.count,
            systemPower: systemPowerWatts,
            adapterPower: nil,
            batteryPower: nil,
            thermalPressure: osThermalPressure
        )
    }
}

// MARK: - Fan Control Modes & Hysteresis Curve Algorithm

public struct FanCurvePoint: Codable, Sendable, Equatable, Hashable {
    public var temperatureC: Double
    public var speedPercent: Double

    public init(temperatureC: Double, speedPercent: Double) {
        self.temperatureC = temperatureC
        self.speedPercent = min(100, max(0, speedPercent))
    }
}

public struct FanCurveRule: Codable, Sendable, Equatable {
    public static let cpuPeakSensorID = "cpu.max"
    public static let gpuPeakSensorID = "gpu.max"
    public static let overallPeakSensorID = "soc.max"
    public static let ssdSensorID = "ssd.max"

    public var sensorID: String
    public var lowTempC: Double
    public var highTempC: Double
    public var minPercent: Double
    public var maxPercent: Double
    /// Hysteresis deadband in °C to prevent rapid fan speed oscillation ("fan hunting").
    public var hysteresisC: Double
    /// Optional sorted piecewise-linear curve points. When non-empty (`>= 2`), overrides linear `lowTempC..highTempC`.
    public var stepPoints: [FanCurvePoint]?

    public init(
        sensorID: String = FanCurveRule.cpuPeakSensorID,
        lowTempC: Double = 55,
        highTempC: Double = 88,
        minPercent: Double = 25,
        maxPercent: Double = 100,
        hysteresisC: Double = 2.5,
        stepPoints: [FanCurvePoint]? = nil
    ) {
        self.sensorID = sensorID
        self.lowTempC = lowTempC
        self.highTempC = max(lowTempC + 5.0, highTempC)
        self.minPercent = min(100, max(0, minPercent))
        self.maxPercent = min(100, max(self.minPercent, maxPercent))
        self.hysteresisC = max(0, hysteresisC)
        self.stepPoints = stepPoints
    }

    public static let balancedDefault = FanCurveRule(
        sensorID: cpuPeakSensorID,
        lowTempC: 55,
        highTempC: 88,
        minPercent: 25,
        maxPercent: 100,
        hysteresisC: 2.5
    )

    public static let aggressiveCooling = FanCurveRule(
        sensorID: cpuPeakSensorID,
        lowTempC: 48,
        highTempC: 78,
        minPercent: 40,
        maxPercent: 100,
        hysteresisC: 2.0
    )

    /// Computes ideal raw target percentage in `[0, 100]` for a given temperature without hysteresis.
    public func rawTargetPercent(for temperatureC: Double) -> Double {
        if let points = stepPoints, points.count >= 2 {
            let sorted = points.sorted { $0.temperatureC < $1.temperatureC }
            if temperatureC <= sorted[0].temperatureC {
                return sorted[0].speedPercent
            }
            if let last = sorted.last, temperatureC >= last.temperatureC {
                return last.speedPercent
            }
            for i in 0..<(sorted.count - 1) {
                let p0 = sorted[i]
                let p1 = sorted[i + 1]
                if temperatureC >= p0.temperatureC && temperatureC <= p1.temperatureC {
                    let span = max(0.001, p1.temperatureC - p0.temperatureC)
                    let t = (temperatureC - p0.temperatureC) / span
                    return min(100, max(0, p0.speedPercent + t * (p1.speedPercent - p0.speedPercent)))
                }
            }
        }

        if temperatureC <= lowTempC { return minPercent }
        if temperatureC >= highTempC { return maxPercent }
        let span = max(1.0, highTempC - lowTempC)
        let ratio = (temperatureC - lowTempC) / span
        return min(100, max(0, minPercent + ratio * (maxPercent - minPercent)))
    }

    /// Evaluates target speed percentage with hysteresis anti-oscillation:
    /// - Rising temperature always responds promptly once it exceeds `previousAppliedTempC` or produces a meaningful jump (`>= 3%`).
    /// - Falling temperature requires cooling at least `hysteresisC` below `previousAppliedTempC` before ramping down.
    public func evaluateWithHysteresis(
        currentTempC: Double,
        previousTargetPercent: Double?,
        previousAppliedTempC: Double?,
        minPercentStep: Double = 3.0
    ) -> (targetPercent: Double, shouldApply: Bool) {
        let raw = rawTargetPercent(for: currentTempC)
        guard let prevPct = previousTargetPercent, let prevTemp = previousAppliedTempC else {
            return (raw, true)
        }

        // Ramp-up: responsive to temperature rises (protect hardware promptly)
        if raw > prevPct {
            if currentTempC >= highTempC || (raw - prevPct) >= minPercentStep || (currentTempC - prevTemp) >= max(0.8, hysteresisC * 0.5) {
                return (raw, true)
            }
            return (prevPct, false)
        }

        // Ramp-down: enforce full hysteresis deadband to prevent fan hunting
        if raw < prevPct {
            if (prevTemp - currentTempC) >= hysteresisC && (prevPct - raw) >= minPercentStep {
                return (raw, true)
            }
            return (prevPct, false)
        }

        return (prevPct, false)
    }

    /// Maps a percentage `[0, 100]` into fan RPM within `[minRPM, maxRPM]` respecting safety floor.
    public func rpm(forPercent percent: Double, minRPM: Double, maxRPM: Double, allowFanStop: Bool = false) -> Double {
        let clampedPct = min(100.0, max(0.0, percent))
        let rawRPM = minRPM + (max(0, maxRPM - minRPM) * (clampedPct / 100.0))
        return SMCKeySecurityPolicy.clampTargetRPM(rawRPM, minRPM: minRPM, maxRPM: maxRPM, allowFanStop: allowFanStop)
    }
}

public enum FanControlMode: Codable, Sendable, Equatable {
    case systemAuto
    case maxSpeed
    case manual(targetsRPM: [Int: Double], synchronized: Bool)
    case customCurve(FanCurveRule)

    public var modeTag: String {
        switch self {
        case .systemAuto: return "auto"
        case .maxSpeed: return "max"
        case .manual: return "manual"
        case .customCurve: return "curve"
        }
    }

    public var isAutomatic: Bool {
        if case .systemAuto = self { return true }
        return false
    }
}

public enum SMCHelperStatus: Sendable, Equatable {
    case notInstalled
    case installed(path: String, version: String)
    case outdated(path: String, installedVersion: String, expectedVersion: String)

    public var isInstalledAndCurrent: Bool {
        if case .installed = self { return true }
        return false
    }
}

// MARK: - Strict SMC Write Key Whitelist & Safety Guardrails

public enum SMCWriteSecurityError: LocalizedError, Sendable, Equatable {
    case keyNotWhitelisted(String)
    case invalidPayloadSize(key: String, byteCount: Int)
    case fanIndexOutOfRange(Int)
    case fanlessDeviceBlocked
    case helperExecutionFailed(String)
    case authorizationCancelled

    public var errorDescription: String? {
        switch self {
        case .keyNotWhitelisted(let key):
            return "SMC write blocked: key \"\(key)\" is outside the strict fan-control whitelist."
        case .invalidPayloadSize(let key, let count):
            return "SMC write blocked: invalid payload length (\(count) bytes) for key \"\(key)\"."
        case .fanIndexOutOfRange(let idx):
            return "SMC write blocked: fan index \(idx) out of supported range 0...3."
        case .fanlessDeviceBlocked:
            return "SMC fan control blocked: this Mac has no controllable hardware fans."
        case .helperExecutionFailed(let msg):
            return "SMC fan helper failed: \(msg)"
        case .authorizationCancelled:
            return "Administrator authorization was cancelled."
        }
    }
}

public enum SMCKeySecurityPolicy {
    /// Strict whitelist of ONLY fan mode and target RPM keys across Intel (`FS! `) and Apple Silicon (`F0Md`..`F3Md`, `F0md`..`F3md`, `F0Tg`..`F3Tg`).
    /// Every other SMC key (power, battery charging, thermal limits, LEDs, etc.) is unconditionally rejected.
    public static let writableFanKeyWhitelist: Set<String> = [
        "FS! ",
        "F0Md", "F1Md", "F2Md", "F3Md",
        "F0md", "F1md", "F2md", "F3md",
        "F0Tg", "F1Tg", "F2Tg", "F3Tg"
    ]

    public static func isWritableFanKey(_ key: String) -> Bool {
        key.utf8.count == 4 && writableFanKeyWhitelist.contains(key)
    }

    public static func validateWrite(key: String, payloadBytes: [UInt8]) throws {
        guard isWritableFanKey(key) else {
            throw SMCWriteSecurityError.keyNotWhitelisted(key)
        }
        guard !payloadBytes.isEmpty && payloadBytes.count <= 4 else {
            throw SMCWriteSecurityError.invalidPayloadSize(key: key, byteCount: payloadBytes.count)
        }
        if key == "FS! " && payloadBytes.count != 2 {
            throw SMCWriteSecurityError.invalidPayloadSize(key: key, byteCount: payloadBytes.count)
        }
        if (key.hasSuffix("Md") || key.hasSuffix("md")) && payloadBytes.count != 1 {
            throw SMCWriteSecurityError.invalidPayloadSize(key: key, byteCount: payloadBytes.count)
        }
        if key.hasSuffix("Tg") && payloadBytes.count != 2 && payloadBytes.count != 4 {
            throw SMCWriteSecurityError.invalidPayloadSize(key: key, byteCount: payloadBytes.count)
        }
    }

    /// Clamps requested RPM to `[minSafeRPM, maxRPM]`.
    /// `0 RPM` is ONLY permitted when `allowFanStop == true` (explicit user confirmation with warning).
    public static func clampTargetRPM(
        _ requestedRPM: Double,
        minRPM: Double,
        maxRPM: Double,
        allowFanStop: Bool = false
    ) -> Double {
        let safeMax = max(1000.0, maxRPM)
        let safeFloor = max(0.0, min(minRPM, safeMax))
        guard requestedRPM.isFinite else { return safeFloor }

        if allowFanStop && requestedRPM <= 0.5 {
            return 0.0
        }
        let effectiveFloor = safeFloor > 0 ? safeFloor : min(1000.0, safeMax)
        return min(safeMax, max(effectiveFloor, requestedRPM))
    }
}

// MARK: - Native Read-Only AppleSMC Client (Exact 80-Byte C Layout)

public struct SMCKeyValue: Sendable, Equatable {
    public let key: String
    public let dataType: String
    public let dataSize: UInt32
    public let attributes: UInt8
    public let bytes: [UInt8]

    public var asDouble: Double? {
        Self.decodeNumeric(dataType: dataType, bytes: bytes)
    }

    public static func decodeNumeric(dataType: String, bytes: [UInt8]) -> Double? {
        switch dataType {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let val: Float = bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            return val.isFinite ? Double(val) : nil
        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(raw) / 4.0
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0
        case "fp88":
            guard bytes.count >= 2 else { return nil }
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(raw) / 256.0
        case "ui8 ":
            guard bytes.count >= 1 else { return nil }
            return Double(bytes[0])
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(raw)
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            let raw = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
            return Double(raw)
        case "si16":
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw)
        default:
            return nil
        }
    }

    public static func encodeRPM(_ rpm: Double, dataType: String) -> [UInt8]? {
        let clamped = max(0, rpm)
        switch dataType {
        case "flt ":
            var f = Float(clamped)
            return withUnsafeBytes(of: &f) { Array($0) }
        case "fpe2":
            let scaled = UInt16(min(Double(UInt16.max), (clamped * 4.0).rounded()))
            return [UInt8((scaled >> 8) & 0xFF), UInt8(scaled & 0xFF)]
        default:
            return nil
        }
    }
}

public final class AppleSMCReader: @unchecked Sendable {
    private static let smcParamByteCount = 80
    private static let selectorHandleYPCEvent: UInt32 = 2
    private static let cmdReadKey: UInt8 = 5
    private static let cmdGetKeyInfo: UInt8 = 9

    private let lock = NSLock()
    private var connection: io_connect_t = 0
    private var isOpen = false

    public init() {}

    deinit {
        close()
    }

    @discardableResult
    public func openIfNeeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isOpen && connection != 0 { return true }

        guard let matching = IOServiceMatching("AppleSMC") else { return false }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        var conn: io_connect_t = 0
        let kr = IOServiceOpen(service, mach_task_self_, 0, &conn)
        guard kr == kIOReturnSuccess, conn != 0 else { return false }

        connection = conn
        isOpen = true
        return true
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if isOpen && connection != 0 {
            IOServiceClose(connection)
        }
        connection = 0
        isOpen = false
    }

    public func readKey(_ key: String) -> SMCKeyValue? {
        guard key.utf8.count == 4 else { return nil }
        guard openIfNeeded() else { return nil }

        lock.lock()
        defer { lock.unlock() }
        guard isOpen && connection != 0 else { return nil }

        let fourCC = Self.fourCC(key)
        var input = [UInt8](repeating: 0, count: Self.smcParamByteCount)
        var output = [UInt8](repeating: 0, count: Self.smcParamByteCount)

        input.withUnsafeMutableBytes { $0.storeBytes(of: fourCC, toByteOffset: 0, as: UInt32.self) }
        input[42] = Self.cmdGetKeyInfo

        var outSize = Self.smcParamByteCount
        let krInfo = IOConnectCallStructMethod(
            connection,
            Self.selectorHandleYPCEvent,
            &input,
            Self.smcParamByteCount,
            &output,
            &outSize
        )
        guard krInfo == kIOReturnSuccess, output[40] == 0 else { return nil }

        let dataSize = output.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 28, as: UInt32.self) }
        let dataTypeInt = output.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 32, as: UInt32.self) }
        let attrs = output[36]
        guard dataSize > 0 && dataSize <= 32 else { return nil }

        input.withUnsafeMutableBytes { $0.storeBytes(of: dataSize, toByteOffset: 28, as: UInt32.self) }
        input[42] = Self.cmdReadKey

        var readOut = [UInt8](repeating: 0, count: Self.smcParamByteCount)
        outSize = Self.smcParamByteCount
        let krRead = IOConnectCallStructMethod(
            connection,
            Self.selectorHandleYPCEvent,
            &input,
            Self.smcParamByteCount,
            &readOut,
            &outSize
        )
        guard krRead == kIOReturnSuccess, readOut[40] == 0 else { return nil }

        let rawBytes = Array(readOut[48..<(48 + Int(dataSize))])
        return SMCKeyValue(
            key: key,
            dataType: Self.fourCCString(dataTypeInt),
            dataSize: dataSize,
            attributes: attrs,
            bytes: rawBytes
        )
    }

    public static func fourCC(_ key: String) -> UInt32 {
        var value: UInt32 = 0
        for byte in key.utf8.prefix(4) {
            value = (value << 8) | UInt32(byte)
        }
        return value
    }

    public static func fourCCString(_ value: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? "????"
    }
}

// MARK: - Safe Dynamically Resolved IOHID Thermal Sensor Reader

public final class IOHIDThermalReader: @unchecked Sendable {
    private typealias CreateFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (UnsafeMutableRawPointer, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (UnsafeMutableRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias GetFloatValueFn = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Double

    private struct Symbols {
        let create: CreateFn
        let setMatching: SetMatchingFn
        let copyServices: CopyServicesFn
        let copyProperty: CopyPropertyFn
        let copyEvent: CopyEventFn
        let getFloatValue: GetFloatValueFn
    }

    private static let resolvedSymbols: Symbols? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return nil
        }
        guard let sCreate = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let sMatch = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let sCopy = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let sProp = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let sEvt = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let sFloat = dlsym(handle, "IOHIDEventGetFloatValue")
        else {
            return nil
        }
        return Symbols(
            create: unsafeBitCast(sCreate, to: CreateFn.self),
            setMatching: unsafeBitCast(sMatch, to: SetMatchingFn.self),
            copyServices: unsafeBitCast(sCopy, to: CopyServicesFn.self),
            copyProperty: unsafeBitCast(sProp, to: CopyPropertyFn.self),
            copyEvent: unsafeBitCast(sEvt, to: CopyEventFn.self),
            getFloatValue: unsafeBitCast(sFloat, to: GetFloatValueFn.self)
        )
    }()

    public init() {}

    public func readSensors() -> [ThermalSensorReading] {
        guard let sym = Self.resolvedSymbols else { return [] }
        return autoreleasepool {
            guard let client = sym.create(kCFAllocatorDefault) else { return [] }
            defer { Unmanaged<AnyObject>.fromOpaque(client).release() }

            let matching: CFDictionary = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary
            sym.setMatching(client, matching)

            // Both CopyServices and CopyProperty follow the CoreFoundation Create/Copy (+1) ownership rule.
            // Taking retained values prevents leaking CFArray, IOHIDServiceClient, and CFString objects on every poll.
            guard let servicesCF = sym.copyServices(client)?.takeRetainedValue() else {
                return []
            }
            let services = servicesCF as [AnyObject]
            guard !services.isEmpty else {
                return []
            }

            // Group duplicate product names safely with stable indices
            var seenCountByName: [String: Int] = [:]
            var readings: [ThermalSensorReading] = []
            readings.reserveCapacity(services.count)

            for item in services {
                let servicePtr = Unmanaged.passUnretained(item).toOpaque()
                guard let rawProductRef = sym.copyProperty(servicePtr, "Product" as CFString)?.takeRetainedValue(),
                      let rawProduct = rawProductRef as? String
                else {
                    continue
                }
                let product = rawProduct.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !product.isEmpty else { continue }

                // Event type 15 = kIOHIDEventTypeTemperature, field 15 << 16 = kIOHIDEventFieldTemperatureLevel
                guard let eventPtr = sym.copyEvent(servicePtr, 15, 0, 0) else { continue }
                let tempC = sym.getFloatValue(eventPtr, UInt32(15 << 16))
                Unmanaged<AnyObject>.fromOpaque(eventPtr).release()

                guard tempC.isFinite && tempC > 1.0 && tempC < 140.0 else { continue }

                let occurrence = seenCountByName[product, default: 0]
                seenCountByName[product] = occurrence + 1
                let uniqueID = occurrence == 0 ? "hid.\(product)" : "hid.\(product)#\(occurrence)"
                let category = Self.classifySensorName(product)
                let displayName = occurrence == 0 ? product : "\(product) (\(occurrence + 1))"

                readings.append(
                    ThermalSensorReading(
                        id: uniqueID,
                        name: displayName,
                        category: category,
                        celsius: tempC,
                        source: .iohid,
                        rawKey: product
                    )
                )
            }

            return readings.sorted { lhs, rhs in
                if lhs.category != rhs.category {
                    return lhs.category.rawValue < rhs.category.rawValue
                }
                return lhs.celsius > rhs.celsius
            }
        }
    }

    public static func classifySensorName(_ name: String) -> ThermalSensorCategory {
        let lower = name.lowercased()
        if lower.contains("nand") || lower.contains("ssd") || lower.contains("nvme") {
            return .ssd
        }
        if lower.contains("gas gauge") || lower.contains("battery") || lower.contains("batt") {
            return .battery
        }
        if lower.contains("gpu") || lower.contains("pmu2 tdie") || lower.contains("agx") {
            return .gpu
        }
        if lower.contains("tdie") || lower.contains("cpu") || lower.contains("eacc") || lower.contains("pacc") || lower.contains("soc mtr") {
            return .cpu
        }
        if lower.contains("charger") || lower.contains("power") || lower.contains("vbus") || lower.contains("dc in") || lower.contains("pmu tdev") || lower.contains("pmu2 tdev") {
            return .powerSupply
        }
        if lower.contains("airflow") || lower.contains("enclosure") || lower.contains("skin") || lower.contains("palm") || lower.contains("ambient") {
            return .enclosure
        }
        return .other
    }
}

// MARK: - Lightweight Local SMC Fan Helper Manager & Dual-Path Write Bridge

public final class SMCFanHelperManager: @unchecked Sendable {
    public static let helperVersion = "1.2.0"
    public static let bundledHelperResourceName = "mole-smc-helper"
    public static let installDirectory = "/Library/PrivilegedHelperTools"
    public static let installedHelperPath = "/Library/PrivilegedHelperTools/fit.mole.MoleDesktop.smc-helper"
    public static let sudoersRulePath = "/etc/sudoers.d/moledesktop-smc-helper"
    public static let onDemandHelperPath: String = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("MoleDesktop/mole-smc-helper-ondemand").path
    }()

    public init() {}

    public func helperStatus() -> SMCHelperStatus {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: Self.installedHelperPath),
              fm.fileExists(atPath: Self.sudoersRulePath)
        else {
            return .notInstalled
        }
        let ver = queryHelperVersion(at: Self.installedHelperPath) ?? "unknown"
        if ver == Self.helperVersion {
            return .installed(path: Self.installedHelperPath, version: ver)
        }
        return .outdated(path: Self.installedHelperPath, installedVersion: ver, expectedVersion: Self.helperVersion)
    }

    /// Resolves a precompiled bundled SMC helper inside `.app/Contents/Resources/` whose `--version`
    /// matches `Self.helperVersion`, avoiding any requirement for Xcode Command Line Tools on end-user Macs.
    public func bundledHelperBinaryPath(resourceURL: URL? = Bundle.main.resourceURL) -> String? {
        guard let resourceURL else { return nil }
        let fm = FileManager.default
        let candidates = [
            resourceURL.appendingPathComponent(Self.bundledHelperResourceName).path,
            resourceURL.appendingPathComponent("fit.mole.MoleDesktop.smc-helper").path
        ]
        for path in candidates {
            if fm.isExecutableFile(atPath: path),
               queryHelperVersion(at: path) == Self.helperVersion
            {
                return path
            }
        }
        return nil
    }

    /// Builds the atomic privileged installation shell script:
    /// - Installs the helper into Apple's standard space-free `/Library/PrivilegedHelperTools/fit.mole.MoleDesktop.smc-helper` (`root:wheel 0755`)
    /// - Stages the sudoers rule into a `mktemp` file (`root:wheel 0440`), verifies syntax with `visudo -cf`,
    ///   and ONLY then atomically moves it into `/etc/sudoers.d/moledesktop-smc-helper` (zero broken-sudoers residue on failure).
    public static func buildInstallScript(sourceHelperPath: String, username: String) throws -> String {
        guard username.range(of: #"^[a-zA-Z0-9._-]+$"#, options: .regularExpression) != nil else {
            throw SMCWriteSecurityError.helperExecutionFailed("Invalid local username.")
        }
        guard installedHelperPath.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              sudoersRulePath.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else {
            throw SMCWriteSecurityError.helperExecutionFailed("Helper or sudoers path must not contain whitespace.")
        }

        let escapedSource = shellSingleQuoted(sourceHelperPath)
        let sudoersLine = "\(username) ALL=(root) NOPASSWD: \(installedHelperPath)"
        return """
        set -eu
        /bin/mkdir -p '\(installDirectory)' '/etc/sudoers.d'
        tmp_helper="$(/usr/bin/mktemp '\(installDirectory)/.fit.mole.MoleDesktop.smc-helper.XXXXXX')"
        tmp_sudoers="$(/usr/bin/mktemp /tmp/moledesktop-sudoers.XXXXXX)"
        cleanup() {
            /bin/rm -f "$tmp_helper" "$tmp_sudoers"
        }
        trap cleanup EXIT
        /bin/cp \(escapedSource) "$tmp_helper"
        /usr/sbin/chown root:wheel "$tmp_helper"
        /bin/chmod 755 "$tmp_helper"
        /bin/mv -f "$tmp_helper" '\(installedHelperPath)'
        printf '%s\\n' '\(sudoersLine)' > "$tmp_sudoers"
        /usr/sbin/chown root:wheel "$tmp_sudoers"
        /bin/chmod 440 "$tmp_sudoers"
        /usr/sbin/visudo -cf "$tmp_sudoers"
        /bin/mv -f "$tmp_sudoers" '\(sudoersRulePath)'
        """
    }

    /// Installs the strictly-whitelisted SMC fan helper (preferring precompiled app-bundle binary,
    /// falling back to `/usr/bin/clang` compilation) into `/Library/PrivilegedHelperTools/fit.mole.MoleDesktop.smc-helper`
    /// with an atomically `visudo -cf`-validated `/etc/sudoers.d/moledesktop-smc-helper` rule.
    public func installHelper() async throws {
        let sourceBinaryPath: String
        let shouldDeleteTempBinary: Bool

        if let bundled = bundledHelperBinaryPath() {
            sourceBinaryPath = bundled
            shouldDeleteTempBinary = false
        } else {
            sourceBinaryPath = try compileWhitelistedHelperBinary()
            shouldDeleteTempBinary = true
        }
        defer {
            if shouldDeleteTempBinary {
                try? FileManager.default.removeItem(atPath: sourceBinaryPath)
            }
        }

        let script = try Self.buildInstallScript(sourceHelperPath: sourceBinaryPath, username: NSUserName())
        try await runPrivilegedShellScript(script)
    }

    /// Cleanly uninstalls both the helper binary and the scoped sudoers rule.
    public func uninstallHelper() async throws {
        let script = """
        set -eu
        /bin/rm -f '\(Self.installedHelperPath)' '\(Self.sudoersRulePath)'
        """
        try await runPrivilegedShellScript(script)
    }

    /// Executes a strictly whitelisted fan command via either the installed passwordless helper
    /// or on-demand `osascript` administrator authorization.
    public func executeFanCommand(arguments: [String]) async throws {
        try validateHelperArguments(arguments)

        if helperStatus().isInstalledAndCurrent {
            try await runProcess(executable: "/usr/bin/sudo", arguments: ["-n", Self.installedHelperPath] + arguments)
            return
        }

        // Fallback Path 1: On-demand administrator prompt using bundled helper (or compiled fallback)
        let helperBin = try ensureOnDemandHelperBinary()
        let escapedArgs = arguments.map { Self.shellSingleQuoted($0) }.joined(separator: " ")
        let command = "\(Self.shellSingleQuoted(helperBin)) \(escapedArgs)"
        try await runPrivilegedShellScript(command)
    }

    /// Best-effort synchronous restoration to system auto fan control (used in `applicationWillTerminate`).
    /// Uses the installed passwordless helper when present; never blocks shutdown with a password prompt.
    public func restoreSystemAutoSynchronouslyIfHelperInstalled() {
        guard helperStatus().isInstalledAndCurrent else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        proc.arguments = ["-n", Self.installedHelperPath, "--auto"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    public func validateHelperArguments(_ arguments: [String]) throws {
        guard let cmd = arguments.first else {
            throw SMCWriteSecurityError.helperExecutionFailed("Empty helper arguments.")
        }
        switch cmd {
        case "--auto":
            guard arguments.count == 1 else {
                throw SMCWriteSecurityError.helperExecutionFailed("Unexpected extra arguments for --auto.")
            }
        case "--set":
            guard arguments.count == 3,
                  let fanIdx = Int(arguments[1]), (0...3).contains(fanIdx),
                  let rpm = Double(arguments[2]), rpm.isFinite && rpm >= 0 && rpm <= 12000
            else {
                throw SMCWriteSecurityError.helperExecutionFailed("Invalid --set arguments: \(arguments)")
            }
        case "--set-batch":
            // Format: --set-batch <idx>:<rpm> [<idx>:<rpm> ...]
            guard arguments.count >= 2 && arguments.count <= 5 else {
                throw SMCWriteSecurityError.helperExecutionFailed("Invalid --set-batch count.")
            }
            for pair in arguments.dropFirst() {
                let parts = pair.split(separator: ":")
                guard parts.count == 2,
                      let fanIdx = Int(parts[0]), (0...3).contains(fanIdx),
                      let rpm = Double(parts[1]), rpm.isFinite && rpm >= 0 && rpm <= 12000
                else {
                    throw SMCWriteSecurityError.helperExecutionFailed("Invalid fan pair: \(pair)")
                }
            }
        default:
            throw SMCWriteSecurityError.helperExecutionFailed("Disallowed helper command: \(cmd)")
        }
    }

    private func ensureOnDemandHelperBinary() throws -> String {
        if let bundled = bundledHelperBinaryPath() {
            return bundled
        }
        let path = Self.onDemandHelperPath
        if FileManager.default.isExecutableFile(atPath: path),
           queryHelperVersion(at: path) == Self.helperVersion
        {
            return path
        }
        let dir = path.deletingLastPathComponentNS
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let built = try compileWhitelistedHelperBinary()
        if FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.removeItem(atPath: path)
        }
        try FileManager.default.moveItem(atPath: built, toPath: path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    private static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func queryHelperVersion(at path: String) -> String? {
        let proc = Process()
        let outPipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = ["--version"]
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    private func compileWhitelistedHelperBinary() throws -> String {
        let tmpDir = NSTemporaryDirectory()
        let srcPath = (tmpDir as NSString).appendingPathComponent("mole_smc_helper_\(UUID().uuidString).c")
        let outPath = (tmpDir as NSString).appendingPathComponent("mole_smc_helper_\(UUID().uuidString)")
        try Self.whitelistedHelperCSource.write(toFile: srcPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: srcPath) }

        let clang = Process()
        let errPipe = Pipe()
        clang.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
        clang.arguments = ["-O2", "-Wall", "-framework", "IOKit", "-framework", "CoreFoundation", srcPath, "-o", outPath]
        clang.standardOutput = Pipe()
        clang.standardError = errPipe
        try clang.run()
        clang.waitUntilExit()
        guard clang.terminationStatus == 0 else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "clang failed"
            throw SMCWriteSecurityError.helperExecutionFailed("Failed to build SMC helper: \(errText)")
        }
        return outPath
    }

    private func runProcess(executable: String, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                let errPipe = Pipe()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.standardOutput = Pipe()
                proc.standardError = errPipe
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Exit code \(proc.terminationStatus)"
                        cont.resume(throwing: SMCWriteSecurityError.helperExecutionFailed(msg))
                    }
                } catch {
                    cont.resume(throwing: SMCWriteSecurityError.helperExecutionFailed(error.localizedDescription))
                }
            }
        }
    }

    /// Passes the shell script safely via `osascript` `argv` (zero AppleScript string-escaping edge cases).
    private func runPrivilegedShellScript(_ shellScript: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                let errPipe = Pipe()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = [
                    "-e", "on run argv",
                    "-e", "do shell script (item 1 of argv) with administrator privileges",
                    "-e", "end run",
                    "--",
                    shellScript
                ]
                proc.standardOutput = Pipe()
                proc.standardError = errPipe
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if msg.contains("-128") || msg.lowercased().contains("user canceled") {
                            cont.resume(throwing: SMCWriteSecurityError.authorizationCancelled)
                        } else {
                            cont.resume(throwing: SMCWriteSecurityError.helperExecutionFailed(msg.isEmpty ? "osascript exit \(proc.terminationStatus)" : msg))
                        }
                    }
                } catch {
                    cont.resume(throwing: SMCWriteSecurityError.helperExecutionFailed(error.localizedDescription))
                }
            }
        }
    }

    /// Minimal, auditable C helper source that enforces the EXACT fan-key whitelist in C
    /// (`FS! `, `F0Md`..`F3Md`, `F0md`..`F3md`, `F0Tg`..`F3Tg`) and refuses any non-fan key.
    static let whitelistedHelperCSource: String = #"""
    #include <stdio.h>
    #include <stdlib.h>
    #include <stdint.h>
    #include <string.h>
    #include <math.h>
    #include <IOKit/IOKitLib.h>

    #define HELPER_VERSION "1.2.0"
    #define KERNEL_INDEX_SMC 2
    #define SMC_CMD_READ_BYTES 5
    #define SMC_CMD_WRITE_BYTES 6
    #define SMC_CMD_READ_KEYINFO 9

    typedef struct {
        uint8_t major, minor, build, reserved;
        uint16_t release;
    } SMCKeyData_vers_t;

    typedef struct {
        uint16_t version, length;
        uint32_t cpuPLimit, gpuPLimit, memPLimit;
    } SMCKeyData_pLimitData_t;

    typedef struct {
        uint32_t dataSize;
        uint32_t dataType;
        uint8_t dataAttributes;
    } SMCKeyData_keyInfo_t;

    typedef struct {
        uint32_t key;
        SMCKeyData_vers_t vers;
        SMCKeyData_pLimitData_t pLimitData;
        SMCKeyData_keyInfo_t keyInfo;
        uint8_t result;
        uint8_t status;
        uint8_t data8;
        uint32_t data32;
        uint8_t bytes[32];
    } SMCKeyData_t;

    static uint32_t strToFourCC(const char *s) {
        return ((uint32_t)(uint8_t)s[0] << 24) |
               ((uint32_t)(uint8_t)s[1] << 16) |
               ((uint32_t)(uint8_t)s[2] << 8)  |
               ((uint32_t)(uint8_t)s[3]);
    }

    static int isWhitelistedFanKey(const char *key) {
        static const char *allowed[] = {
            "FS! ",
            "F0Md", "F1Md", "F2Md", "F3Md",
            "F0md", "F1md", "F2md", "F3md",
            "F0Tg", "F1Tg", "F2Tg", "F3Tg"
        };
        for (size_t i = 0; i < sizeof(allowed) / sizeof(allowed[0]); i++) {
            if (strcmp(key, allowed[i]) == 0) return 1;
        }
        return 0;
    }

    static int smcCall(io_connect_t conn, SMCKeyData_t *in, SMCKeyData_t *out) {
        size_t sz = sizeof(SMCKeyData_t);
        kern_return_t kr = IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, in, sz, out, &sz);
        return (kr == kIOReturnSuccess && out->result == 0) ? 0 : -1;
    }

    static int smcGetKeyInfo(io_connect_t conn, const char *key, SMCKeyData_keyInfo_t *info) {
        SMCKeyData_t in, out;
        memset(&in, 0, sizeof(in));
        memset(&out, 0, sizeof(out));
        in.key = strToFourCC(key);
        in.data8 = SMC_CMD_READ_KEYINFO;
        if (smcCall(conn, &in, &out) != 0) return -1;
        *info = out.keyInfo;
        return info->dataSize > 0 ? 0 : -1;
    }

    static int smcReadKey(io_connect_t conn, const char *key, SMCKeyData_keyInfo_t *infoOut, uint8_t bytesOut[32]) {
        SMCKeyData_keyInfo_t info;
        if (smcGetKeyInfo(conn, key, &info) != 0) return -1;
        SMCKeyData_t in, out;
        memset(&in, 0, sizeof(in));
        memset(&out, 0, sizeof(out));
        in.key = strToFourCC(key);
        in.keyInfo.dataSize = info.dataSize;
        in.data8 = SMC_CMD_READ_BYTES;
        if (smcCall(conn, &in, &out) != 0) return -1;
        if (infoOut) *infoOut = info;
        memcpy(bytesOut, out.bytes, 32);
        return 0;
    }

    static int smcWriteWhitelistedKey(io_connect_t conn, const char *key, const uint8_t *payload, uint32_t len) {
        if (!isWhitelistedFanKey(key)) return -2;
        SMCKeyData_keyInfo_t info;
        if (smcGetKeyInfo(conn, key, &info) != 0) return -1;
        if (info.dataSize != len) return -3;
        SMCKeyData_t in, out;
        memset(&in, 0, sizeof(in));
        memset(&out, 0, sizeof(out));
        in.key = strToFourCC(key);
        in.keyInfo.dataSize = info.dataSize;
        in.data8 = SMC_CMD_WRITE_BYTES;
        memcpy(in.bytes, payload, len);
        return smcCall(conn, &in, &out);
    }

    static int setFanMode(io_connect_t conn, int fanIdx, uint8_t manual) {
        char kUpper[5], kLower[5];
        snprintf(kUpper, sizeof(kUpper), "F%dMd", fanIdx);
        snprintf(kLower, sizeof(kLower), "F%dmd", fanIdx);
        SMCKeyData_keyInfo_t info;
        if (smcGetKeyInfo(conn, kUpper, &info) == 0) {
            return smcWriteWhitelistedKey(conn, kUpper, &manual, 1);
        }
        if (smcGetKeyInfo(conn, kLower, &info) == 0) {
            return smcWriteWhitelistedKey(conn, kLower, &manual, 1);
        }
        if (smcGetKeyInfo(conn, "FS! ", &info) == 0 && info.dataSize == 2) {
            uint8_t cur[32];
            if (smcReadKey(conn, "FS! ", NULL, cur) == 0) {
                uint16_t mask = ((uint16_t)cur[0] << 8) | (uint16_t)cur[1];
                if (manual) mask |= (1u << fanIdx); else mask &= ~(1u << fanIdx);
                uint8_t out[2] = { (uint8_t)(mask >> 8), (uint8_t)(mask & 0xFF) };
                return smcWriteWhitelistedKey(conn, "FS! ", out, 2);
            }
        }
        return -1;
    }

    static int setFanRPM(io_connect_t conn, int fanIdx, double rpm) {
        if (fanIdx < 0 || fanIdx > 3 || !isfinite(rpm) || rpm < 0 || rpm > 12000) return -2;
        if (setFanMode(conn, fanIdx, 1) != 0) return -1;
        char kTg[5];
        snprintf(kTg, sizeof(kTg), "F%dTg", fanIdx);
        SMCKeyData_keyInfo_t info;
        if (smcGetKeyInfo(conn, kTg, &info) != 0) return -1;
        if (info.dataType == strToFourCC("flt ") && info.dataSize == 4) {
            float f = (float)rpm;
            uint8_t buf[4];
            memcpy(buf, &f, 4);
            return smcWriteWhitelistedKey(conn, kTg, buf, 4);
        }
        if (info.dataType == strToFourCC("fpe2") && info.dataSize == 2) {
            uint16_t v = (uint16_t)llround(rpm * 4.0);
            uint8_t buf[2] = { (uint8_t)(v >> 8), (uint8_t)(v & 0xFF) };
            return smcWriteWhitelistedKey(conn, kTg, buf, 2);
        }
        return -3;
    }

    int main(int argc, char **argv) {
        if (argc >= 2 && strcmp(argv[1], "--version") == 0) {
            printf("%s\n", HELPER_VERSION);
            return 0;
        }
        io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
        if (!svc) { fprintf(stderr, "AppleSMC not found\n"); return 1; }
        io_connect_t conn = 0;
        kern_return_t kr = IOServiceOpen(svc, mach_task_self_, 0, &conn);
        IOObjectRelease(svc);
        if (kr != kIOReturnSuccess) { fprintf(stderr, "IOServiceOpen failed\n"); return 1; }

        int fanCount = 0;
        uint8_t fnumBytes[32];
        if (smcReadKey(conn, "FNum", NULL, fnumBytes) == 0) fanCount = (int)fnumBytes[0];
        if (fanCount > 4) fanCount = 4;

        int rc = 0;
        if (argc == 2 && strcmp(argv[1], "--auto") == 0) {
            SMCKeyData_keyInfo_t fsInfo;
            if (smcGetKeyInfo(conn, "FS! ", &fsInfo) == 0 && fsInfo.dataSize == 2) {
                uint8_t zero[2] = {0, 0};
                smcWriteWhitelistedKey(conn, "FS! ", zero, 2);
            }
            for (int i = 0; i < fanCount; i++) {
                if (setFanMode(conn, i, 0) != 0) rc = 2;
            }
        } else if (argc == 4 && strcmp(argv[1], "--set") == 0) {
            int idx = atoi(argv[2]);
            double rpm = atof(argv[3]);
            if (idx >= fanCount || setFanRPM(conn, idx, rpm) != 0) rc = 3;
        } else if (argc >= 3 && strcmp(argv[1], "--set-batch") == 0) {
            for (int a = 2; a < argc; a++) {
                int idx = -1; double rpm = 0;
                if (sscanf(argv[a], "%d:%lf", &idx, &rpm) != 2 || idx < 0 || idx >= fanCount || setFanRPM(conn, idx, rpm) != 0) {
                    rc = 4;
                }
            }
        } else {
            fprintf(stderr, "Usage: mole-smc-helper --version | --auto | --set <idx> <rpm> | --set-batch <idx>:<rpm>...\n");
            rc = 64;
        }
        IOServiceClose(conn);
        return rc;
    }
    """#
}

private extension String {
    var deletingLastPathComponentNS: String {
        (self as NSString).deletingLastPathComponent
    }
}

// MARK: - Unified Thermal & Fan Hardware Service

public final class ThermalAndFanService: @unchecked Sendable {
    private let smcReader: AppleSMCReader
    private let hidReader: IOHIDThermalReader
    public let helperManager: SMCFanHelperManager

    private static let smcFallbackTempKeys: [(key: String, name: String, category: ThermalSensorCategory)] = [
        ("TC0P", "CPU Proximity", .cpu),
        ("TC0D", "CPU Die", .cpu),
        ("Tp01", "CPU Performance Core 1", .cpu),
        ("Tp05", "CPU Performance Core 2", .cpu),
        ("Tp09", "CPU Performance Core 3", .cpu),
        ("Tp0D", "CPU Performance Core 4", .cpu),
        ("Te05", "CPU Efficiency Core", .cpu),
        ("Tg05", "GPU Cluster 1", .gpu),
        ("Tg0D", "GPU Cluster 2", .gpu),
        ("TG0P", "GPU Proximity", .gpu),
        ("TH0a", "SSD NAND A", .ssd),
        ("TH0b", "SSD NAND B", .ssd),
        ("TB0T", "Battery Thermal", .battery),
        ("Ts0P", "Palm Rest / Enclosure", .enclosure)
    ]

    public init(
        smcReader: AppleSMCReader = AppleSMCReader(),
        hidReader: IOHIDThermalReader = IOHIDThermalReader(),
        helperManager: SMCFanHelperManager = SMCFanHelperManager()
    ) {
        self.smcReader = smcReader
        self.hidReader = hidReader
        self.helperManager = helperManager
    }

    /// Zero-privilege read-only sampling of multi-channel temperature sensors and hardware fans.
    /// Never triggers authorization dialogs and never crashes on fanless or restricted Macs.
    public func sampleReadOnly() -> ThermalAndFanSnapshot {
        var sensors = hidReader.readSensors()
        let smcAvailable = smcReader.openIfNeeded()

        var fans: [FanReading] = []
        var capability: FanHardwareCapability = .unavailable(reason: "AppleSMC unavailable")
        var systemPowerWatts: Double? = nil

        if smcAvailable {
            if let pstr = smcReader.readKey("PSTR")?.asDouble, pstr > 0 && pstr < 500 {
                systemPowerWatts = pstr
            }

            // Append SMC temperature keys if IOHID missed key domains (or on Intel Macs)
            let hasHIDCPU = sensors.contains { $0.category == .cpu }
            let hasHIDGPU = sensors.contains { $0.category == .gpu }
            let hasHIDSSD = sensors.contains { $0.category == .ssd }
            for entry in Self.smcFallbackTempKeys {
                if entry.category == .cpu && hasHIDCPU { continue }
                if entry.category == .gpu && hasHIDGPU { continue }
                if entry.category == .ssd && hasHIDSSD { continue }
                if let val = smcReader.readKey(entry.key)?.asDouble, val > 1.0 && val < 130.0 {
                    sensors.append(
                        ThermalSensorReading(
                            id: "smc.\(entry.key)",
                            name: entry.name,
                            category: entry.category,
                            celsius: val,
                            source: .smc,
                            rawKey: entry.key
                        )
                    )
                }
            }

            let fanCount = Int(smcReader.readKey("FNum")?.asDouble ?? 0)
            if fanCount <= 0 {
                capability = .fanless
            } else {
                let fsBitmask = UInt16(smcReader.readKey("FS! ")?.asDouble ?? 0)
                var hasWritableModeKey = false

                for i in 0..<min(fanCount, 4) {
                    let actual = smcReader.readKey("F\(i)Ac")?.asDouble ?? 0
                    let minR = smcReader.readKey("F\(i)Mn")?.asDouble ?? 1000
                    let maxR = smcReader.readKey("F\(i)Mx")?.asDouble ?? 5000
                    let target = smcReader.readKey("F\(i)Tg")?.asDouble ?? actual

                    let mdUpper = smcReader.readKey("F\(i)Md")
                    let mdLower = smcReader.readKey("F\(i)md")
                    let modeKey = mdUpper ?? mdLower
                    if modeKey != nil || smcReader.readKey("FS! ") != nil {
                        hasWritableModeKey = true
                    }

                    let isManual: Bool
                    if let mk = modeKey, let v = mk.asDouble {
                        isManual = v >= 1.0
                    } else {
                        isManual = (fsBitmask & (1 << i)) != 0
                    }

                    let fanLabel: String
                    if fanCount == 1 {
                        fanLabel = "System Fan"
                    } else if fanCount == 2 {
                        fanLabel = i == 0 ? "Left Fan" : "Right Fan"
                    } else {
                        fanLabel = "Fan \(i + 1)"
                    }

                    fans.append(
                        FanReading(
                            index: i,
                            name: fanLabel,
                            currentRPM: actual,
                            minRPM: minR,
                            maxRPM: maxR,
                            targetRPM: target,
                            isManualMode: isManual
                        )
                    )
                }

                if hasWritableModeKey {
                    capability = .controllable(fanCount: fans.count)
                } else {
                    capability = .readOnly(fanCount: fans.count, reason: "Fan mode key unavailable on this firmware")
                }
            }
        }

        return ThermalAndFanSnapshot(
            sensors: sensors,
            fans: fans,
            capability: capability,
            systemPowerWatts: systemPowerWatts,
            osThermalPressure: NativeSystemMetrics.describeOSThermalState(ProcessInfo.processInfo.thermalState)
        )
    }

    /// Applies target RPM values to fans using the strict whitelist and safety floor.
    public func applyManualTargets(
        targetsRPM: [Int: Double],
        currentFans: [FanReading],
        allowFanStop: Bool = false
    ) async throws {
        guard !currentFans.isEmpty else {
            throw SMCWriteSecurityError.fanlessDeviceBlocked
        }
        var pairs: [String] = []
        for fan in currentFans {
            guard let requested = targetsRPM[fan.index] else { continue }
            guard (0...3).contains(fan.index) else {
                throw SMCWriteSecurityError.fanIndexOutOfRange(fan.index)
            }
            let clamped = SMCKeySecurityPolicy.clampTargetRPM(
                requested,
                minRPM: fan.minRPM,
                maxRPM: fan.maxRPM,
                allowFanStop: allowFanStop
            )
            pairs.append("\(fan.index):\(Int(clamped.rounded()))")
        }
        guard !pairs.isEmpty else { return }
        try await helperManager.executeFanCommand(arguments: ["--set-batch"] + pairs)
    }

    public func applyMaxSpeed(currentFans: [FanReading]) async throws {
        guard !currentFans.isEmpty else {
            throw SMCWriteSecurityError.fanlessDeviceBlocked
        }
        let targets = Dictionary(uniqueKeysWithValues: currentFans.map { ($0.index, $0.maxRPM) })
        try await applyManualTargets(targetsRPM: targets, currentFans: currentFans, allowFanStop: false)
    }

    public func restoreSystemAuto() async throws {
        try await helperManager.executeFanCommand(arguments: ["--auto"])
    }

    public func restoreSystemAutoSynchronouslyOnTerminate() {
        helperManager.restoreSystemAutoSynchronouslyIfHelperInstalled()
    }
}
