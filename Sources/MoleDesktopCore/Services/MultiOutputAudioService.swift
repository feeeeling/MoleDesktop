import CoreAudio
import Foundation

// MARK: - Pure Testable Proportional Multi-Output Volume Mixer

/// Pure-function proportional volume & mute controller for Multi-Output device groups.
///
/// Tracks each controllable member's relative loudness weight so dragging the master volume
/// slider scales every member proportionally—even when dragged down to `0%` and back up.
public struct MultiOutputVolumeMixer: Sendable, Equatable {
    public struct MemberState: Sendable, Equatable, Identifiable {
        public let uid: String
        public var volume: Float
        public var isMuted: Bool
        public var canControlVolume: Bool
        public var canControlMute: Bool
        /// Relative loudness weight in `0.0...1.0` preserved across master-volume drags (including 0 -> non-zero).
        public var weight: Float

        public var id: String { uid }

        public init(
            uid: String,
            volume: Float,
            isMuted: Bool = false,
            canControlVolume: Bool = true,
            canControlMute: Bool = true,
            weight: Float? = nil
        ) {
            let clampedVol = min(1, max(0, volume.isFinite ? volume : 0))
            self.uid = uid
            self.volume = clampedVol
            self.isMuted = isMuted
            self.canControlVolume = canControlVolume
            self.canControlMute = canControlMute
            self.weight = min(1, max(0, weight ?? 1.0))
        }
    }

    public private(set) var members: [MemberState]
    public private(set) var masterVolume: Float
    public private(set) var isMasterMuted: Bool

    public init(members: [MemberState] = []) {
        self.members = members
        self.masterVolume = 0.5
        self.isMasterMuted = false
        recomputeMasterAndWeightsFromCurrentVolumes()
    }

    public var volumesByUID: [String: Float] {
        Dictionary(uniqueKeysWithValues: members.map { ($0.uid, $0.volume) })
    }

    public var mutesByUID: [String: Bool] {
        Dictionary(uniqueKeysWithValues: members.map { ($0.uid, $0.isMuted) })
    }

    /// Rebuilds member list while preserving existing relative weights for surviving UIDs.
    public mutating func syncMembers(_ incoming: [MemberState]) {
        let existingWeights = Dictionary(uniqueKeysWithValues: members.map { ($0.uid, $0.weight) })
        self.members = incoming.map { item in
            var copy = item
            if let preserved = existingWeights[item.uid] {
                copy.weight = preserved
            }
            return copy
        }
        recomputeMasterAndWeightsFromCurrentVolumes()
    }

    /// Scales all controllable member volumes proportionally to `newMaster` (`0.0...1.0`).
    /// Preserves each member's relative loudness weight even when `newMaster == 0`.
    /// Returns `[uid: targetVolume]` for all hardware-controllable devices.
    @discardableResult
    public mutating func setMasterVolume(_ newMaster: Float) -> [String: Float] {
        let clamped = min(1, max(0, newMaster.isFinite ? newMaster : 0))
        masterVolume = clamped

        if clamped > 0.001 && isMasterMuted {
            isMasterMuted = false
            for idx in members.indices where members[idx].canControlMute {
                members[idx].isMuted = false
            }
        }

        // Ensure at least one controllable member has non-zero weight when raising volume from zero.
        let controllableIndices = members.indices.filter { members[$0].canControlVolume }
        let maxWeight = controllableIndices.map { members[$0].weight }.max() ?? 0
        if maxWeight <= 0.0001 {
            for idx in controllableIndices {
                members[idx].weight = 1.0
            }
        }

        var targets: [String: Float] = [:]
        for idx in controllableIndices {
            let scaled = min(1, max(0, clamped * members[idx].weight))
            members[idx].volume = scaled
            targets[members[idx].uid] = scaled
        }
        return targets
    }

