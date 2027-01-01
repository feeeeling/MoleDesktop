import AppKit
import CoreAudio
import Foundation

/// On-demand macOS 14.2+ CoreAudio Process Tap engine for:
/// 1. Read-only enumeration of active audio-producing apps (never triggers TCC prompt, always excludes self PID).
/// 2. Per-application 0%–200% soft-limited volume, mute, and dedicated output routing (`CATapDescription`).
/// 3. Multi-output millisecond anti-echo delay alignment (0–300 ms per device) with lock-free zero-allocation DSP.
///
/// Strict Zero-Disturbance Opt-In Policy:
/// - `AudioHardwareCreateProcessTap` is NEVER called on launch or while `enhancedAudioEngineEnabled == false`.
/// - `teardownAllTaps()` / `teardownOnTerminate()` synchronously stops IOProcs, destroys private aggregate devices,
///   and destroys all process taps so zero applications remain muted on exit.
public final class ProcessAudioRoutingService: @unchecked Sendable {
    private final class ActiveTapStream {
        let key: String
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioDeviceID
        var ioProcID: AudioDeviceIOProcID?
        let dsp: RealtimeAudioDSPProcessor
        let targetOutputUID: String
        let signature: String

        init(
            key: String,
            tapID: AudioObjectID,
            aggregateDeviceID: AudioDeviceID,
            ioProcID: AudioDeviceIOProcID?,
            dsp: RealtimeAudioDSPProcessor,
            targetOutputUID: String,
            signature: String
        ) {
            self.key = key
            self.tapID = tapID
            self.aggregateDeviceID = aggregateDeviceID
            self.ioProcID = ioProcID
            self.dsp = dsp
            self.targetOutputUID = targetOutputUID
            self.signature = signature
        }
    }

    private let audioControl: AudioControlService
    private let lock = NSLock()
    private var activeStreams: [String: ActiveTapStream] = [:]
    private var permissionState: AudioTapPermissionState = .notRequested

