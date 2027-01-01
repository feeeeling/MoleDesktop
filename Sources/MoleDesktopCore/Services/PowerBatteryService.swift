import Foundation
import IOKit
import IOKit.ps

public struct PowerBatterySnapshot: Sendable, Equatable {
    public let hasBattery: Bool
    public let isExternalPowerConnected: Bool
    public let isCharging: Bool
    public let isFullyCharged: Bool
    public let chargePercent: Double?
    public let timeRemainingMinutes: Int?
    public let cycleCount: Int?
    public let maxCapacityPercent: Double?
    public let designCapacityMah: Int?
    public let rawMaxCapacityMah: Int?
    public let healthCondition: String?
    public let temperatureC: Double?
    public let voltageVolts: Double?
    public let amperageAmps: Double?
    public let estimatedWatts: Double?
    public let adapterWatts: Int?
    public let systemPowerInWatts: Double?
    public let isLowPowerModeEnabled: Bool
    public let uptimeSeconds: Int64
    public let osThermalPressure: String

    public init(
        hasBattery: Bool = false,
        isExternalPowerConnected: Bool = true,
        isCharging: Bool = false,
        isFullyCharged: Bool = false,
        chargePercent: Double? = nil,
        timeRemainingMinutes: Int? = nil,
        cycleCount: Int? = nil,
        maxCapacityPercent: Double? = nil,
        designCapacityMah: Int? = nil,
        rawMaxCapacityMah: Int? = nil,
        healthCondition: String? = nil,
        temperatureC: Double? = nil,
        voltageVolts: Double? = nil,
        amperageAmps: Double? = nil,
        estimatedWatts: Double? = nil,
        adapterWatts: Int? = nil,
        systemPowerInWatts: Double? = nil,
        isLowPowerModeEnabled: Bool = false,
        uptimeSeconds: Int64 = 0,
        osThermalPressure: String = "Nominal"
    ) {
        self.hasBattery = hasBattery
        self.isExternalPowerConnected = isExternalPowerConnected
        self.isCharging = isCharging
        self.isFullyCharged = isFullyCharged
        self.chargePercent = chargePercent
        self.timeRemainingMinutes = timeRemainingMinutes
        self.cycleCount = cycleCount
        self.maxCapacityPercent = maxCapacityPercent
        self.designCapacityMah = designCapacityMah
        self.rawMaxCapacityMah = rawMaxCapacityMah
        self.healthCondition = healthCondition
        self.temperatureC = temperatureC
        self.voltageVolts = voltageVolts
        self.amperageAmps = amperageAmps
        self.estimatedWatts = estimatedWatts
        self.adapterWatts = adapterWatts
        self.systemPowerInWatts = systemPowerInWatts
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.uptimeSeconds = uptimeSeconds
        self.osThermalPressure = osThermalPressure
    }

    public static let empty = PowerBatterySnapshot()

