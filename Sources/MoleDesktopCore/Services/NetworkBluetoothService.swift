import Foundation
import Darwin
import AppKit
import CoreWLAN
import SystemConfiguration
import IOBluetooth
import CoreBluetooth
import IOKit

// MARK: - Wi-Fi & Network Models

public struct WiFiSnapshot: Sendable, Equatable {
    public let isAvailable: Bool
    public let isPoweredOn: Bool
    public let isConnected: Bool
    public let ssid: String?
    /// True when Wi-Fi is associated to a network (valid RSSI/channel/IP) but macOS Location Services privacy redacts SSID to `nil`.
    public let isSSIDRedactedByLocationPrivacy: Bool
    public let rssi: Int?
    public let noise: Int?
    public let channel: Int?
    public let channelBand: String?
    public let transmitRateMbps: Double?
    public let interfaceName: String?
    public let ipAddress: String?
    public let hasActiveEthernet: Bool
    public let ethernetInterfaceName: String?
    public let ethernetIPAddress: String?

    public init(
        isAvailable: Bool = false,
        isPoweredOn: Bool = false,
        isConnected: Bool = false,
        ssid: String? = nil,
        isSSIDRedactedByLocationPrivacy: Bool = false,
        rssi: Int? = nil,
        noise: Int? = nil,
        channel: Int? = nil,
        channelBand: String? = nil,
        transmitRateMbps: Double? = nil,
        interfaceName: String? = nil,
        ipAddress: String? = nil,
        hasActiveEthernet: Bool = false,
        ethernetInterfaceName: String? = nil,
        ethernetIPAddress: String? = nil
    ) {
        self.isAvailable = isAvailable
        self.isPoweredOn = isPoweredOn
        self.isConnected = isConnected
        self.ssid = ssid
        self.isSSIDRedactedByLocationPrivacy = isSSIDRedactedByLocationPrivacy
        self.rssi = rssi
        self.noise = noise
        self.channel = channel
        self.channelBand = channelBand
        self.transmitRateMbps = transmitRateMbps
        self.interfaceName = interfaceName
        self.ipAddress = ipAddress
        self.hasActiveEthernet = hasActiveEthernet
        self.ethernetInterfaceName = ethernetInterfaceName
        self.ethernetIPAddress = ethernetIPAddress
    }

    public static let empty = WiFiSnapshot()

    public func displayNetworkName(_ lang: ResolvedLanguage) -> String {
        if let ssid, !ssid.isEmpty { return ssid }
        if isSSIDRedactedByLocationPrivacy {
            return lang == .zhHans ? "已连接 Wi-Fi（需定位权限显示名称）" : "Wi-Fi Connected (Location Privacy)"
        }
        if isConnected {
            return lang == .zhHans ? "已连接 Wi-Fi" : "Wi-Fi Connected"
        }
        if hasActiveEthernet {
            return lang == .zhHans ? "以太网已连接" : "Ethernet Connected"
        }
        return isPoweredOn
            ? (lang == .zhHans ? "未连接网络" : "Not Connected")
            : (lang == .zhHans ? "Wi-Fi 已关闭" : "Wi-Fi Off")
    }
}

// MARK: - Bluetooth Models

public enum BluetoothDeviceCategory: String, Codable, Sendable, Equatable {
    case headphones
    case keyboard
    case mouse
    case trackpad
    case gamepad
    case speaker
    case phone
    case other

    public var systemImage: String {
        switch self {
        case .headphones: return "airpodspro"
        case .keyboard: return "keyboard"
        case .mouse: return "computermouse"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .gamepad: return "gamecontroller"
        case .speaker: return "hifispeaker"
        case .phone: return "iphone"
        case .other: return "wave.3.right"
        }
    }
}

public struct BluetoothDeviceInfo: Identifiable, Sendable, Equatable {
    public var id: String { address }
    public let address: String
    public let name: String
    public let category: BluetoothDeviceCategory
    public let isConnected: Bool
    public let isPaired: Bool
    public let batteryPercent: Int?
    public let leftBatteryPercent: Int?
    public let rightBatteryPercent: Int?
    public let caseBatteryPercent: Int?

