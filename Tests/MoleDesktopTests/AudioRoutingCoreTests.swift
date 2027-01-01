import CoreAudio
import XCTest
@testable import MoleDesktopCore

final class AudioRoutingCoreTests: XCTestCase {

    // MARK: - 1. MultiOutputVolumeMixer Proportional Scaling, Zero Recovery & Individual Mute

    func testMultiOutputVolumeMixerProportionalScalingAndZeroRecovery() {
        var mixer = MultiOutputVolumeMixer(members: [
            .init(uid: "speakers", volume: 0.80, isMuted: false, canControlVolume: true, canControlMute: true),
            .init(uid: "airpods", volume: 0.40, isMuted: false, canControlVolume: true, canControlMute: true),
            .init(uid: "hdmi-dac", volume: 1.00, isMuted: false, canControlVolume: false, canControlMute: false)
        ])

        // Initial master equals peak of controllable members (0.80), weights are 1.0 and 0.5
        XCTAssertEqual(mixer.masterVolume, 0.80, accuracy: 0.001)
        XCTAssertFalse(mixer.isMasterMuted)

        // Scale master down to 0.50 -> speakers=0.50, airpods=0.25, hdmi-dac excluded from HW targets
        let scaledDown = mixer.setMasterVolume(0.50)
        XCTAssertEqual(scaledDown["speakers"] ?? -1, 0.50, accuracy: 0.001)
        XCTAssertEqual(scaledDown["airpods"] ?? -1, 0.25, accuracy: 0.001)
        XCTAssertNil(scaledDown["hdmi-dac"])

        // Drag master all the way to 0.0 -> both controllable outputs reach 0.0
        let zeroTargets = mixer.setMasterVolume(0.0)
        XCTAssertEqual(zeroTargets["speakers"] ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(zeroTargets["airpods"] ?? -1, 0.0, accuracy: 0.0001)

        // Raise master back up to 0.60 -> relative 2:1 loudness ratio MUST be preserved (0.60 vs 0.30)!
        let recovered = mixer.setMasterVolume(0.60)
        XCTAssertEqual(recovered["speakers"] ?? -1, 0.60, accuracy: 0.001)
        XCTAssertEqual(recovered["airpods"] ?? -1, 0.30, accuracy: 0.001)

        // Individual adjustment on airpods to 0.90 refreshes master to 0.90 and weights to (0.6667, 1.0)
        let appliedAirPods = mixer.setDeviceVolume(uid: "airpods", volume: 0.90)
        XCTAssertEqual(appliedAirPods ?? -1, 0.90, accuracy: 0.001)
        XCTAssertEqual(mixer.masterVolume, 0.90, accuracy: 0.001)

        let rescaled = mixer.setMasterVolume(0.45)
        XCTAssertEqual(rescaled["airpods"] ?? -1, 0.45, accuracy: 0.001)
        XCTAssertEqual(rescaled["speakers"] ?? -1, 0.30, accuracy: 0.002)

        // Individual mute vs master mute semantics
        XCTAssertEqual(mixer.setDeviceMuted(uid: "speakers", muted: true), true)
        XCTAssertFalse(mixer.isMasterMuted, "Master mute should stay false while another member is unmuted")
        XCTAssertEqual(mixer.setDeviceMuted(uid: "airpods", muted: true), true)
        XCTAssertTrue(mixer.isMasterMuted, "Master mute becomes true when all muteable members are muted")

        // Raising master volume automatically unmutes master
        _ = mixer.setMasterVolume(0.50)
        XCTAssertFalse(mixer.isMasterMuted)
        XCTAssertEqual(mixer.mutesByUID["speakers"], false)
        XCTAssertEqual(mixer.mutesByUID["airpods"], false)

        // Non-controllable device mutations return nil safely
        XCTAssertNil(mixer.setDeviceVolume(uid: "hdmi-dac", volume: 0.2))
        XCTAssertNil(mixer.setDeviceMuted(uid: "hdmi-dac", muted: true))
    }

    // MARK: - 2. RealtimeAudioDSP Exact Impulse Delay, Smooth Gain Ramp & 200% Soft Limiter

    func testRealtimeDSPExactImpulseDelayOffset() {
        let sampleRate = 48_000.0
        let delayMs = 25.0 // exact 1200 frames @ 48kHz
        let expectedOffset = 1_200
        let dsp = RealtimeAudioDSPProcessor(sampleRate: sampleRate, maxDelayMs: 350)
        dsp.gain = 1.0
        dsp.isMuted = false
        dsp.setDelayMs(delayMs)
        XCTAssertEqual(dsp.delayFrames, expectedOffset)
        XCTAssertGreaterThan(dsp.ringCapacityFrames, expectedOffset)

        let totalFrames = 2_048
        var input = [Float](repeating: 0, count: totalFrames * 2)
        // Unit impulse at frame 0 (L = 0.5, R = -0.25) — safely below 0.92 limiter knee
        input[0] = 0.5
        input[1] = -0.25

        var output = [Float](repeating: 0, count: totalFrames * 2)
        input.withUnsafeBufferPointer { inPtr in
            output.withUnsafeMutableBufferPointer { outPtr in
                dsp.processInterleaved(
                    input: inPtr.baseAddress,
                    inputChannels: 2,
                    output: outPtr.baseAddress!,
                    outputChannels: 2,
                    frameCount: totalFrames
                )
            }
        }

        // Verify exact impulse arrival at frame `expectedOffset` and silence everywhere else
        for frame in 0..<totalFrames {
            let l = output[frame * 2]
            let r = output[frame * 2 + 1]
            if frame == expectedOffset {
                XCTAssertEqual(l, 0.5, accuracy: 0.0001, "Left impulse must arrive at exact frame \(expectedOffset)")
                XCTAssertEqual(r, -0.25, accuracy: 0.0001, "Right impulse must arrive at exact frame \(expectedOffset)")
            } else {
                XCTAssertEqual(l, 0.0, accuracy: 0.0001, "Unexpected non-zero left sample at frame \(frame)")
                XCTAssertEqual(r, 0.0, accuracy: 0.0001, "Unexpected non-zero right sample at frame \(frame)")
            }
        }

        // Also verify 300 ms at 96 kHz (28,800 frames)
        let dsp96 = RealtimeAudioDSPProcessor(sampleRate: 96_000.0, maxDelayMs: 350)
        dsp96.setDelayMs(300.0)
        XCTAssertEqual(dsp96.delayFrames, 28_800)
        XCTAssertGreaterThan(dsp96.ringCapacityFrames, 28_800)
    }

    func testRealtimeDSPSmoothGainRampAndMuteHasNoStepClick() {
        let sampleRate = 48_000.0
        let dsp = RealtimeAudioDSPProcessor(sampleRate: sampleRate)
        dsp.gain = 1.0
        dsp.isMuted = false
        dsp.setDelayMs(0)

        // Feed constant DC = 0.5 so output amplitude directly reveals gain trajectory
        let blockFrames = 1_024
        let input = [Float](repeating: 0.5, count: blockFrames * 2)
        var out1 = [Float](repeating: 0, count: blockFrames * 2)

        input.withUnsafeBufferPointer { inPtr in
            out1.withUnsafeMutableBufferPointer { outPtr in
                dsp.processInterleaved(input: inPtr.baseAddress, inputChannels: 2, output: outPtr.baseAddress!, outputChannels: 2, frameCount: blockFrames)
            }
        }
        XCTAssertEqual(out1[(blockFrames - 1) * 2], 0.5, accuracy: 0.001)

        // Now mute abruptly -> ~10ms ramp (480 frames @ 48kHz) must smoothly descend without any abrupt click
        dsp.isMuted = true
        var out2 = [Float](repeating: 0, count: blockFrames * 2)
        input.withUnsafeBufferPointer { inPtr in
            out2.withUnsafeMutableBufferPointer { outPtr in
                dsp.processInterleaved(input: inPtr.baseAddress, inputChannels: 2, output: outPtr.baseAddress!, outputChannels: 2, frameCount: blockFrames)
            }
        }

        // First sample after mute must still be near 0.5 (smooth start, not instant 0.0 pop!)
        XCTAssertGreaterThan(out2[0], 0.48)
        // Mid-ramp (~240 frames) should be roughly halfway
        XCTAssertEqual(out2[240 * 2], 0.25, accuracy: 0.03)
        // After > 480 frames, output must reach exact 0.0
        XCTAssertEqual(out2[600 * 2], 0.0, accuracy: 0.0001)

        // Verify adjacent sample-to-sample delta never exceeds linear ramp step
        var maxDelta: Float = 0
        for f in 1..<blockFrames {
            let delta = abs(out2[f * 2] - out2[(f - 1) * 2])
            maxDelta = max(maxDelta, delta)
        }
        XCTAssertLessThan(maxDelta, 0.005, "Gain ramp must avoid sudden click discontinuities")
    }

    func testRealtimeDSP200PercentSoftLimiterPreventsClippingAndNaN() {
        // Pure scalar limiter checks
        XCTAssertEqual(RealtimeAudioDSPProcessor.softLimitSample(0.5), 0.5, accuracy: 0.00001)
        XCTAssertEqual(RealtimeAudioDSPProcessor.softLimitSample(-0.92), -0.92, accuracy: 0.00001)
        let midKnee = RealtimeAudioDSPProcessor.softLimitSample(1.00)
        XCTAssertGreaterThan(midKnee, 0.92)
        XCTAssertLessThan(midKnee, 0.995)
        XCTAssertLessThan(RealtimeAudioDSPProcessor.softLimitSample(2.0), 1.0)
        XCTAssertGreaterThan(RealtimeAudioDSPProcessor.softLimitSample(2.0), 0.92)
        XCTAssertGreaterThan(RealtimeAudioDSPProcessor.softLimitSample(-2.0), -1.0)
        XCTAssertEqual(RealtimeAudioDSPProcessor.softLimitSample(.nan), 0.0)
        XCTAssertEqual(RealtimeAudioDSPProcessor.softLimitSample(.infinity), 0.0)
        XCTAssertEqual(RealtimeAudioDSPProcessor.softLimitSample(-.infinity), 0.0)

        // Full 200% gain block over full-scale sine + NaN/Inf poison samples
        let dsp = RealtimeAudioDSPProcessor(sampleRate: 48_000.0)
        dsp.gain = 2.0
        dsp.isMuted = false

        let frames = 1_024
        var inLeft = [Float](repeating: 0, count: frames)
        var inRight = [Float](repeating: 0, count: frames)
        for i in 0..<frames {
            inLeft[i] = sinf(Float(i) * 0.1)
            inRight[i] = cosf(Float(i) * 0.1)
        }
        inLeft[100] = .nan
        inRight[200] = .infinity
        inLeft[300] = -.infinity

        var outLeft = [Float](repeating: 0, count: frames)
        var outRight = [Float](repeating: 0, count: frames)

        inLeft.withUnsafeBufferPointer { il in
            inRight.withUnsafeBufferPointer { ir in
                outLeft.withUnsafeMutableBufferPointer { ol in
                    outRight.withUnsafeMutableBufferPointer { or in
                        dsp.processPlanar(
                            inputLeft: il.baseAddress,
                            inputRight: ir.baseAddress,
                            outputLeft: ol.baseAddress,
                            outputRight: or.baseAddress,
                            frameCount: frames
                        )
                    }
                }
            }
        }

        for i in 0..<frames {
            XCTAssertTrue(outLeft[i].isFinite, "Output left must never be NaN/Inf at \(i)")
            XCTAssertTrue(outRight[i].isFinite, "Output right must never be NaN/Inf at \(i)")
            XCTAssertLessThanOrEqual(abs(outLeft[i]), 1.0, "Soft limiter must prevent hard clip overflow")
            XCTAssertLessThanOrEqual(abs(outRight[i]), 1.0, "Soft limiter must prevent hard clip overflow")
        }
    }

    func testRealtimeDSPDynamicDelayCrossfadeAndCoreAudioBufferListBridge() {
        let dsp = RealtimeAudioDSPProcessor(sampleRate: 48_000.0)
        dsp.gain = 1.0
        dsp.setDelayMs(10.0)

        let frames = 512
        var inInterleaved = [Float](repeating: 0.4, count: frames * 2)
        var outInterleaved = [Float](repeating: 0, count: frames * 2)

        inInterleaved.withUnsafeMutableBufferPointer { inBuf in
            outInterleaved.withUnsafeMutableBufferPointer { outBuf in
                var inList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(frames * 2 * MemoryLayout<Float>.size),
                        mData: inBuf.baseAddress
                    )
                )
                var outList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(frames * 2 * MemoryLayout<Float>.size),
                        mData: outBuf.baseAddress
                    )
                )