    public var formattedUptime: String {
        let days = uptimeSeconds / 86_400
        let hours = (uptimeSeconds % 86_400) / 3_600
        let mins = (uptimeSeconds % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}

/// Native IOKit.ps + IORegistry `AppleSmartBattery` power & battery telemetry service.
/// Accurately distinguishes MacBooks (`BatteryInstalled == true`) from desktop Macs (Mac mini / Studio / Pro).
public final class PowerBatteryService: @unchecked Sendable {
    public init() {}

    public func readSnapshot() -> PowerBatterySnapshot {
        let uptimeSec = Int64(ProcessInfo.processInfo.systemUptime)
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let thermalPressure = NativeSystemMetrics.describeOSThermalState(ProcessInfo.processInfo.thermalState)

        let smartDict = Self.readAppleSmartBatteryProperties()
        let psDesc = Self.readIOPSPowerSourceDescription()

        // Desktop Apple Silicon Macs expose AppleSmartBattery with `BatteryInstalled = false`.
        let smartBatteryInstalled = (smartDict?["BatteryInstalled"] as? Bool) ?? false
        let psHasInternalBattery: Bool = {
            guard let psDesc else { return false }
            let type = psDesc[kIOPSTypeKey as String] as? String
            return type == kIOPSInternalBatteryType
        }()
        let hasBattery = smartBatteryInstalled || psHasInternalBattery

        let externalConnected: Bool = {
            if let ext = smartDict?["ExternalConnected"] as? Bool { return ext }
            if let state = psDesc?[kIOPSPowerSourceStateKey as String] as? String {
                return state == kIOPSACPowerValue
            }
            return !hasBattery
        }()

        // System wall/DC input power telemetry (available on Apple Silicon even on desktop Macs!)
        let systemPowerInWatts: Double? = {
            guard let telemetry = smartDict?["PowerTelemetryData"] as? [String: Any],
                  let mw = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue,
                  mw > 0
            else { return nil }
            return mw / 1000.0
        }()

        guard hasBattery else {
            return PowerBatterySnapshot(
                hasBattery: false,
                isExternalPowerConnected: externalConnected,
                isCharging: false,
                isFullyCharged: false,
                systemPowerInWatts: systemPowerInWatts,
                isLowPowerModeEnabled: lowPower,
                uptimeSeconds: uptimeSec,
                osThermalPressure: thermalPressure
            )
        }

        let isCharging = (smartDict?["IsCharging"] as? Bool)
            ?? (psDesc?[kIOPSIsChargingKey as String] as? Bool)
            ?? false
        let isFullyCharged = (smartDict?["FullyCharged"] as? Bool)
            ?? (psDesc?[kIOPSIsChargedKey as String] as? Bool)
            ?? false

        let chargePercent: Double? = {
            if let cur = psDesc?[kIOPSCurrentCapacityKey as String] as? Double,
               let maxC = psDesc?[kIOPSMaxCapacityKey as String] as? Double,
               maxC > 0
            {
                return min(100, max(0, (cur / maxC) * 100.0))
            }
            if let cur = (smartDict?["CurrentCapacity"] as? NSNumber)?.doubleValue,
               let maxC = (smartDict?["MaxCapacity"] as? NSNumber)?.doubleValue,
               maxC > 0
            {
                return min(100, max(0, (cur / maxC) * 100.0))
            }
            return nil
        }()

        let timeRemainingMinutes: Int? = {
            let key = isCharging ? (kIOPSTimeToFullChargeKey as String) : (kIOPSTimeToEmptyKey as String)
            if let mins = psDesc?[key] as? Int, mins > 0 && mins < 60_000 {
                return mins
            }
            if let mins = (smartDict?["TimeRemaining"] as? NSNumber)?.intValue, mins > 0 && mins < 60_000 {
                return mins
            }
            return nil
        }()

        let cycleCount = (smartDict?["CycleCount"] as? NSNumber)?.intValue
        let designCap = (smartDict?["DesignCapacity"] as? NSNumber)?.intValue
        let rawMaxCap = (smartDict?["AppleRawMaxCapacity"] as? NSNumber)?.intValue
            ?? (smartDict?["NominalChargeCapacity"] as? NSNumber)?.intValue

        let maxCapacityPercent: Double? = {
            if let design = designCap, let rawMax = rawMaxCap, design > 0 && rawMax > 0 {
                return min(100.0, (Double(rawMax) / Double(design)) * 100.0)
            }
            return nil
        }()

        let healthCondition = (psDesc?[kIOPSBatteryHealthConditionKey as String] as? String)
            ?? (psDesc?[kIOPSBatteryHealthKey as String] as? String)
            ?? (maxCapacityPercent.map { $0 >= 80 ? "Normal" : "Service Recommended" })

        let tempC: Double? = {
            guard let deciKelvin = (smartDict?["Temperature"] as? NSNumber)?.doubleValue, deciKelvin > 1000 else {
                return nil
            }
            // AppleSmartBattery reports Temperature in 0.01 Kelvin (centi-Kelvin)
            let c = (deciKelvin / 100.0) - 273.15
            return (c > -20 && c < 110) ? c : nil
        }()

        let voltageV: Double? = {
            guard let mv = (smartDict?["Voltage"] as? NSNumber)?.doubleValue, mv > 0 else { return nil }
            return mv / 1000.0
        }()

        let amperageA: Double? = {
            let ma = (smartDict?["InstantAmperage"] as? NSNumber)?.intValue
                ?? (smartDict?["Amperage"] as? NSNumber)?.intValue
            guard let ma else { return nil }
            return Double(ma) / 1000.0
        }()

        let estimatedWatts: Double? = {
            guard let v = voltageV, let a = amperageA else { return nil }
            return abs(v * a)
        }()

        let adapterWatts: Int? = {
            guard let adapter = smartDict?["AdapterDetails"] as? [String: Any],
                  let watts = (adapter["Watts"] as? NSNumber)?.intValue,
                  watts > 0
            else { return nil }
            return watts
        }()

        return PowerBatterySnapshot(
            hasBattery: true,
            isExternalPowerConnected: externalConnected,
            isCharging: isCharging,
            isFullyCharged: isFullyCharged,
            chargePercent: chargePercent,
            timeRemainingMinutes: timeRemainingMinutes,
            cycleCount: cycleCount,
            maxCapacityPercent: maxCapacityPercent,
            designCapacityMah: designCap,
            rawMaxCapacityMah: rawMaxCap,
            healthCondition: healthCondition,
            temperatureC: tempC,
            voltageVolts: voltageV,
            amperageAmps: amperageA,
            estimatedWatts: estimatedWatts,
            adapterWatts: adapterWatts,
            systemPowerInWatts: systemPowerInWatts,
            isLowPowerModeEnabled: lowPower,
            uptimeSeconds: uptimeSec,
            osThermalPressure: thermalPressure
        )
    }

    private static func readAppleSmartBatteryProperties() -> [String: Any]? {
        guard let matching = IOServiceMatching("AppleSmartBattery") else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = propsRef?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return dict
    }

    private static func readIOPSPowerSourceDescription() -> [String: Any]? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(snapshot, first)?.takeUnretainedValue() as? [String: Any]
        else { return nil }
        return desc
    }
}