    public init(
        address: String,
        name: String,
        category: BluetoothDeviceCategory,
        isConnected: Bool,
        isPaired: Bool,
        batteryPercent: Int? = nil,
        leftBatteryPercent: Int? = nil,
        rightBatteryPercent: Int? = nil,
        caseBatteryPercent: Int? = nil
    ) {
        self.address = address
        self.name = name
        self.category = category
        self.isConnected = isConnected
        self.isPaired = isPaired
        self.batteryPercent = batteryPercent
        self.leftBatteryPercent = leftBatteryPercent
        self.rightBatteryPercent = rightBatteryPercent
        self.caseBatteryPercent = caseBatteryPercent
    }
}

public enum BluetoothAuthorizationStatus: String, Codable, Sendable, Equatable {
    case notDetermined
    case denied
    case restricted
    case allowedAlways

    public init(cbAuthorization: CBManagerAuthorization) {
        switch cbAuthorization {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .allowedAlways: self = .allowedAlways
        @unknown default: self = .notDetermined
        }
    }

    public var isAuthorized: Bool {
        self == .allowedAlways
    }

    public var requiresSettingsAction: Bool {
        self == .denied || self == .restricted
    }

    public func compactBadgeTitle(_ lang: ResolvedLanguage) -> String? {
        switch self {
        case .notDetermined:
            return lang == .zhHans ? "授权" : "Allow"
        case .denied:
            return lang == .zhHans ? "设置" : "Fix"
        case .restricted:
            return lang == .zhHans ? "受限" : "Limit"
        case .allowedAlways:
            return nil
        }
    }

    public func compactSubtitle(_ lang: ResolvedLanguage) -> String? {
        switch self {
        case .notDetermined:
            return lang == .zhHans ? "点击授权蓝牙" : "Click to authorize"
        case .denied:
            return lang == .zhHans ? "需在系统设置开启" : "Enable in Settings"
        case .restricted:
            return lang == .zhHans ? "系统策略已受限" : "Restricted by policy"
        case .allowedAlways:
            return nil
        }
    }

    public func guidanceTitle(_ lang: ResolvedLanguage) -> String? {
        switch self {
        case .notDetermined:
            return lang == .zhHans ? "需要蓝牙权限" : "Bluetooth Permission Needed"
        case .denied:
            return lang == .zhHans ? "蓝牙权限已被拒绝" : "Bluetooth Access Denied"
        case .restricted:
            return lang == .zhHans ? "蓝牙权限受系统限制" : "Bluetooth Access Restricted"
        case .allowedAlways:
            return nil
        }
    }

    public func guidanceMessage(_ lang: ResolvedLanguage) -> String? {
        switch self {
        case .notDetermined:
            return lang == .zhHans
                ? "授权后可查看完整已配对设备、读取电量并一键连接或断开。"
                : "Allow Bluetooth access to view paired peripherals, check battery levels, and connect or disconnect."
        case .denied:
            return lang == .zhHans
                ? "请前往「系统设置 → 隐私与安全性 → 蓝牙」开启 MoleDesktop，返回后会自动刷新或点击重新检查。"
                : "Enable MoleDesktop in System Settings → Privacy & Security → Bluetooth, then return here or click Re-check."
        case .restricted:
            return lang == .zhHans
                ? "当前设备管理策略限制了蓝牙权限，请前往「隐私与安全性 → 蓝牙」查看或联系管理员。"
                : "Bluetooth access is restricted by device policy. Review Privacy & Security → Bluetooth or contact your administrator."
        case .allowedAlways:
            return nil
        }
    }

    public func primaryActionTitle(_ lang: ResolvedLanguage) -> String? {
        switch self {
        case .notDetermined:
            return lang == .zhHans ? "授权蓝牙" : "Authorize Bluetooth"
        case .denied, .restricted:
            return lang == .zhHans ? "打开系统设置" : "Open System Settings"
        case .allowedAlways:
            return nil
        }
    }