    /// Adjusts a single member's volume and recalculates master readout & relative weights.
    /// Returns the clamped volume actually stored for `uid`, or `nil` if not found / not controllable.
    @discardableResult
    public mutating func setDeviceVolume(uid: String, volume: Float) -> Float? {
        guard let idx = members.firstIndex(where: { $0.uid == uid }) else { return nil }
        guard members[idx].canControlVolume else { return nil }
        let clamped = min(1, max(0, volume.isFinite ? volume : 0))
        members[idx].volume = clamped
        if clamped > 0.001 && members[idx].isMuted {
            members[idx].isMuted = false
        }
        recomputeMasterAndWeightsFromCurrentVolumes()
        return clamped
    }

    /// Toggles or sets mute state for an individual member device and updates master mute readout.
    @discardableResult
    public mutating func setDeviceMuted(uid: String, muted: Bool) -> Bool? {
        guard let idx = members.firstIndex(where: { $0.uid == uid }) else { return nil }
        guard members[idx].canControlMute else { return nil }
        members[idx].isMuted = muted
        recomputeMasterMuteFromMembers()
        return muted
    }

    /// Sets master mute across all mute-capable members.
    /// Returns `[uid: targetMuted]` to apply to hardware.
    @discardableResult
    public mutating func setMasterMuted(_ muted: Bool) -> [String: Bool] {
        isMasterMuted = muted
        var targets: [String: Bool] = [:]
        for idx in members.indices where members[idx].canControlMute {
            members[idx].isMuted = muted
            targets[members[idx].uid] = muted
        }
        return targets
    }

    private mutating func recomputeMasterAndWeightsFromCurrentVolumes() {
        let controllable = members.indices.filter { members[$0].canControlVolume }
        if controllable.isEmpty {
            masterVolume = members.first?.volume ?? 0.5
            recomputeMasterMuteFromMembers()
            return
        }

        let peak = controllable.map { members[$0].volume }.max() ?? 0
        masterVolume = peak

        if peak > 0.001 {
            for idx in controllable {
                members[idx].weight = min(1, max(0, members[idx].volume / peak))
            }
        } else {
            // Peak is zero: preserve existing non-zero weights if any, otherwise normalize equally to 1.0
            let existingPeakWeight = controllable.map { members[$0].weight }.max() ?? 0
            if existingPeakWeight <= 0.0001 {
                for idx in controllable {
                    members[idx].weight = 1.0
                }
            }
        }
        recomputeMasterMuteFromMembers()
    }

    private mutating func recomputeMasterMuteFromMembers() {
        let muteable = members.filter(\.canControlMute)
        guard !muteable.isEmpty else {
            isMasterMuted = false
            return
        }
        isMasterMuted = muteable.allSatisfy(\.isMuted)
    }
}

// MARK: - CoreAudio Driverless Multi-Output Aggregate Service

/// Manages native macOS CoreAudio stacked Multi-Output Aggregate Devices (`"fit.mole.MoleDesktop.multi-output"`)
/// with zero virtual drivers and zero special privacy permissions required.
///
/// Guarantees:
/// - Orphaned aggregate cleanup on startup (restores a healthy physical output before destroying stale aggregate).
/// - Synchronous restore-before-destroy on deactivation and `applicationWillTerminate()`.
/// - Live hot-plug resilience: dropping a disconnected Bluetooth/USB member rebuilds or gracefully degrades to single output.
public final class MultiOutputAudioService: @unchecked Sendable {
    public static let managedAggregateUID = "fit.mole.MoleDesktop.multi-output"
    public static let managedAggregateName = "Mole Multi-Output"

    private let audioControl: AudioControlService
    private let queue = DispatchQueue(label: "fit.mole.MoleDesktop.multioutput")
    private let lock = NSLock()

    private var activeAggregateID: AudioDeviceID?
    private var activeMemberUIDs: [String] = []
    private var previousDefaultOutputUID: String?
    private var mixer = MultiOutputVolumeMixer()
    private var lastNotice: String?

    private var changeHandler: (@Sendable (MultiOutputSessionState) -> Void)?
    private var listenerBlocks: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var isMutatingInternally = false

