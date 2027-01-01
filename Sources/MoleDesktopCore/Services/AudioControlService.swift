import Foundation
import CoreAudio
import AudioToolbox

public enum AudioTransportType: String, Codable, Sendable, Equatable {
    case builtIn
    case bluetooth
    case usb
    case airPlay
    case displayPortHDMI
    case virtual
    case other

    public var systemImage: String {
        switch self {
        case .builtIn: return "laptopcomputer"
        case .bluetooth: return "airpodspro"
        case .usb: return "cable.connector"
        case .airPlay: return "airplayaudio"
        case .displayPortHDMI: return "display"
        case .virtual: return "waveform"
        case .other: return "speaker.wave.2"
        }
    }
}

public struct AudioDeviceInfo: Identifiable, Sendable, Equatable {
    public let id: UInt32
    public let uid: String
    public let name: String
    public let isOutput: Bool
    public let isInput: Bool
    public let isDefaultOutput: Bool
    public let isDefaultInput: Bool
    public let transportType: AudioTransportType
    public let canControlVolume: Bool
    public let canControlMute: Bool
    public let volume: Float
    public let isMuted: Bool
    public let isAggregate: Bool
    public let isMoleManagedAggregate: Bool

    public init(
        id: UInt32,
        uid: String,
        name: String,
        isOutput: Bool,
        isInput: Bool,
        isDefaultOutput: Bool,
        isDefaultInput: Bool,
        transportType: AudioTransportType,
        canControlVolume: Bool = true,
        canControlMute: Bool = true,
        volume: Float = 0.5,
        isMuted: Bool = false,
        isAggregate: Bool = false,
        isMoleManagedAggregate: Bool = false
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.isOutput = isOutput
        self.isInput = isInput
        self.isDefaultOutput = isDefaultOutput
        self.isDefaultInput = isDefaultInput
        self.transportType = transportType
        self.canControlVolume = canControlVolume
        self.canControlMute = canControlMute
        self.volume = min(1, max(0, volume))
        self.isMuted = isMuted
        self.isAggregate = isAggregate
        self.isMoleManagedAggregate = isMoleManagedAggregate
    }
}

public struct AudioStateSnapshot: Sendable, Equatable {
    public let outputVolume: Float
    public let isOutputMuted: Bool
    public let canSetOutputVolume: Bool
    public let defaultOutputDeviceID: UInt32?
    public let outputDevices: [AudioDeviceInfo]

    public let inputVolume: Float
    public let isInputMuted: Bool
    public let canSetInputVolume: Bool
    public let defaultInputDeviceID: UInt32?
    public let inputDevices: [AudioDeviceInfo]

    public var defaultOutputDevice: AudioDeviceInfo? {
        outputDevices.first(where: { $0.id == defaultOutputDeviceID })
    }

    public var physicalOutputDevices: [AudioDeviceInfo] {
        outputDevices.filter { !$0.isMoleManagedAggregate }
    }

    public var defaultInputDevice: AudioDeviceInfo? {
        inputDevices.first(where: { $0.id == defaultInputDeviceID })
    }

    public init(
        outputVolume: Float = 0.5,
        isOutputMuted: Bool = false,
        canSetOutputVolume: Bool = false,
        defaultOutputDeviceID: UInt32? = nil,
        outputDevices: [AudioDeviceInfo] = [],
        inputVolume: Float = 0.5,
        isInputMuted: Bool = false,
        canSetInputVolume: Bool = false,
        defaultInputDeviceID: UInt32? = nil,
        inputDevices: [AudioDeviceInfo] = []
    ) {
        self.outputVolume = min(1, max(0, outputVolume))
        self.isOutputMuted = isOutputMuted
        self.canSetOutputVolume = canSetOutputVolume
        self.defaultOutputDeviceID = defaultOutputDeviceID
        self.outputDevices = outputDevices
        self.inputVolume = min(1, max(0, inputVolume))
        self.isInputMuted = isInputMuted
        self.canSetInputVolume = canSetInputVolume
        self.defaultInputDeviceID = defaultInputDeviceID
        self.inputDevices = inputDevices
    }

    public static let empty = AudioStateSnapshot()
}