    public static func recheckActionTitle(_ lang: ResolvedLanguage) -> String {
        lang == .zhHans ? "重新检查" : "Re-check"
    }
}

public struct BluetoothSnapshot: Sendable, Equatable {
    public let isAvailable: Bool
    public let isPoweredOn: Bool
    public let devices: [BluetoothDeviceInfo]
    public let authorizationStatus: BluetoothAuthorizationStatus
    public let needsPermissionHint: Bool

    public var connectedDevices: [BluetoothDeviceInfo] {
        devices.filter(\.isConnected)
    }

    public init(
        isAvailable: Bool = false,
        isPoweredOn: Bool = false,
        devices: [BluetoothDeviceInfo] = [],
        authorizationStatus: BluetoothAuthorizationStatus? = nil,
        needsPermissionHint: Bool? = nil
    ) {
        self.isAvailable = isAvailable
        self.isPoweredOn = isPoweredOn
        self.devices = devices
        let resolvedAuth: BluetoothAuthorizationStatus
        if let authorizationStatus {
            resolvedAuth = authorizationStatus
        } else if needsPermissionHint == true {
            resolvedAuth = .notDetermined
        } else {
            resolvedAuth = .allowedAlways
        }
        self.authorizationStatus = resolvedAuth
        self.needsPermissionHint = needsPermissionHint ?? !resolvedAuth.isAuthorized
    }

    public static let empty = BluetoothSnapshot()
}

// MARK: - CoreBluetooth Authorization Coordinator

@MainActor
private final class BluetoothAuthorizationRequester: NSObject, CBCentralManagerDelegate {
    private var centralManager: CBCentralManager?
    private var onStateChange: ((BluetoothAuthorizationStatus) -> Void)?

    func request(onStateChange: @escaping (BluetoothAuthorizationStatus) -> Void) {
        let current = BluetoothAuthorizationStatus(cbAuthorization: CBManager.authorization)
        if current != .notDetermined {
            onStateChange(current)
            return
        }
        self.onStateChange = onStateChange
        if centralManager == nil {
            centralManager = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
        }
    }

    func resetIfResolved() {
        let current = BluetoothAuthorizationStatus(cbAuthorization: CBManager.authorization)
        if current != .notDetermined {
            centralManager?.delegate = nil
            centralManager = nil
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let status = BluetoothAuthorizationStatus(cbAuthorization: CBManager.authorization)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.onStateChange?(status)
            if status != .notDetermined {
                self.centralManager?.delegate = nil
                self.centralManager = nil
                self.onStateChange = nil
            }
        }
    }
}

// MARK: - Native CoreWLAN + SystemConfiguration + IOBluetooth Service

public final class NetworkBluetoothService: @unchecked Sendable {
    public static let bluetoothPrivacySettingsURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"

    @MainActor private lazy var bluetoothAuthorizationRequester = BluetoothAuthorizationRequester()

    public init() {}

    // MARK: - Wi-Fi & Ethernet