    public init(audioControl: AudioControlService = AudioControlService()) {
        self.audioControl = audioControl
    }

    deinit {
        stopObserving()
    }

    // MARK: - Pure Testable Helpers

    /// Identifies whether a discovered CoreAudio device is an orphaned Mole Multi-Output aggregate
    /// left behind by a previous abnormal exit.
    public static func isOrphanedMoleAggregate(
        uid: String,
        managedDeviceID: UInt32?,
        candidateDeviceID: UInt32
    ) -> Bool {
        guard uid == managedAggregateUID else { return false }
        if let managedDeviceID, managedDeviceID == candidateDeviceID {
            return false
        }
        return true
    }

    /// Selects the safest physical output device to restore when deactivating or cleaning up an orphan aggregate.
    public static func selectBestFallbackOutputUID(
        preferredUID: String?,
        availablePhysicalDevices: [AudioDeviceInfo]
    ) -> String? {
        let physical = availablePhysicalDevices.filter { !$0.isMoleManagedAggregate && $0.isOutput }
        if let preferredUID,
           preferredUID != managedAggregateUID,
           physical.contains(where: { $0.uid == preferredUID })
        {
            return preferredUID
        }
        if let builtIn = physical.first(where: { $0.transportType == .builtIn }) {
            return builtIn.uid
        }
        return physical.first?.uid
    }

    /// Builds the CoreAudio aggregate composition dictionary for a stacked Multi-Output device.
    public static func makeStackedAggregateDescription(
        memberUIDs: [String],
        uid: String = MultiOutputAudioService.managedAggregateUID,
        name: String = MultiOutputAudioService.managedAggregateName
    ) -> [String: Any]? {
        let uniqueUIDs = deduplicatePreservingOrder(memberUIDs).filter { $0 != uid && !$0.isEmpty }
        guard let clockMasterUID = uniqueUIDs.first, uniqueUIDs.count >= 2 else { return nil }

        let subDevices: [[String: Any]] = uniqueUIDs.enumerated().map { index, subUID in
            var dict: [String: Any] = [
                kAudioSubDeviceUIDKey: subUID
            ]
            if index > 0 {
                dict[kAudioSubDeviceDriftCompensationKey] = 1
                dict[kAudioSubDeviceDriftCompensationQualityKey] = Int(kAudioAggregateDriftCompensationHighQuality)
            } else {
                dict[kAudioSubDeviceDriftCompensationKey] = 0
            }
            return dict
        }

        return [
            kAudioAggregateDeviceUIDKey: uid,
            kAudioAggregateDeviceNameKey: name,
            kAudioAggregateDeviceIsPrivateKey: 0,
            kAudioAggregateDeviceIsStackedKey: 1,
            kAudioAggregateDeviceMainSubDeviceKey: clockMasterUID,
            kAudioAggregateDeviceSubDeviceListKey: subDevices
        ]
    }

    private static func deduplicatePreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    // MARK: - Current Snapshot

    public func currentState() -> MultiOutputSessionState {
        lock.lock()
        let state = buildStateLocked()
        lock.unlock()
        return state
    }

    private func buildStateLocked() -> MultiOutputSessionState {
        MultiOutputSessionState(
            isActive: activeAggregateID != nil && activeMemberUIDs.count >= 2,
            aggregateDeviceID: activeAggregateID,
            memberUIDs: activeMemberUIDs,
            clockMasterUID: activeMemberUIDs.first,
            masterVolume: mixer.masterVolume,
            isMasterMuted: mixer.isMasterMuted,
            deviceVolumesByUID: mixer.volumesByUID,
            deviceMutesByUID: mixer.mutesByUID,
            lastNotice: lastNotice
        )
    }

    // MARK: - Startup Orphan Cleanup