                // First block at 10ms delay
                RealtimeAudioDSPProcessor.processCoreAudioBuffers(rawState: dsp.rawState, inputList: &inList, outputList: &outList)
                // Dynamically jump delay to 120ms -> triggers click-free crossfade
                dsp.setDelayMs(120.0)
                RealtimeAudioDSPProcessor.processCoreAudioBuffers(rawState: dsp.rawState, inputList: &inList, outputList: &outList)
            }
        }

        XCTAssertTrue(outInterleaved.allSatisfy { $0.isFinite && abs($0) <= 1.0 })
    }

    // MARK: - 3. Orphan Aggregate Detection, Fallback Selection & Stacked Composition

    func testOrphanAggregateDetectionAndStackedComposition() {
        let managedUID = MultiOutputAudioService.managedAggregateUID
        XCTAssertEqual(managedUID, "fit.mole.MoleDesktop.multi-output")

        // Orphan detection
        XCTAssertTrue(MultiOutputAudioService.isOrphanedMoleAggregate(uid: managedUID, managedDeviceID: nil, candidateDeviceID: 42))
        XCTAssertTrue(MultiOutputAudioService.isOrphanedMoleAggregate(uid: managedUID, managedDeviceID: 99, candidateDeviceID: 42))
        XCTAssertFalse(MultiOutputAudioService.isOrphanedMoleAggregate(uid: managedUID, managedDeviceID: 42, candidateDeviceID: 42))
        XCTAssertFalse(MultiOutputAudioService.isOrphanedMoleAggregate(uid: "BuiltInSpeakerDevice", managedDeviceID: nil, candidateDeviceID: 12))

        // Best fallback restoration never selects the managed aggregate
        let devices: [AudioDeviceInfo] = [
            AudioDeviceInfo(id: 1, uid: managedUID, name: "Mole Multi-Output", isOutput: true, isInput: false, isDefaultOutput: true, isDefaultInput: false, transportType: .virtual, isAggregate: true, isMoleManagedAggregate: true),
            AudioDeviceInfo(id: 2, uid: "airpods-uid", name: "AirPods Pro", isOutput: true, isInput: false, isDefaultOutput: false, isDefaultInput: false, transportType: .bluetooth),
            AudioDeviceInfo(id: 3, uid: "builtin-uid", name: "MacBook Pro Speakers", isOutput: true, isInput: false, isDefaultOutput: false, isDefaultInput: false, transportType: .builtIn)
        ]

        XCTAssertEqual(
            MultiOutputAudioService.selectBestFallbackOutputUID(preferredUID: "airpods-uid", availablePhysicalDevices: devices),
            "airpods-uid"
        )
        XCTAssertEqual(
            MultiOutputAudioService.selectBestFallbackOutputUID(preferredUID: managedUID, availablePhysicalDevices: devices),
            "builtin-uid"
        )
        XCTAssertEqual(
            MultiOutputAudioService.selectBestFallbackOutputUID(preferredUID: "disconnected-uid", availablePhysicalDevices: devices),
            "builtin-uid"
        )

        // Stacked composition requires >= 2 devices and sets master clock + secondary drift compensation
        XCTAssertNil(MultiOutputAudioService.makeStackedAggregateDescription(memberUIDs: ["builtin-uid"]))
        let dict = MultiOutputAudioService.makeStackedAggregateDescription(memberUIDs: ["builtin-uid", "airpods-uid", "builtin-uid"])
        XCTAssertNotNil(dict)
        XCTAssertEqual(dict?[kAudioAggregateDeviceUIDKey] as? String, managedUID)
        XCTAssertEqual(dict?[kAudioAggregateDeviceNameKey] as? String, MultiOutputAudioService.managedAggregateName)
        XCTAssertEqual(dict?[kAudioAggregateDeviceIsStackedKey] as? Int, 1)
        XCTAssertEqual(dict?[kAudioAggregateDeviceIsPrivateKey] as? Int, 0)
        XCTAssertEqual(dict?[kAudioAggregateDeviceMainSubDeviceKey] as? String, "builtin-uid")

        let subs = dict?[kAudioAggregateDeviceSubDeviceListKey] as? [[String: Any]]
        XCTAssertEqual(subs?.count, 2)
        XCTAssertEqual(subs?[0][kAudioSubDeviceUIDKey] as? String, "builtin-uid")
        XCTAssertEqual(subs?[0][kAudioSubDeviceDriftCompensationKey] as? Int, 0)
        XCTAssertEqual(subs?[1][kAudioSubDeviceUIDKey] as? String, "airpods-uid")
        XCTAssertEqual(subs?[1][kAudioSubDeviceDriftCompensationKey] as? Int, 1)
    }

    // MARK: - 4. Self-PID Exclusion & Strict Opt-In Process Tap Gate

    func testSelfPIDExclusionAndStrictOptInGate() {
        let selfPID: Int32 = 8888
        let filtered = ProcessAudioRoutingService.filterExcludedPIDs([-1, 0, 123, selfPID, 456], selfPID: selfPID)
        XCTAssertEqual(filtered, [123, 456])

        let customRule = PerAppAudioRule(bundleID: "com.netease.163music", displayName: "网易云音乐", volume: 0.65)
        let rules = [customRule.bundleID: customRule]

        // When enhanced engine is OFF, Process Tap MUST NEVER activate even if rules or delays exist
        XCTAssertFalse(
            ProcessAudioRoutingService.requiresActiveProcessTap(
                enhancedEngineEnabled: false,
                rules: rules,
                activeAppBundleIDs: ["com.netease.163music"],
                multiOutputEnabled: true,
                multiOutputUIDs: ["a", "b"],
                deviceDelaysMs: ["a": 140]
            )
        )

        // When opted-in with matching active app rule -> true
        XCTAssertTrue(
            ProcessAudioRoutingService.requiresActiveProcessTap(
                enhancedEngineEnabled: true,
                rules: rules,
                activeAppBundleIDs: ["com.netease.163music"],
                multiOutputEnabled: false,
                multiOutputUIDs: [],
                deviceDelaysMs: [:]
            )
        )

        // When opted-in with multi-output non-zero delay -> true
        XCTAssertTrue(
            ProcessAudioRoutingService.requiresActiveProcessTap(
                enhancedEngineEnabled: true,
                rules: [:],
                activeAppBundleIDs: [],
                multiOutputEnabled: true,
                multiOutputUIDs: ["speakers", "airpods"],
                deviceDelaysMs: ["speakers": 145]
            )
        )

        // When opted-in with no matching active app rule and 0ms delays -> false (zero overhead!)
        XCTAssertFalse(
            ProcessAudioRoutingService.requiresActiveProcessTap(
                enhancedEngineEnabled: true,
                rules: rules,
                activeAppBundleIDs: ["com.apple.Safari"],
                multiOutputEnabled: true,
                multiOutputUIDs: ["speakers", "airpods"],
                deviceDelaysMs: [:]
            )
        )
    }

    // MARK: - 5. Bundle-ID Rule Persistence & Legacy HUDPreferences Migration

    @MainActor
    func testAudioRoutingPersistenceAndLegacyHUDPreferencesMigration() throws {
        let suiteName = "com.moledesktop.tests.audiorouting.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 1. Legacy v2 JSON without `audioRouting` key must decode cleanly with defaults intact
        let legacyJSON = """
        {
          "schemaVersion": 2,
          "materialStyle": "solid",
          "boldPanelText": true,
          "openAnimationStyle": "fade",
          "hoverToOpenEnabled": true,
          "sideBySideDetailsEnabled": true,
          "rememberLastDetailEnabled": true,
          "moduleOrder": ["audioControl", "hardwareMetrics"],
          "enabledModules": ["audioControl", "hardwareMetrics"],
          "quickActionColumns": 3,
          "quickActionTileHeight": "standard",
          "quickActionOrder": ["keepScreenAwake"],
          "enabledQuickActions": ["keepScreenAwake"],
          "blockPointerDuringKeyboardClean": false,
          "temperatureUnit": "celsius",
          "cadencePreset": "balanced",
          "keepBackgroundTrendHistory": true,
          "menuBarConfig": {
            "layout": "legacySingleLine",
            "legacyStyle": "diskFree",
            "colorizeByThreshold": true,
            "showKeepAwakeBadge": true,
            "showFanWhenActive": true,
            "thresholds": {
              "cpuWarningPercent": 70,
              "cpuCriticalPercent": 88,
              "memoryWarningPercent": 78,
              "memoryCriticalPercent": 90,
              "tempWarningCelsius": 75,
              "tempCriticalCelsius": 90
            }
          }
        }
        """
        defaults.set(Data(legacyJSON.utf8), forKey: HUDPreferencesStore.storageKey)

        let store = HUDPreferencesStore(defaults: defaults)
        XCTAssertEqual(store.materialStyle, .solid, "Legacy explicit material choice must be preserved")
        XCTAssertEqual(store.audioRouting, .default, "Missing audioRouting key must migrate cleanly to defaults")
        XCTAssertFalse(store.audioRouting.enhancedAudioEngineEnabled)

        // 2. Persist multi-output members, ms delays (clamped), enhanced flag, and per-app Bundle ID rules
        store.audioRouting = AudioRoutingPreferences(
            multiOutputEnabled: true,
            multiOutputDeviceUIDs: ["builtin-speakers", "airpods-pro", "builtin-speakers"],
            deviceDelayMsByUID: ["builtin-speakers": 145, "airpods-pro": 999, "zero-dev": 0],
            enhancedAudioEngineEnabled: true,
            perAppRulesByBundleID: [
                "com.netease.163music": PerAppAudioRule(
                    bundleID: "com.netease.163music",
                    displayName: "网易云音乐",
                    volume: 0.72,
                    isMuted: false,
                    preferredOutputUID: "builtin-speakers"
                ),
                "com.colliderli.iina": PerAppAudioRule(
                    bundleID: "com.colliderli.iina",
                    displayName: "IINA",
                    volume: 2.8, // must clamp to 2.0
                    isMuted: false,
                    preferredOutputUID: nil
                ),
                "com.transparent.noop": PerAppAudioRule(
                    bundleID: "com.transparent.noop",
                    displayName: "Noop",
                    volume: 1.0,
                    isMuted: false,
                    preferredOutputUID: nil
                )
            ]
        )

        let reloaded = HUDPreferencesStore(defaults: defaults)
        XCTAssertTrue(reloaded.audioRouting.multiOutputEnabled)
        XCTAssertEqual(reloaded.audioRouting.multiOutputDeviceUIDs, ["builtin-speakers", "airpods-pro"])
        XCTAssertEqual(reloaded.audioRouting.delayMs(for: "builtin-speakers"), 145)
        XCTAssertEqual(reloaded.audioRouting.delayMs(for: "airpods-pro"), 300, "Delays above 300ms must clamp")
        XCTAssertEqual(reloaded.audioRouting.delayMs(for: "zero-dev"), 0)
        XCTAssertTrue(reloaded.audioRouting.enhancedAudioEngineEnabled)
        XCTAssertEqual(reloaded.audioRouting.perAppRulesByBundleID.count, 2, "Default no-op 100% rule should be pruned")
        XCTAssertEqual(reloaded.audioRouting.perAppRulesByBundleID["com.netease.163music"]?.preferredOutputUID, "builtin-speakers")
        XCTAssertEqual(reloaded.audioRouting.perAppRulesByBundleID["com.colliderli.iina"]?.volume ?? 0, 2.0, accuracy: 0.001)
    }

    // MARK: - 6. Read-Only CoreAudio Active Audio Process Enumeration Smoke Test (Zero TCC Prompts)

    func testReadOnlyActiveAudioProcessEnumerationSmokeTest() {
        let service = ProcessAudioRoutingService()
        let apps = service.enumerateActiveAudioApps(includeIdleRegisteredClients: true)
        let myPID = getpid()

        for app in apps {
            XCTAssertFalse(app.bundleID.isEmpty)
            XCTAssertFalse(app.displayName.isEmpty)
            XCTAssertFalse(app.pids.contains(myPID), "Self PID must NEVER appear in active audio app list")
        }
        // Verify zero process taps were touched
        XCTAssertEqual(service.activeTapCount(), 0)
    }
}