    public func readWiFiSnapshot() -> WiFiSnapshot {
        let ifaceIPs = Self.ipv4AddressesByInterface()
        let wifiIface = CWWiFiClient.shared().interface()
        let wifiName = wifiIface?.interfaceName

        // Detect active non-Wi-Fi Ethernet interface
        let ethernetEntry = ifaceIPs.first { key, value in
            key != wifiName && key.hasPrefix("en") && !value.isEmpty
        }

        guard let wifi = wifiIface else {
            return WiFiSnapshot(
                isAvailable: false,
                isPoweredOn: false,
                isConnected: false,
                hasActiveEthernet: ethernetEntry != nil,
                ethernetInterfaceName: ethernetEntry?.key,
                ethernetIPAddress: ethernetEntry?.value
            )
        }

        let powered = wifi.powerOn()
        let rawSSID = wifi.ssid()
        let rssi = wifi.rssiValue()
        let noise = wifi.noiseMeasurement()
        let wlanChannel = wifi.wlanChannel()
        let txRate = wifi.transmitRate()
        let wifiIP = wifiName.flatMap { ifaceIPs[$0] }
        let associated = powered && (rawSSID != nil || txRate > 0 || (rssi < 0 && rssi > -110) || wifiIP != nil)
        let redacted = associated && (rawSSID == nil || rawSSID?.isEmpty == true)

        let bandString: String? = wlanChannel.map { ch in
            switch ch.channelBand {
            case .band2GHz: return "2.4 GHz"
            case .band5GHz: return "5 GHz"
            case .band6GHz: return "6 GHz"
            case .bandUnknown: return nil
            @unknown default: return nil
            }
        } ?? nil

        return WiFiSnapshot(
            isAvailable: true,
            isPoweredOn: powered,
            isConnected: associated,
            ssid: rawSSID,
            isSSIDRedactedByLocationPrivacy: redacted,
            rssi: associated ? rssi : nil,
            noise: associated ? noise : nil,
            channel: wlanChannel?.channelNumber,
            channelBand: bandString,
            transmitRateMbps: txRate > 0 ? txRate : nil,
            interfaceName: wifiName,
            ipAddress: wifiIP,
            hasActiveEthernet: ethernetEntry != nil,
            ethernetInterfaceName: ethernetEntry?.key,
            ethernetIPAddress: ethernetEntry?.value
        )
    }