    public init(audioControl: AudioControlService = AudioControlService()) {
        self.audioControl = audioControl
        if #unavailable(macOS 14.2) {
            self.permissionState = .unsupportedOS
        }
    }

    deinit {
        teardownAllTaps()
    }

    // MARK: - Pure Testable Policy Helpers

    public static var isProcessTapSupportedOS: Bool {
        if #available(macOS 14.2, *) {
            return true
        }
        return false
    }

    /// Excludes invalid PIDs (<= 0) and MoleDesktop's own PID to prevent acoustic feedback howling.
    public static func filterExcludedPIDs(_ pids: [Int32], selfPID: Int32 = getpid()) -> [Int32] {
        pids.filter { $0 > 0 && $0 != selfPID }
    }

    /// Pure opt-in decision gate: determines whether any Process Tap should be instantiated.
    public static func requiresActiveProcessTap(
        enhancedEngineEnabled: Bool,
        rules: [String: PerAppAudioRule],
        activeAppBundleIDs: Set<String>,
        multiOutputEnabled: Bool,
        multiOutputUIDs: [String],
        deviceDelaysMs: [String: Int]
    ) -> Bool {
        guard enhancedEngineEnabled, isProcessTapSupportedOS else { return false }

        let hasActiveAppRule = rules.values.contains { rule in
            rule.hasCustomEffect && activeAppBundleIDs.contains(rule.bundleID)
        }
        if hasActiveAppRule {
            return true
        }

        if multiOutputEnabled && multiOutputUIDs.count >= 2 {
            let hasDelay = multiOutputUIDs.contains { (deviceDelaysMs[$0] ?? 0) > 0 }
            if hasDelay {
                return true
            }
        }
        return false
    }

    public func currentPermissionState() -> AudioTapPermissionState {
        lock.lock()
        let state = permissionState
        lock.unlock()
        return state
    }

    public func activeTapCount() -> Int {
        lock.lock()
        let count = activeStreams.count
        lock.unlock()
        return count
    }

    // MARK: - Read-Only Active Audio Process Enumeration (Zero TCC Prompts)

    /// Queries CoreAudio HAL's `kAudioHardwarePropertyProcessObjectList` (pure read-only metadata).
    /// Excludes MoleDesktop's own process ID and groups helper subprocesses by application Bundle ID.
    public func enumerateActiveAudioApps(includeIdleRegisteredClients: Bool = false) -> [ActiveAudioAppInfo] {
        let selfPID = getpid()
        let processObjects = readAllProcessObjectIDs()
        guard !processObjects.isEmpty else { return [] }

        struct Accumulator {
            var bundleID: String
            var displayName: String
            var pids: [Int32]
            var objectIDs: [AudioObjectID]
            var isRunningOutput: Bool
            var bundlePath: String?
        }

        var grouped: [String: Accumulator] = [:]

        for objID in processObjects {
            guard let pid = readProcessPID(objectID: objID), pid > 0, pid != selfPID else { continue }
            let isRunningOut = readProcessBoolProperty(objectID: objID, selector: kAudioProcessPropertyIsRunningOutput)
            let isRunningAny = readProcessBoolProperty(objectID: objID, selector: kAudioProcessPropertyIsRunning)

            if !includeIdleRegisteredClients && !isRunningOut {
                continue
            }
            if includeIdleRegisteredClients && !isRunningOut && !isRunningAny {
                continue
            }

            let rawBundleID = readStringProperty(objectID: objID, selector: kAudioProcessPropertyBundleID)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let runningApp = NSRunningApplication(processIdentifier: pid)

            // Skip internal system audio daemons unless they are user-facing apps
            let resolvedBundleID: String
            if let bid = runningApp?.bundleIdentifier, !bid.isEmpty {
                resolvedBundleID = normalizeHelperBundleID(bid)
            } else if let raw = rawBundleID, !raw.isEmpty {
                resolvedBundleID = normalizeHelperBundleID(raw)
            } else {
                resolvedBundleID = "pid.\(pid)"
            }

            if resolvedBundleID == Bundle.main.bundleIdentifier {
                continue
            }

            let resolvedName: String = {
                if let appName = runningApp?.localizedName, !appName.isEmpty {
                    return appName
                }
                if let parentApp = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == resolvedBundleID }),
                   let name = parentApp.localizedName, !name.isEmpty
                {
                    return name
                }
                if let lastComponent = resolvedBundleID.split(separator: ".").last {
                    return String(lastComponent)
                }
                return "Process \(pid)"
            }()

            let bundlePath = runningApp?.bundleURL?.path
                ?? NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == resolvedBundleID })?.bundleURL?.path

            if var existing = grouped[resolvedBundleID] {
                if !existing.pids.contains(pid) { existing.pids.append(pid) }
                if !existing.objectIDs.contains(objID) { existing.objectIDs.append(objID) }
                existing.isRunningOutput = existing.isRunningOutput || isRunningOut
                if existing.bundlePath == nil { existing.bundlePath = bundlePath }
                grouped[resolvedBundleID] = existing
            } else {
                grouped[resolvedBundleID] = Accumulator(
                    bundleID: resolvedBundleID,
                    displayName: resolvedName,
                    pids: [pid],
                    objectIDs: [objID],
                    isRunningOutput: isRunningOut,
                    bundlePath: bundlePath
                )
            }
        }

        return grouped.values
            .map { acc in
                ActiveAudioAppInfo(
                    bundleID: acc.bundleID,
                    displayName: acc.displayName,
                    pids: acc.pids.sorted(),
                    processObjectIDs: acc.objectIDs.sorted(),
                    isRunningOutput: acc.isRunningOutput,
                    bundlePath: acc.bundlePath
                )
            }
            .sorted { lhs, rhs in
                if lhs.isRunningOutput != rhs.isRunningOutput {
                    return lhs.isRunningOutput && !rhs.isRunningOutput
                }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    // MARK: - Opt-In Tap Reconciliation & Real-Time DSP Synchronization

    /// Reconciles active CoreAudio Process Taps against current preferences, active audio apps, and output topology.
    ///
    /// - If `preferences.enhancedAudioEngineEnabled == false`, tears down ALL taps immediately and never calls
    ///   `AudioHardwareCreateProcessTap`.
    /// - Hot-updates volume/mute/delay parameters atomically without rebuilding taps whenever topology is unchanged.
    @discardableResult
    public func reconcileRouting(
        preferences: AudioRoutingPreferences,
        activeApps: [ActiveAudioAppInfo],
        defaultOutputUID: String?,
        multiOutputState: MultiOutputSessionState,
        availablePhysicalUIDs: Set<String>
    ) -> AudioTapPermissionState {
        guard Self.isProcessTapSupportedOS else {
            teardownAllTaps()
            lock.lock()
            permissionState = .unsupportedOS
            lock.unlock()
            return .unsupportedOS
        }

        guard preferences.enhancedAudioEngineEnabled else {
            teardownAllTaps()
            lock.lock()
            if case .active = permissionState {
                permissionState = .notRequested
            }
            lock.unlock()
            return currentPermissionState()
        }

        if #available(macOS 14.2, *) {
            return reconcileRoutingMacOS14_2(
                preferences: preferences,
                activeApps: activeApps,
                defaultOutputUID: defaultOutputUID,
                multiOutputState: multiOutputState,
                availablePhysicalUIDs: availablePhysicalUIDs
            )
        } else {
            return .unsupportedOS
        }
    }

    /// Lock-free hot-update for a running app's volume/mute without touching CoreAudio topology.
    public func updateLiveAppDSP(bundleID: String, volume: Float, isMuted: Bool) {
        let key = "app:\(bundleID)"
        lock.lock()
        let stream = activeStreams[key]
        lock.unlock()
        guard let stream else { return }
        stream.dsp.gain = PerAppAudioRule.clampVolume(volume)
        stream.dsp.isMuted = isMuted
    }

    /// Lock-free hot-update for a multi-output delayed device's delay (ms), gain, and mute.
    public func updateLiveMultiOutputDelayDSP(deviceUID: String, delayMs: Int, gain: Float? = nil, isMuted: Bool? = nil) {
        let key = "delay:\(deviceUID)"
        lock.lock()
        let stream = activeStreams[key]
        lock.unlock()
        guard let stream else { return }
        stream.dsp.setDelayMs(Double(AudioRoutingPreferences.clampDelayMs(delayMs)))
        if let gain {
            stream.dsp.gain = min(1.0, max(0.0, gain))
        }
        if let isMuted {
            stream.dsp.isMuted = isMuted
        }
    }

    /// Synchronously stops every IOProc, destroys every private aggregate device, and destroys every Process Tap.
    /// Safe to call multiple times and mandatory during `applicationWillTerminate()`.
    public func teardownAllTaps() {
        lock.lock()
        let streams = Array(activeStreams.values)
        activeStreams.removeAll()
        lock.unlock()

        for stream in streams {
            teardownSingleStream(stream)
        }
    }

    public func teardownOnTerminate() {
        teardownAllTaps()
    }

    // MARK: - macOS 14.2+ Process Tap Pipeline

    @available(macOS 14.2, *)
    private func reconcileRoutingMacOS14_2(
        preferences: AudioRoutingPreferences,
        activeApps: [ActiveAudioAppInfo],
        defaultOutputUID: String?,
        multiOutputState: MultiOutputSessionState,
        availablePhysicalUIDs: Set<String>
    ) -> AudioTapPermissionState {
        var desiredKeys = Set<String>()
        var individuallyTappedObjectIDs: [AudioObjectID] = []
        var encounteredError: OSStatus?

        // 1. Per-application taps for active apps with custom rules
        for app in activeApps {
            guard let rule = preferences.perAppRulesByBundleID[app.bundleID], rule.hasCustomEffect else {
                continue
            }
            guard !app.processObjectIDs.isEmpty else { continue }

            let targetUID: String? = {
                if let pref = rule.preferredOutputUID, availablePhysicalUIDs.contains(pref) {
                    return pref
                }
                if multiOutputState.isActive {
                    return MultiOutputAudioService.managedAggregateUID
                }
                return defaultOutputUID
            }()

            guard let resolvedTargetUID = targetUID, !resolvedTargetUID.isEmpty else { continue }

            let key = "app:\(app.bundleID)"
            desiredKeys.insert(key)
            individuallyTappedObjectIDs.append(contentsOf: app.processObjectIDs)

            let signature = "app|\(app.bundleID)|\(app.processObjectIDs.map(String.init).joined(separator: ","))|\(resolvedTargetUID)"
            let delayMs = preferences.delayMs(for: resolvedTargetUID)

            lock.lock()
            let existing = activeStreams[key]
            lock.unlock()

            if let existing, existing.signature == signature {
                existing.dsp.gain = rule.volume
                existing.dsp.isMuted = rule.isMuted
                existing.dsp.setDelayMs(Double(delayMs))
                continue
            }

            if let existing {
                removeAndTeardownStream(key: key, stream: existing)
            }

            let result = createPerAppTapStream(
                key: key,
                bundleID: app.bundleID,
                processObjectIDs: app.processObjectIDs,
                targetOutputUID: resolvedTargetUID,
                signature: signature,
                initialGain: rule.volume,
                initialMuted: rule.isMuted,
                initialDelayMs: delayMs
            )
            switch result {
            case .success(let stream):
                lock.lock()
                activeStreams[key] = stream
                lock.unlock()
            case .failure(let err):
                encounteredError = err.status
            }
        }

        // 2. Multi-output anti-echo delay alignment streams (only when multi-output has >= 1 non-zero delay)
        let activeMembers = multiOutputState.memberUIDs.filter { availablePhysicalUIDs.contains($0) }
        let needsDelayAlignment = multiOutputState.isActive
            && activeMembers.count >= 2
            && preferences.hasAnyNonZeroDelay(for: activeMembers)

        if needsDelayAlignment {
            var excludedObjIDs = Set<AudioObjectID>(individuallyTappedObjectIDs)
            if let selfObjID = translatePIDToProcessObject(pid: getpid()) {
                excludedObjIDs.insert(selfObjID)
            }
            let sortedExcluded = excludedObjIDs.sorted()
            let excludedSig = sortedExcluded.map(String.init).joined(separator: ",")

            for memberUID in activeMembers {
                let key = "delay:\(memberUID)"
                desiredKeys.insert(key)

                let delayMs = preferences.delayMs(for: memberUID)
                let memberVol = multiOutputState.deviceVolumesByUID[memberUID] ?? multiOutputState.masterVolume
                let memberMuted = multiOutputState.deviceMutesByUID[memberUID] ?? multiOutputState.isMasterMuted
                let canHardwareVol = audioControl.deviceID(forUID: memberUID)
                    .map { audioControl.canControlOutputVolume(deviceID: $0) } ?? true
                // Apply software gain directly for devices lacking hardware volume (e.g. HDMI/DAC);
                // hardware-volume devices stay unity (1.0) so hardware slider controls loudness without double attenuation.
                let softwareGain: Float = canHardwareVol ? 1.0 : memberVol
                let softwareMuted: Bool = canHardwareVol ? false : memberMuted

                let signature = "delay|\(memberUID)|\(excludedSig)"

                lock.lock()
                let existing = activeStreams[key]
                lock.unlock()

                if let existing, existing.signature == signature {
                    existing.dsp.setDelayMs(Double(delayMs))
                    existing.dsp.gain = softwareGain
                    existing.dsp.isMuted = softwareMuted
                    continue
                }

                if let existing {
                    removeAndTeardownStream(key: key, stream: existing)
                }

                let result = createGlobalDelayTapStream(
                    key: key,
                    targetOutputUID: memberUID,
                    excludedProcessObjectIDs: sortedExcluded,
                    signature: signature,
                    initialGain: softwareGain,
                    initialMuted: softwareMuted,
                    initialDelayMs: delayMs
                )
                switch result {
                case .success(let stream):
                    lock.lock()
                    activeStreams[key] = stream
                    lock.unlock()
                case .failure(let err):
                    encounteredError = err.status
                }
            }
        }

        // 3. Teardown any stale streams whose app exited or rule was removed
        lock.lock()
        let staleKeys = activeStreams.keys.filter { !desiredKeys.contains($0) }
        var staleStreams: [ActiveTapStream] = []
        for k in staleKeys {
            if let s = activeStreams.removeValue(forKey: k) {
                staleStreams.append(s)
            }
        }
        let hasActiveStreams = !activeStreams.isEmpty
        lock.unlock()

        for stream in staleStreams {
            teardownSingleStream(stream)
        }

        // 4. Update permission state
        lock.lock()
        if let err = encounteredError, !hasActiveStreams {
            permissionState = .denied(detail: Self.describeTapError(err))
        } else {
            permissionState = .active
        }
        let finalState = permissionState
        lock.unlock()
        return finalState
    }

    @available(macOS 14.2, *)
    private func createPerAppTapStream(
        key: String,
        bundleID: String,
        processObjectIDs: [AudioObjectID],
        targetOutputUID: String,
        signature: String,
        initialGain: Float,
        initialMuted: Bool,
        initialDelayMs: Int
    ) -> Result<ActiveTapStream, OSStatusError> {
        let tapDesc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        tapDesc.name = "Mole App Tap (\(bundleID))"
        tapDesc.muteBehavior = .mutedWhenTapped
        tapDesc.isPrivate = true

        return instantiateTapStream(
            key: key,
            tapDescription: tapDesc,
            targetOutputUID: targetOutputUID,
            signature: signature,
            initialGain: initialGain,
            initialMuted: initialMuted,
            initialDelayMs: initialDelayMs
        )
    }

    @available(macOS 14.2, *)
    private func createGlobalDelayTapStream(
        key: String,
        targetOutputUID: String,
        excludedProcessObjectIDs: [AudioObjectID],
        signature: String,
        initialGain: Float,
        initialMuted: Bool,
        initialDelayMs: Int
    ) -> Result<ActiveTapStream, OSStatusError> {
        let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: excludedProcessObjectIDs)
        tapDesc.name = "Mole Delay Tap (\(targetOutputUID))"
        tapDesc.muteBehavior = .mutedWhenTapped
        tapDesc.isPrivate = true

        return instantiateTapStream(
            key: key,
            tapDescription: tapDesc,
            targetOutputUID: targetOutputUID,
            signature: signature,
            initialGain: initialGain,
            initialMuted: initialMuted,
            initialDelayMs: initialDelayMs
        )
    }

    @available(macOS 14.2, *)
    private func instantiateTapStream(
        key: String,
        tapDescription: CATapDescription,
        targetOutputUID: String,
        signature: String,
        initialGain: Float,
        initialMuted: Bool,
        initialDelayMs: Int
    ) -> Result<ActiveTapStream, OSStatusError> {
        var tapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &tapID)
        guard tapStatus == noErr, tapID != kAudioObjectUnknown else {
            return .failure(OSStatusError(status: tapStatus))
        }

        let tapUID = readStringProperty(objectID: tapID, selector: kAudioTapPropertyUID) ?? tapDescription.uuid.uuidString
        let targetSampleRate: Double = {
            if let tapRate = readTapSampleRate(tapID: tapID) {
                return tapRate
            }
            if let devID = audioControl.deviceID(forUID: targetOutputUID) {
                return audioControl.readNominalSampleRate(deviceID: devID)
            }
            return 48_000.0
        }()

        let aggUID = "fit.mole.MoleDesktop.tap-agg.\(UUID().uuidString)"
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mole Private Tap Route",
            kAudioAggregateDeviceUIDKey: aggUID,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceTapAutoStartKey: 1,
            kAudioAggregateDeviceMainSubDeviceKey: targetOutputUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: targetOutputUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: 1
                ]
            ]
        ]

        var aggDeviceID = AudioDeviceID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggDeviceID)
        guard aggStatus == noErr, aggDeviceID != kAudioObjectUnknown else {
            _ = AudioHardwareDestroyProcessTap(tapID)
            return .failure(OSStatusError(status: aggStatus))
        }

        let dsp = RealtimeAudioDSPProcessor(sampleRate: targetSampleRate)
        dsp.gain = initialGain
        dsp.isMuted = initialMuted
        dsp.setDelayMs(Double(initialDelayMs))

        // Capture ONLY raw C OpaquePointer inside the real-time AudioDeviceIOBlock:
        // zero Swift ARC, zero heap allocations, zero locks on the audio render thread.
        let rawDSPState = dsp.rawState
        var ioProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggDeviceID, nil) { _, inInputData, _, outOutputData, _ in
            RealtimeAudioDSPProcessor.processCoreAudioBuffers(
                rawState: rawDSPState,
                inputList: inInputData,
                outputList: outOutputData
            )
        }
        guard ioStatus == noErr, let createdIOProc = ioProcID else {
            _ = AudioHardwareDestroyAggregateDevice(aggDeviceID)
            _ = AudioHardwareDestroyProcessTap(tapID)
            return .failure(OSStatusError(status: ioStatus))
        }

        let startStatus = AudioDeviceStart(aggDeviceID, createdIOProc)
        guard startStatus == noErr else {
            _ = AudioDeviceDestroyIOProcID(aggDeviceID, createdIOProc)
            _ = AudioHardwareDestroyAggregateDevice(aggDeviceID)
            _ = AudioHardwareDestroyProcessTap(tapID)
            return .failure(OSStatusError(status: startStatus))
        }

        return .success(
            ActiveTapStream(
                key: key,
                tapID: tapID,
                aggregateDeviceID: aggDeviceID,
                ioProcID: createdIOProc,
                dsp: dsp,
                targetOutputUID: targetOutputUID,
                signature: signature
            )
        )
    }

    private func removeAndTeardownStream(key: String, stream: ActiveTapStream) {
        lock.lock()
        activeStreams.removeValue(forKey: key)
        lock.unlock()
        teardownSingleStream(stream)
    }

    private func teardownSingleStream(_ stream: ActiveTapStream) {
        if let ioProcID = stream.ioProcID {
            _ = AudioDeviceStop(stream.aggregateDeviceID, ioProcID)
            _ = AudioDeviceDestroyIOProcID(stream.aggregateDeviceID, ioProcID)
            stream.ioProcID = nil
        }
        _ = AudioHardwareDestroyAggregateDevice(stream.aggregateDeviceID)
        if #available(macOS 14.2, *) {
            _ = AudioHardwareDestroyProcessTap(stream.tapID)
        }
    }

    // MARK: - Low-Level CoreAudio Process Object Queries

    private func readAllProcessObjectIDs() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0
        else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }
        return ids
    }

    private func translatePIDToProcessObject(pid: pid_t) -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutablePID = pid
        var objectID = AudioObjectID(kAudioObjectUnknown)
        var outSize = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            UInt32(MemoryLayout<pid_t>.size),
            &mutablePID,
            &outSize,
            &objectID
        )
        guard status == noErr, objectID != kAudioObjectUnknown else { return nil }
        return objectID
    }

    private func readProcessPID(objectID: AudioObjectID) -> Int32? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &pid) == noErr else { return nil }
        return pid
    }

    private func readProcessBoolProperty(objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    private func readStringProperty(objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &cfStr) == noErr,
              let retained = cfStr?.takeRetainedValue()
        else { return nil }
        return retained as String
    }

    private func readTapSampleRate(tapID: AudioObjectID) -> Double? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &asbd) == noErr,
              asbd.mSampleRate.isFinite, asbd.mSampleRate >= 8_000.0
        else { return nil }
        return asbd.mSampleRate
    }

    private func normalizeHelperBundleID(_ raw: String) -> String {
        let suffixes = [
            ".helper.renderer",
            ".helper.gpu",
            ".helper.plugin",
            ".helper",
            ".WebContent",
            ".Networking"
        ]
        for suffix in suffixes {
            if raw.hasSuffix(suffix) && raw.count > suffix.count {
                return String(raw.dropLast(suffix.count))
            }
        }
        return raw
    }

    private static func describeTapError(_ status: OSStatus) -> String {
        switch status {
        case OSStatus(kAudioHardwareIllegalOperationError):
            return "System Audio Recording permission required (CoreAudio illegal operation)"
        default:
            return "System Audio Recording unavailable (OSStatus \(status))"
        }
    }

    private struct OSStatusError: Error {
        let status: OSStatus
    }
}