    /// Scans CoreAudio for any leftover `"fit.mole.MoleDesktop.multi-output"` aggregate from a crash or
    /// abnormal termination, restores a healthy physical output first, and safely destroys the orphan.
    @discardableResult
    public func cleanupOrphanedAggregateIfNeeded(preferredRestoreUID: String? = nil) -> Bool {
        let snapshot = audioControl.readSnapshot()
        lock.lock()
        let ownedID = activeAggregateID
        lock.unlock()

        let orphans = snapshot.outputDevices.filter { dev in
            Self.isOrphanedMoleAggregate(uid: dev.uid, managedDeviceID: ownedID, candidateDeviceID: dev.id)
        }
        guard !orphans.isEmpty else { return false }

        let currentDefaultUID = snapshot.defaultOutputDevice?.uid
        if currentDefaultUID == Self.managedAggregateUID,
           let fallbackUID = Self.selectBestFallbackOutputUID(
               preferredUID: preferredRestoreUID,
               availablePhysicalDevices: snapshot.physicalOutputDevices
           )
        {
            _ = audioControl.setDefaultOutputDevice(uid: fallbackUID)
        }

        var cleanedAny = false
        for orphan in orphans {
            let status = AudioHardwareDestroyAggregateDevice(orphan.id)
            if status == noErr {
                cleanedAny = true
            }
        }
        return cleanedAny
    }

    // MARK: - Activation, Reconfiguration & Safe Teardown

    /// Activates or updates the stacked Multi-Output aggregate with the requested physical device UIDs.
    /// Requires at least 2 currently connected physical output devices.
    @discardableResult
    public func activate(memberUIDs requestedUIDs: [String]) -> MultiOutputSessionState {
        let snapshot = audioControl.readSnapshot()
        let physicalByUID = Dictionary(uniqueKeysWithValues: snapshot.physicalOutputDevices.map { ($0.uid, $0) })

        let resolvedUIDs = Self.deduplicatePreservingOrder(requestedUIDs).filter { physicalByUID[$0] != nil }
        guard resolvedUIDs.count >= 2 else {
            let state = deactivate(restoreFallbackUID: resolvedUIDs.first)
            return state
        }

        lock.lock()
        let alreadyMatching = (activeAggregateID != nil && activeMemberUIDs == resolvedUIDs)
        let currentAggID = activeAggregateID
        if previousDefaultOutputUID == nil {
            if let currentDefault = snapshot.defaultOutputDevice, !currentDefault.isMoleManagedAggregate {
                previousDefaultOutputUID = currentDefault.uid
            } else {
                previousDefaultOutputUID = resolvedUIDs.first
            }
        }
        let savedPrevUID = previousDefaultOutputUID
        isMutatingInternally = true
        lock.unlock()

        defer {
            lock.lock()
            isMutatingInternally = false
            lock.unlock()
        }

        if alreadyMatching, let aggID = currentAggID {
            // Ensure system default still points to our managed aggregate and sync hardware volumes
            if audioControl.defaultOutputDeviceUID() != Self.managedAggregateUID {
                _ = audioControl.setDefaultOutputDevice(aggID)
            }
            refreshHardwareVolumesIntoMixer(memberUIDs: resolvedUIDs)
            return notifyAndReturnCurrentState()
        }

        // Destroy any existing Mole aggregate safely (switch temporarily to primary physical device first so audio never glitches to dead ID)
        if let primaryUID = resolvedUIDs.first {
            _ = audioControl.setDefaultOutputDevice(uid: primaryUID)
        }
        destroyAnyExistingManagedAggregates(excluding: nil)

        guard let description = Self.makeStackedAggregateDescription(memberUIDs: resolvedUIDs) else {
            return notifyAndReturnCurrentState()
        }

        var newAggID = AudioDeviceID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &newAggID)
        guard status == noErr, newAggID != kAudioObjectUnknown else {
            // Restore previous default if creation failed
            if let savedPrevUID {
                _ = audioControl.setDefaultOutputDevice(uid: savedPrevUID)
            }
            lock.lock()
            activeAggregateID = nil
            activeMemberUIDs = []
            lastNotice = "CoreAudio failed to create Multi-Output (\(status))"
            lock.unlock()
            return notifyAndReturnCurrentState()
        }