/// Native CoreAudio service for output/input volume, mute, device listing, switching, and live property observers.
public final class AudioControlService: @unchecked Sendable {
    private let listenerQueue = DispatchQueue(label: "com.moledesktop.coreaudio.listener")
    private let lock = NSLock()
    private var changeHandler: (@Sendable () -> Void)?
    private var systemListenerBlocks: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var observedDeviceIDs: [(AudioDeviceID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    public init() {}

    deinit {
        stopObserving()
    }

    // MARK: - Snapshot & Queries

    public func readSnapshot() -> AudioStateSnapshot {
        let defaultOut = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        let defaultIn = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)
        let allIDs = readAllAudioDeviceIDs()

        var outputs: [AudioDeviceInfo] = []
        var inputs: [AudioDeviceInfo] = []

        for devID in allIDs {
            let hasOut = streamChannelCount(deviceID: devID, scope: kAudioDevicePropertyScopeOutput) > 0
            let hasIn = streamChannelCount(deviceID: devID, scope: kAudioDevicePropertyScopeInput) > 0
            guard hasOut || hasIn else { continue }

            let name = readStringProperty(objectID: devID, selector: kAudioObjectPropertyName) ?? "Audio Device \(devID)"
            let uid = readStringProperty(objectID: devID, selector: kAudioDevicePropertyDeviceUID) ?? "\(devID)"
            let transport = readTransportType(deviceID: devID)
            let isAgg = isAggregateDevice(deviceID: devID)
            let isMoleAgg = (uid == MultiOutputAudioService.managedAggregateUID)

            if hasOut {
                let canVol = canSetVolume(deviceID: devID, scope: kAudioDevicePropertyScopeOutput)
                let canMute = canSetMute(deviceID: devID, scope: kAudioDevicePropertyScopeOutput)
                let vol = readVolume(deviceID: devID, scope: kAudioDevicePropertyScopeOutput) ?? 1.0
                let muted = readMute(deviceID: devID, scope: kAudioDevicePropertyScopeOutput)
                outputs.append(AudioDeviceInfo(
                    id: devID,
                    uid: uid,
                    name: name,
                    isOutput: true,
                    isInput: hasIn,
                    isDefaultOutput: devID == defaultOut,
                    isDefaultInput: devID == defaultIn,
                    transportType: transport,
                    canControlVolume: canVol,
                    canControlMute: canMute,
                    volume: vol,
                    isMuted: muted,
                    isAggregate: isAgg,
                    isMoleManagedAggregate: isMoleAgg
                ))
            }
            if hasIn {
                let canVol = canSetVolume(deviceID: devID, scope: kAudioDevicePropertyScopeInput)
                let canMute = canSetMute(deviceID: devID, scope: kAudioDevicePropertyScopeInput)
                let vol = readVolume(deviceID: devID, scope: kAudioDevicePropertyScopeInput) ?? 0.5
                let muted = readMute(deviceID: devID, scope: kAudioDevicePropertyScopeInput)
                inputs.append(AudioDeviceInfo(
                    id: devID,
                    uid: uid,
                    name: name,
                    isOutput: hasOut,
                    isInput: true,
                    isDefaultOutput: devID == defaultOut,
                    isDefaultInput: devID == defaultIn,
                    transportType: transport,
                    canControlVolume: canVol,
                    canControlMute: canMute,
                    volume: vol,
                    isMuted: muted,
                    isAggregate: isAgg,
                    isMoleManagedAggregate: isMoleAgg
                ))
            }
        }

        let outVol = defaultOut.flatMap { readVolume(deviceID: $0, scope: kAudioDevicePropertyScopeOutput) } ?? 0
        let outMute = defaultOut.map { readMute(deviceID: $0, scope: kAudioDevicePropertyScopeOutput) } ?? false
        let outSettable = defaultOut.map { canSetVolume(deviceID: $0, scope: kAudioDevicePropertyScopeOutput) } ?? false

        let inVol = defaultIn.flatMap { readVolume(deviceID: $0, scope: kAudioDevicePropertyScopeInput) } ?? 0
        let inMute = defaultIn.map { readMute(deviceID: $0, scope: kAudioDevicePropertyScopeInput) } ?? false
        let inSettable = defaultIn.map { canSetVolume(deviceID: $0, scope: kAudioDevicePropertyScopeInput) } ?? false

        return AudioStateSnapshot(
            outputVolume: outVol,
            isOutputMuted: outMute,
            canSetOutputVolume: outSettable,
            defaultOutputDeviceID: defaultOut,
            outputDevices: outputs,
            inputVolume: inVol,
            isInputMuted: inMute,
            canSetInputVolume: inSettable,
            defaultInputDeviceID: defaultIn,
            inputDevices: inputs
        )
    }

    // MARK: - Mutators

    @discardableResult
    public func setOutputVolume(_ volume: Float) -> Bool {
        guard let devID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        let clamped = min(1.0, max(0.0, volume))
        let ok = setVolume(clamped, deviceID: devID, scope: kAudioDevicePropertyScopeOutput)
        if ok && clamped > 0.001 && readMute(deviceID: devID, scope: kAudioDevicePropertyScopeOutput) {
            _ = setMute(false, deviceID: devID, scope: kAudioDevicePropertyScopeOutput)
        }
        return ok
    }

    @discardableResult
    public func setOutputMuted(_ muted: Bool) -> Bool {
        guard let devID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        return setMute(muted, deviceID: devID, scope: kAudioDevicePropertyScopeOutput)
    }

    @discardableResult
    public func setDefaultOutputDevice(_ deviceID: UInt32) -> Bool {
        setDefaultDevice(deviceID, selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    @discardableResult
    public func setInputVolume(_ volume: Float) -> Bool {
        guard let devID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else { return false }
        let clamped = min(1.0, max(0.0, volume))
        return setVolume(clamped, deviceID: devID, scope: kAudioDevicePropertyScopeInput)
    }

    @discardableResult
    public func setInputMuted(_ muted: Bool) -> Bool {
        guard let devID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else { return false }
        return setMute(muted, deviceID: devID, scope: kAudioDevicePropertyScopeInput)
    }

    @discardableResult
    public func setDefaultInputDevice(_ deviceID: UInt32) -> Bool {
        setDefaultDevice(deviceID, selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    // MARK: - Per-Device Direct Output Queries & Mutators (for Multi-Output & Routing)

    public func defaultOutputDeviceUID() -> String? {
        guard let devID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        return readStringProperty(objectID: devID, selector: kAudioDevicePropertyDeviceUID)
    }

    public func deviceID(forUID uid: String) -> UInt32? {
        for devID in readAllAudioDeviceIDs() {
            if readStringProperty(objectID: devID, selector: kAudioDevicePropertyDeviceUID) == uid {
                return devID
            }
        }
        return nil
    }

    public func setDefaultOutputDevice(uid: String) -> Bool {
        guard let id = deviceID(forUID: uid) else { return false }
        return setDefaultOutputDevice(id)
    }

    public func readOutputVolume(deviceID: UInt32) -> Float? {
        readVolume(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    @discardableResult
    public func setOutputVolume(_ volume: Float, deviceID: UInt32) -> Bool {
        let clamped = min(1.0, max(0.0, volume))
        let ok = setVolume(clamped, deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
        if ok && clamped > 0.001 && readMute(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput) {
            _ = setMute(false, deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
        }
        return ok
    }

    public func readOutputMute(deviceID: UInt32) -> Bool {
        readMute(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    @discardableResult
    public func setOutputMuted(_ muted: Bool, deviceID: UInt32) -> Bool {
        setMute(muted, deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    public func canControlOutputVolume(deviceID: UInt32) -> Bool {
        canSetVolume(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    public func canControlOutputMute(deviceID: UInt32) -> Bool {
        canSetMute(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    public func readNominalSampleRate(deviceID: UInt32) -> Double {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate: Float64 = 48_000.0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &rate) == noErr, rate.isFinite, rate >= 8_000.0 else {
            return 48_000.0
        }
        return rate
    }

    public func isAggregateDevice(deviceID: UInt32) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rawType: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &rawType) == noErr else {
            return false
        }
        return rawType == kAudioDeviceTransportTypeAggregate
    }

    // MARK: - Real-Time Hardware & Volume Listeners

    public func startObserving(onChange: @escaping @Sendable () -> Void) {
        stopObserving()
        lock.lock()
        changeHandler = onChange
        lock.unlock()

        let systemSelectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice
        ]
        for selector in systemSelectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self else { return }
                self.rebindDefaultDeviceListeners()
                self.notifyChange()
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, listenerQueue, block) == noErr {
                lock.lock()
                systemListenerBlocks.append((addr, block))
                lock.unlock()
            }
        }
        rebindDefaultDeviceListeners()
    }

    public func stopObserving() {
        lock.lock()
        let sys = systemListenerBlocks
        let devs = observedDeviceIDs
        systemListenerBlocks.removeAll()
        observedDeviceIDs.removeAll()
        changeHandler = nil
        lock.unlock()

        for (addr, block) in sys {
            var mutableAddr = addr
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &mutableAddr, listenerQueue, block)
        }
        for (devID, addr, block) in devs {
            var mutableAddr = addr
            AudioObjectRemovePropertyListenerBlock(devID, &mutableAddr, listenerQueue, block)
        }
    }

    private func rebindDefaultDeviceListeners() {
        lock.lock()
        let existing = observedDeviceIDs
        observedDeviceIDs.removeAll()
        lock.unlock()

        for (devID, addr, block) in existing {
            var mutableAddr = addr
            AudioObjectRemovePropertyListenerBlock(devID, &mutableAddr, listenerQueue, block)
        }

        if let outID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) {
            attachDeviceListeners(deviceID: outID, scope: kAudioDevicePropertyScopeOutput)
        }
        if let inID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) {
            attachDeviceListeners(deviceID: inID, scope: kAudioDevicePropertyScopeInput)
        }
    }

    private func attachDeviceListeners(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            kAudioDevicePropertyVolumeScalar,
            kAudioDevicePropertyMute
        ]
        for selector in selectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.notifyChange()
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &addr, listenerQueue, block) == noErr {
                lock.lock()
                observedDeviceIDs.append((deviceID, addr, block))
                lock.unlock()
            }
        }
    }

    private func notifyChange() {
        lock.lock()
        let handler = changeHandler
        lock.unlock()
        handler?()
    }

    // MARK: - Low-Level CoreAudio Property Helpers

    private func readDefaultDeviceID(selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private func setDefaultDevice(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutableID = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &mutableID) == noErr
    }

    private func readAllAudioDeviceIDs() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0
        else { return [] }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }
        return ids
    }

    private func streamChannelCount(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0
        else { return 0 }

        let rawPtr = UnsafeMutableRawPointer.allocate(byteCount: Int(dataSize), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawPtr.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &dataSize, rawPtr) == noErr else {
            return 0
        }
        let bufferList = rawPtr.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private func readStringProperty(objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &cfStr)
        guard status == noErr, let value = cfStr?.takeRetainedValue() else { return nil }
        return value as String
    }

    private func readTransportType(deviceID: AudioDeviceID) -> AudioTransportType {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rawType: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &rawType) == noErr else {
            return .other
        }
        switch rawType {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeAirPlay: return .airPlay
        case kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI: return .displayPortHDMI
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return .virtual
        default: return .other
        }
    }

    private func volumeAddress(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress? {
        var virtualMain = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualMain) {
            return virtualMain
        }
        for channel: UInt32 in [0, 1, 2] {
            var scalar = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: channel
            )
            if AudioObjectHasProperty(deviceID, &scalar) {
                return scalar
            }
        }
        return nil
    }

    private func canSetVolume(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        guard var addr = volumeAddress(deviceID: deviceID, scope: scope) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr else { return false }
        return settable.boolValue
    }

    private func readVolume(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Float? {
        guard var addr = volumeAddress(deviceID: deviceID, scope: scope) else { return nil }
        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr else { return nil }
        return min(1, max(0, vol))
    }

    private func setVolume(_ volume: Float, deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        guard var addr = volumeAddress(deviceID: deviceID, scope: scope) else { return false }
        var mutableVol = Float32(min(1, max(0, volume)))
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &mutableVol) == noErr
    }

    private func readMute(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        for channel: UInt32 in [0, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: channel
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
                return muted != 0
            }
        }
        return false
    }

    private func canSetMute(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        for channel: UInt32 in [0, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: channel
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue {
                return true
            }
        }
        return false
    }

    private func setMute(_ muted: Bool, deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        for channel: UInt32 in [0, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: channel
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue else { continue }
            var val: UInt32 = muted ? 1 : 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &val) == noErr {
                return true
            }
        }
        return false
    }
}