    @discardableResult
    public func setWiFiPower(_ on: Bool) -> Bool {
        guard let wifi = CWWiFiClient.shared().interface() else { return false }
        do {
            try wifi.setPower(on)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Bluetooth & Peripheral Battery

    public func currentBluetoothAuthorizationStatus() -> BluetoothAuthorizationStatus {
        BluetoothAuthorizationStatus(cbAuthorization: CBManager.authorization)
    }

    @MainActor
    public func requestBluetoothAuthorization(
        onStateChange: @escaping @MainActor (BluetoothAuthorizationStatus) -> Void
    ) {
        bluetoothAuthorizationRequester.request(onStateChange: onStateChange)
    }

    public func readBluetoothSnapshot() -> BluetoothSnapshot {
        // Guard against macOS Sequoia / macOS 27 TCC hang:
        // Calling `IOBluetoothHostController.default()` when Bluetooth TCC is `.notDetermined` or `.denied`
        // can block indefinitely inside `IOBluetoothCoreBluetoothCoordinator init` in headless or unapproved contexts.
        let authStatus = BluetoothAuthorizationStatus(cbAuthorization: CBManager.authorization)
        guard authStatus == .allowedAlways else {
            let fallbackPowered = Self.readBluetoothPowerPreferenceFallback()
            let hidDevices = Self.readIORegistryBluetoothDeviceFallback()
            return BluetoothSnapshot(
                isAvailable: true,
                isPoweredOn: fallbackPowered,
                devices: hidDevices,
                authorizationStatus: authStatus,
                needsPermissionHint: true
            )
        }

        guard let host = IOBluetoothHostController.default() else {
            return BluetoothSnapshot(
                isAvailable: false,
                isPoweredOn: false,
                devices: [],
                authorizationStatus: authStatus,
                needsPermissionHint: false
            )
        }
        let powered = host.powerState == kBluetoothHCIPowerStateON
        let batteryByAddress = Self.readIORegistryBluetoothBatteries()

        let pairedRaw = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        var devices: [BluetoothDeviceInfo] = []
        devices.reserveCapacity(pairedRaw.count)

        for dev in pairedRaw {
            let addr = (dev.addressString ?? "").lowercased()
            guard !addr.isEmpty else { continue }
            let normalizedAddr = addr.replacingOccurrences(of: "-", with: ":")
            let name = dev.name ?? addr
            let connected = dev.isConnected()
            let category = Self.classifyBluetoothDevice(
                name: name,
                majorClass: dev.deviceClassMajor,
                minorClass: dev.deviceClassMinor
            )

            let batt = batteryByAddress[normalizedAddr] ?? batteryByAddress[addr]
            devices.append(
                BluetoothDeviceInfo(
                    address: addr,
                    name: name,
                    category: category,
                    isConnected: connected,
                    isPaired: dev.isPaired(),
                    batteryPercent: batt?.primary,
                    leftBatteryPercent: batt?.left,
                    rightBatteryPercent: batt?.right,
                    caseBatteryPercent: batt?.caseLevel
                )
            )
        }

        devices.sort { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        return BluetoothSnapshot(
            isAvailable: true,
            isPoweredOn: powered,
            devices: devices,
            authorizationStatus: authStatus,
            needsPermissionHint: false
        )
    }

    public func connectBluetoothDevice(address: String) async -> Bool {
        guard CBManager.authorization == .allowedAlways else { return false }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let device = IOBluetoothDevice(addressString: address) else {
                    cont.resume(returning: false)
                    return
                }
                let result = device.openConnection()
                cont.resume(returning: result == kIOReturnSuccess)
            }
        }
    }

    public func disconnectBluetoothDevice(address: String) async -> Bool {
        guard CBManager.authorization == .allowedAlways else { return false }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let device = IOBluetoothDevice(addressString: address) else {
                    cont.resume(returning: false)
                    return
                }
                let result = device.closeConnection()
                cont.resume(returning: result == kIOReturnSuccess)
            }
        }
    }

    // MARK: - Settings Deep Links

    @MainActor
    public func openNetworkSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public func openBluetoothPrivacySettings() {
        if let url = URL(string: Self.bluetoothPrivacySettingsURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public func openLocationPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Helpers

    private struct PeripheralBatteryLevels {
        var primary: Int?
        var left: Int?
        var right: Int?
        var caseLevel: Int?
    }

    private static func readBluetoothPowerPreferenceFallback() -> Bool {
        if let dict = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.Bluetooth.plist"),
           let state = dict["ControllerPowerState"] as? NSNumber
        {
            return state.intValue != 0
        }
        return true
    }

    private static func readIORegistryBluetoothDeviceFallback() -> [BluetoothDeviceInfo] {
        var results: [BluetoothDeviceInfo] = []
        let serviceClasses = [
            "AppleDeviceManagementHIDEventService",
            "BNBMouseDevice",
            "AppleBluetoothHIDKeyboard",
            "AppleHSBluetoothDevice"
        ]
        var seen = Set<String>()
        for cls in serviceClasses {
            guard let matching = IOServiceMatching(cls) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }

            var svc = IOIteratorNext(iterator)
            while svc != 0 {
                defer {
                    IOObjectRelease(svc)
                    svc = IOIteratorNext(iterator)
                }
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(svc, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = propsRef?.takeRetainedValue() as? [String: Any]
                else { continue }

                let rawAddr = (dict["DeviceAddress"] as? String) ?? (dict["BD_ADDR"] as? String) ?? ""
                let addr = rawAddr.lowercased().replacingOccurrences(of: "-", with: ":")
                guard !addr.isEmpty, seen.insert(addr).inserted else { continue }
                let name = (dict["Product"] as? String) ?? (dict["Name"] as? String) ?? addr
                let primary = (dict["BatteryPercent"] as? NSNumber)?.intValue
                let left = (dict["BatteryPercentLeft"] as? NSNumber)?.intValue
                let right = (dict["BatteryPercentRight"] as? NSNumber)?.intValue
                let caseLvl = (dict["BatteryPercentCase"] as? NSNumber)?.intValue
                let cat = Self.classifyBluetoothDevice(name: name, majorClass: 0, minorClass: 0)
                results.append(
                    BluetoothDeviceInfo(
                        address: addr,
                        name: name,
                        category: cat,
                        isConnected: true,
                        isPaired: true,
                        batteryPercent: primary,
                        leftBatteryPercent: left,
                        rightBatteryPercent: right,
                        caseBatteryPercent: caseLvl
                    )
                )
            }
        }
        return results
    }

    private static func readIORegistryBluetoothBatteries() -> [String: PeripheralBatteryLevels] {
        var map: [String: PeripheralBatteryLevels] = [:]
        let serviceClasses = [
            "AppleDeviceManagementHIDEventService",
            "BNBMouseDevice",
            "AppleBluetoothHIDKeyboard",
            "AppleHSBluetoothDevice"
        ]

        for cls in serviceClasses {
            guard let matching = IOServiceMatching(cls) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }

            var svc = IOIteratorNext(iterator)
            while svc != 0 {
                defer {
                    IOObjectRelease(svc)
                    svc = IOIteratorNext(iterator)
                }
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(svc, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = propsRef?.takeRetainedValue() as? [String: Any]
                else { continue }

                let rawAddr = (dict["DeviceAddress"] as? String)
                    ?? (dict["BD_ADDR"] as? String)
                    ?? ""
                let normalized = rawAddr.lowercased().replacingOccurrences(of: "-", with: ":")
                guard !normalized.isEmpty else { continue }

                var levels = map[normalized] ?? PeripheralBatteryLevels()
                if let p = (dict["BatteryPercent"] as? NSNumber)?.intValue, (0...100).contains(p) {
                    levels.primary = p
                }
                if let l = (dict["BatteryPercentLeft"] as? NSNumber)?.intValue, (0...100).contains(l) {
                    levels.left = l
                }
                if let r = (dict["BatteryPercentRight"] as? NSNumber)?.intValue, (0...100).contains(r) {
                    levels.right = r
                }
                if let c = (dict["BatteryPercentCase"] as? NSNumber)?.intValue, (0...100).contains(c) {
                    levels.caseLevel = c
                }
                if levels.primary == nil, let l = levels.left, let r = levels.right {
                    levels.primary = min(l, r)
                }
                if levels.primary != nil || levels.left != nil || levels.right != nil || levels.caseLevel != nil {
                    map[normalized] = levels
                }
            }
        }
        return map
    }

    private static func classifyBluetoothDevice(
        name: String,
        majorClass: BluetoothDeviceClassMajor,
        minorClass: BluetoothDeviceClassMinor
    ) -> BluetoothDeviceCategory {
        let lower = name.lowercased()
        if lower.contains("airpods") || lower.contains("headphone") || lower.contains("beats") || lower.contains("buds") {
            return .headphones
        }
        if lower.contains("trackpad") { return .trackpad }
        if lower.contains("keyboard") { return .keyboard }
        if lower.contains("mouse") { return .mouse }
        if lower.contains("controller") || lower.contains("dualsense") || lower.contains("xbox") { return .gamepad }
        if lower.contains("speaker") || lower.contains("homepod") { return .speaker }
        if lower.contains("iphone") { return .phone }

        switch Int(majorClass) {
        case Int(kBluetoothDeviceClassMajorAudio):
            return minorClass == BluetoothDeviceClassMinor(kBluetoothDeviceClassMinorAudioLoudspeaker) ? .speaker : .headphones
        case Int(kBluetoothDeviceClassMajorPeripheral):
            if (minorClass & 0x10) != 0 { return .keyboard }
            if (minorClass & 0x20) != 0 { return .mouse }
            return .other
        case Int(kBluetoothDeviceClassMajorPhone):
            return .phone
        default:
            return .other
        }
    }

    private static func ipv4AddressesByInterface() -> [String: String] {
        var result: [String: String] = [:]
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return result }
        defer { freeifaddrs(ifaddrPtr) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addr = ptr.pointee.ifa_addr, Int32(addr.pointee.sa_family) == AF_INET else { continue }
            guard let cName = ptr.pointee.ifa_name else { continue }
            let name = String(cString: cName)

            var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostBuf)
                if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                    result[name] = ip
                }
            }
        }
        return result
    }
}