        // Switch system default output to our new stacked Multi-Output device
        _ = audioControl.setDefaultOutputDevice(newAggID)

        lock.lock()
        activeAggregateID = newAggID
        activeMemberUIDs = resolvedUIDs
        lastNotice = nil
        lock.unlock()

        refreshHardwareVolumesIntoMixer(memberUIDs: resolvedUIDs)
        return notifyAndReturnCurrentState()
    }

    /// Safely deactivates Multi-Output: ALWAYS restores a valid physical default output device BEFORE
    /// destroying the aggregate device so the user is never stranded without sound.
    @discardableResult
    public func deactivate(restoreFallbackUID: String? = nil) -> MultiOutputSessionState {
        lock.lock()
        isMutatingInternally = true
        let savedPrevUID = previousDefaultOutputUID
        let oldAggID = activeAggregateID
        activeAggregateID = nil
        activeMemberUIDs = []
        previousDefaultOutputUID = nil
        lastNotice = nil
        lock.unlock()

        defer {
            lock.lock()
            isMutatingInternally = false
            lock.unlock()
        }

        let snapshot = audioControl.readSnapshot()
        let preferredRestore = restoreFallbackUID ?? savedPrevUID
        if let restoreUID = Self.selectBestFallbackOutputUID(
            preferredUID: preferredRestore,
            availablePhysicalDevices: snapshot.physicalOutputDevices
        ) {
            _ = audioControl.setDefaultOutputDevice(uid: restoreUID)
        }

        if let oldAggID {
            _ = AudioHardwareDestroyAggregateDevice(oldAggID)
        }
        destroyAnyExistingManagedAggregates(excluding: nil)

        return notifyAndReturnCurrentState()
    }

    /// Synchronous termination hook invoked from `applicationWillTerminate()`.
    /// Guaranteed to restore the previous physical output BEFORE destroying the aggregate.
    public func teardownOnTerminate() {
        stopObserving()
        _ = deactivate()
    }

    // MARK: - Master & Per-Device Hardware Volume / Mute Controls

    @discardableResult
    public func setMasterVolume(_ volume: Float) -> MultiOutputSessionState {
        lock.lock()
        let targets = mixer.setMasterVolume(volume)
        let memberUIDs = activeMemberUIDs
        let unmutedAll = !mixer.isMasterMuted
        lock.unlock()

        for (uid, targetVol) in targets {
            if let devID = audioControl.deviceID(forUID: uid) {
                _ = audioControl.setOutputVolume(targetVol, deviceID: devID)
                if unmutedAll && targetVol > 0.001 {
                    _ = audioControl.setOutputMuted(false, deviceID: devID)
                }
            }
        }
        _ = memberUIDs
        return notifyAndReturnCurrentState()
    }

    @discardableResult
    public func setMasterMuted(_ muted: Bool) -> MultiOutputSessionState {
        lock.lock()
        let targets = mixer.setMasterMuted(muted)
        lock.unlock()

        for (uid, targetMuted) in targets {
            if let devID = audioControl.deviceID(forUID: uid) {
                _ = audioControl.setOutputMuted(targetMuted, deviceID: devID)
            }
        }
        return notifyAndReturnCurrentState()
    }

    @discardableResult
    public func setDeviceVolume(uid: String, volume: Float) -> MultiOutputSessionState {
        if let devID = audioControl.deviceID(forUID: uid) {
            _ = audioControl.setOutputVolume(volume, deviceID: devID)
        }
        lock.lock()
        _ = mixer.setDeviceVolume(uid: uid, volume: volume)
        lock.unlock()
        return notifyAndReturnCurrentState()
    }

    @discardableResult
    public func setDeviceMuted(uid: String, muted: Bool) -> MultiOutputSessionState {
        if let devID = audioControl.deviceID(forUID: uid) {
            _ = audioControl.setOutputMuted(muted, deviceID: devID)
        }
        lock.lock()
        _ = mixer.setDeviceMuted(uid: uid, muted: muted)
        lock.unlock()
        return notifyAndReturnCurrentState()
    }

    public func syncFromHardware() -> MultiOutputSessionState {
        lock.lock()
        let members = activeMemberUIDs
        lock.unlock()
        guard !members.isEmpty else { return currentState() }
        refreshHardwareVolumesIntoMixer(memberUIDs: members)
        return currentState()
    }

    // MARK: - Hot-Plug & Default Device Observers

    public func startObserving(onChange: @escaping @Sendable (MultiOutputSessionState) -> Void) {
        stopObserving()
        lock.lock()
        changeHandler = onChange
        lock.unlock()

        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice
        ]
        for selector in selectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.handleHardwareTopologyChanged(selector: selector)
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block) == noErr {
                lock.lock()
                listenerBlocks.append((addr, block))
                lock.unlock()
            }
        }
    }

    public func stopObserving() {
        lock.lock()
        let blocks = listenerBlocks
        listenerBlocks.removeAll()
        changeHandler = nil
        lock.unlock()

        for (addr, block) in blocks {
            var mutableAddr = addr
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &mutableAddr, queue, block)
        }
    }

    private func handleHardwareTopologyChanged(selector: AudioObjectPropertySelector) {
        lock.lock()
        let internalMutation = isMutatingInternally
        let isActive = activeAggregateID != nil
        let trackedMembers = activeMemberUIDs
        lock.unlock()

        guard !internalMutation, isActive else { return }

        if selector == kAudioHardwarePropertyDevices {
            let snapshot = audioControl.readSnapshot()
            let availableUIDs = Set(snapshot.physicalOutputDevices.map(\.uid))
            let surviving = trackedMembers.filter { availableUIDs.contains($0) }

            if surviving.count != trackedMembers.count {
                if surviving.count >= 2 {
                    _ = activate(memberUIDs: surviving)
                } else {
                    // Gracefully degrade to the last surviving physical output and destroy aggregate
                    _ = deactivate(restoreFallbackUID: surviving.first)
                }
            }
        } else if selector == kAudioHardwarePropertyDefaultOutputDevice {
            // If user switched default output externally in macOS System Settings / Control Center,
            // gracefully stand down our multi-output aggregate without fighting the user.
            if let currentDefaultUID = audioControl.defaultOutputDeviceUID(),
               currentDefaultUID != Self.managedAggregateUID
            {
                _ = deactivate(restoreFallbackUID: currentDefaultUID)
            }
        }
    }

    // MARK: - Private Helpers

    private func refreshHardwareVolumesIntoMixer(memberUIDs: [String]) {
        let snapshot = audioControl.readSnapshot()
        let byUID = Dictionary(uniqueKeysWithValues: snapshot.physicalOutputDevices.map { ($0.uid, $0) })
        let memberStates: [MultiOutputVolumeMixer.MemberState] = memberUIDs.compactMap { uid in
            guard let dev = byUID[uid] else { return nil }
            return MultiOutputVolumeMixer.MemberState(
                uid: dev.uid,
                volume: dev.volume,
                isMuted: dev.isMuted,
                canControlVolume: dev.canControlVolume,
                canControlMute: dev.canControlMute
            )
        }
        lock.lock()
        mixer.syncMembers(memberStates)
        lock.unlock()
    }

    private func destroyAnyExistingManagedAggregates(excluding keepID: AudioDeviceID?) {
        let snapshot = audioControl.readSnapshot()
        for dev in snapshot.outputDevices where dev.uid == Self.managedAggregateUID {
            if let keepID, dev.id == keepID { continue }
            _ = AudioHardwareDestroyAggregateDevice(dev.id)
        }
    }

    @discardableResult
    private func notifyAndReturnCurrentState() -> MultiOutputSessionState {
        lock.lock()
        let state = buildStateLocked()
        let handler = changeHandler
        lock.unlock()
        handler?(state)
        return state
    }
}
