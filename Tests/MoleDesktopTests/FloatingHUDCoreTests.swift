import XCTest
@testable import MoleDesktopCore

final class FloatingHUDCoreTests: XCTestCase {

    // MARK: - 1. HUDPreferencesStore Persistence, Ordering & Legacy Migration

    @MainActor
    func testHUDPreferencesPersistenceMigrationAndOrdering() {
        let suiteName = "com.moledesktop.tests.hudprefs.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Seed legacy v1.1 menu bar preference before first HUDPreferencesStore launch
        defaults.set(MenuBarMetricStyle.cpuAndMemory.rawValue, forKey: HUDPreferencesStore.legacyMenuBarStyleKey)

        let store = HUDPreferencesStore(defaults: defaults)
        XCTAssertEqual(HUDMaterialStyle.allCases, [.liquidGlass, .classicMaterial, .solid])
        XCTAssertEqual(store.materialStyle, .liquidGlass)
        XCTAssertEqual(store.snapshot.schemaVersion, HUDPreferencesSnapshot.currentSchemaVersion)
        XCTAssertEqual(store.menuBarConfig.legacyStyle, .cpuAndMemory)
        XCTAssertEqual(store.menuBarConfig.layout, .legacySingleLine)
        XCTAssertEqual(store.moduleOrder, HUDModuleID.defaultOrder)
        XCTAssertEqual(store.quickActionColumns, 3)
        XCTAssertEqual(store.temperatureUnit, .celsius)
        XCTAssertEqual(store.cadencePreset, .balanced)

        // Mutate preferences, reorder modules & quick actions, test column clamping
        store.materialStyle = .classicMaterial
        store.boldPanelText = true
        store.openAnimationStyle = .slide
        store.hoverToOpenEnabled = true
        store.sideBySideDetailsEnabled = false
        store.rememberLastDetailEnabled = false
        store.temperatureUnit = .fahrenheit
        store.cadencePreset = .responsive
        store.keepBackgroundTrendHistory = false
        store.blockPointerDuringKeyboardClean = true
        store.quickActionColumns = 99 // must clamp to 4
        XCTAssertEqual(store.quickActionColumns, 4)
        store.quickActionColumns = 1 // must clamp to 2
        XCTAssertEqual(store.quickActionColumns, 2)
        store.quickActionTileHeight = .compact

        store.setModuleEnabled(.audioControl, false)
        store.moveModule(.thermalAndFan, toIndex: 0)
        XCTAssertEqual(store.moduleOrder.first, .thermalAndFan)
        XCTAssertFalse(store.visibleModules.contains(.audioControl))

        store.menuBarConfig = MenuBarDisplayConfig(
            layout: .thermalAndFan,
            legacyStyle: .compactAll,
            colorizeByThreshold: true,
            showKeepAwakeBadge: false,
            showFanWhenActive: true
        )

        // Reload from persisted defaults and verify exact round-trip (schema v2 preserves explicit .classicMaterial)
        let reloaded = HUDPreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.materialStyle, .classicMaterial)
        XCTAssertTrue(reloaded.boldPanelText)
        XCTAssertEqual(reloaded.openAnimationStyle, .slide)
        XCTAssertTrue(reloaded.hoverToOpenEnabled)
        XCTAssertFalse(reloaded.sideBySideDetailsEnabled)
        XCTAssertFalse(reloaded.rememberLastDetailEnabled)
        XCTAssertEqual(reloaded.temperatureUnit, .fahrenheit)
        XCTAssertEqual(reloaded.cadencePreset, .responsive)
        XCTAssertFalse(reloaded.keepBackgroundTrendHistory)
        XCTAssertTrue(reloaded.blockPointerDuringKeyboardClean)
        XCTAssertEqual(reloaded.quickActionColumns, 2)
        XCTAssertEqual(reloaded.quickActionTileHeight, .compact)
        XCTAssertEqual(reloaded.moduleOrder.first, .thermalAndFan)
        XCTAssertFalse(reloaded.isModuleEnabled(.audioControl))
        XCTAssertEqual(reloaded.menuBarConfig.layout, .thermalAndFan)
        XCTAssertEqual(reloaded.menuBarConfig.legacyStyle, .compactAll)

        // Temperature unit formatting
        XCTAssertEqual(TemperatureUnit.celsius.format(45.2, decimals: 0), "45°C")
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(100.0, decimals: 0), "212°F")

        // Threshold severity
        let thresholds = MenuBarMetricThresholds()
        XCTAssertEqual(thresholds.severityForCPU(40), .normal)
        XCTAssertEqual(thresholds.severityForCPU(75), .warning)
        XCTAssertEqual(thresholds.severityForCPU(92), .critical)
        XCTAssertEqual(thresholds.severityForTemperature(80), .warning)
        XCTAssertEqual(thresholds.severityForTemperature(95), .critical)

        // Reset restores defaults cleanly
        reloaded.resetModuleOrder()
        XCTAssertEqual(reloaded.moduleOrder, HUDModuleID.defaultOrder)
        XCTAssertTrue(reloaded.isModuleEnabled(.audioControl))
    }

    // MARK: - 2. Dual-Frequency Cadence Schedule & 90-Point Ring Buffer

    func testDualFrequencyScheduleAnd90PointHistoryRingBuffer() {
        let fgResponsive = HUDTelemetryCadenceSchedule(
            preset: .responsive,
            foregroundConsumerCount: 1,
            keepBackgroundTrendHistory: false
        )
        XCTAssertTrue(fgResponsive.isForegroundActive)
        XCTAssertEqual(fgResponsive.pollingIntervalSeconds, 1.5, accuracy: 0.001)
        XCTAssertTrue(fgResponsive.shouldRecordTrendPoint)

        let bgEcoNoHistory = HUDTelemetryCadenceSchedule(
            preset: .eco,
            foregroundConsumerCount: 0,
            keepBackgroundTrendHistory: false
        )
        XCTAssertFalse(bgEcoNoHistory.isForegroundActive)
        XCTAssertEqual(bgEcoNoHistory.pollingIntervalSeconds, 10.0, accuracy: 0.001)
        XCTAssertFalse(bgEcoNoHistory.shouldRecordTrendPoint)

        let bgBalancedWithHistory = HUDTelemetryCadenceSchedule(
            preset: .balanced,
            foregroundConsumerCount: 0,
            keepBackgroundTrendHistory: true
        )
        XCTAssertEqual(bgBalancedWithHistory.pollingIntervalSeconds, 6.0, accuracy: 0.001)
        XCTAssertTrue(bgBalancedWithHistory.shouldRecordTrendPoint)

        // 90-point ring buffer eviction and clamping
        var history = HUDTelemetryHistory(capacity: 90)
        for i in 1...120 {
            history.record(
                HUDTelemetryPoint(
                    cpuPercent: Double(i),
                    gpuPercent: i == 50 ? -1.0 : Double(i % 100),
                    memoryPercent: 60.0,
                    networkRxBytesPerSec: Double(i * 1024),
                    networkTxBytesPerSec: Double(i * 512),
                    diskReadBytesPerSec: Double(i * 2048),
                    diskWriteBytesPerSec: Double(i * 1024),
                    peakTemperatureC: 40.0 + Double(i % 30)
                )
            )
        }
        XCTAssertEqual(history.cpu.count, 90)
        XCTAssertEqual(history.networkRxBps.count, 90)
        XCTAssertEqual(history.diskWriteBps.count, 90)
        XCTAssertEqual(history.peakTempC.count, 90)
        // Oldest 30 evicted -> first remaining sample is i = 31
        XCTAssertEqual(history.cpu.values.first ?? -1, 31.0, accuracy: 0.001)
        // Clamped at 100%
        XCTAssertEqual(history.cpu.values.last ?? -1, 100.0, accuracy: 0.001)
        // Negative GPU reading (-1.0) sanitized to 0, never negative
        XCTAssertTrue(history.gpu.values.allSatisfy { $0 >= 0 })
    }

    // MARK: - 3. Strict SMC Key Whitelist, Encoding & Safety Clamping

    func testSMCKeyWhitelistRejectsAllNonFanKeysAndClampsRPM() throws {
        // Allowed fan keys pass validation with valid payload sizes
        let validCases: [(String, [UInt8])] = [
            ("FS! ", [0x00, 0x01]),
            ("F0Md", [0x01]),
            ("F1Md", [0x00]),
            ("F0md", [0x01]),
            ("F3md", [0x00]),
            ("F0Tg", [0x00, 0x00, 0xFA, 0x44]), // flt 2000.0
            ("F2Tg", [0x1F, 0x40])               // fpe2 2000.0
        ]
        for (key, payload) in validCases {
            XCTAssertTrue(SMCKeySecurityPolicy.isWritableFanKey(key))
            XCTAssertNoThrow(try SMCKeySecurityPolicy.validateWrite(key: key, payloadBytes: payload))
        }

        // Disallowed SMC keys MUST be unconditionally rejected
        let forbiddenKeys = [
            "F0Ac", "F0Mn", "F0Mx", "FNum", // read-only fan keys
            "F4Md", "F4Tg", "F9Md",         // out-of-range fan indices
            "BCLM", "CH0B", "CH0C",         // battery charge-limit keys
            "PSTR", "TC0P", "Tp05", "#KEY", // power / thermal / metadata keys
            "LKSB", "MSLD", "F0", "F0MdX", ""
        ]
        for key in forbiddenKeys {
            XCTAssertFalse(SMCKeySecurityPolicy.isWritableFanKey(key), "Forbidden SMC key '\(key)' must never be whitelisted")
            XCTAssertThrowsError(try SMCKeySecurityPolicy.validateWrite(key: key, payloadBytes: [0x01])) { error in
                XCTAssertEqual(error as? SMCWriteSecurityError, .keyNotWhitelisted(key))
            }
        }

        // Wrong payload sizes on whitelisted keys MUST also be rejected
        XCTAssertThrowsError(try SMCKeySecurityPolicy.validateWrite(key: "F0Md", payloadBytes: [0x01, 0x02]))
        XCTAssertThrowsError(try SMCKeySecurityPolicy.validateWrite(key: "FS! ", payloadBytes: [0x01]))
        XCTAssertThrowsError(try SMCKeySecurityPolicy.validateWrite(key: "F0Tg", payloadBytes: [0x01]))

        // Safety RPM floor & allowFanStop gate
        XCTAssertEqual(SMCKeySecurityPolicy.clampTargetRPM(0, minRPM: 1200, maxRPM: 5000, allowFanStop: false), 1200)
        XCTAssertEqual(SMCKeySecurityPolicy.clampTargetRPM(500, minRPM: 1200, maxRPM: 5000, allowFanStop: false), 1200)
        XCTAssertEqual(SMCKeySecurityPolicy.clampTargetRPM(9999, minRPM: 1200, maxRPM: 5000, allowFanStop: false), 5000)
        XCTAssertEqual(SMCKeySecurityPolicy.clampTargetRPM(0, minRPM: 1200, maxRPM: 5000, allowFanStop: true), 0)
        XCTAssertEqual(SMCKeySecurityPolicy.clampTargetRPM(2500, minRPM: 1200, maxRPM: 5000, allowFanStop: false), 2500)

        // Apple Silicon `flt ` and Intel `fpe2` round-trip encoding/decoding
        let fltBytes = try XCTUnwrap(SMCKeyValue.encodeRPM(2450.0, dataType: "flt "))
        XCTAssertEqual(fltBytes.count, 4)
        XCTAssertEqual(SMCKeyValue.decodeNumeric(dataType: "flt ", bytes: fltBytes) ?? 0, 2450.0, accuracy: 0.1)

        let fpe2Bytes = try XCTUnwrap(SMCKeyValue.encodeRPM(2450.0, dataType: "fpe2"))
        XCTAssertEqual(fpe2Bytes.count, 2)
        XCTAssertEqual(SMCKeyValue.decodeNumeric(dataType: "fpe2", bytes: fpe2Bytes) ?? 0, 2450.0, accuracy: 0.5)

        // Helper argument validator rejects arbitrary commands or out-of-range fan indices
        let helperMgr = SMCFanHelperManager()
        XCTAssertNoThrow(try helperMgr.validateHelperArguments(["--auto"]))
        XCTAssertNoThrow(try helperMgr.validateHelperArguments(["--set", "0", "2400"]))
        XCTAssertNoThrow(try helperMgr.validateHelperArguments(["--set-batch", "0:2400", "1:2600"]))
        XCTAssertThrowsError(try helperMgr.validateHelperArguments(["--write-raw", "BCLM", "80"]))
        XCTAssertThrowsError(try helperMgr.validateHelperArguments(["--set", "5", "2400"]))
        XCTAssertThrowsError(try helperMgr.validateHelperArguments(["--set", "0", "99999"]))
    }

    func testSMCHelperPathSpaceFreeAtomicSudoersStagingAndBundlePriority() throws {
        // 1. Installed helper & sudoers paths MUST be completely space-free and reside in standard privileged locations
        XCTAssertNil(
            SMCFanHelperManager.installedHelperPath.rangeOfCharacter(from: .whitespacesAndNewlines),
            "installedHelperPath must not contain whitespace for safe sudoers rules"
        )
        XCTAssertTrue(
            SMCFanHelperManager.installedHelperPath.hasPrefix("/Library/PrivilegedHelperTools/"),
            "installedHelperPath must use Apple standard /Library/PrivilegedHelperTools/ directory"
        )
        XCTAssertEqual(
            SMCFanHelperManager.installedHelperPath,
            "/Library/PrivilegedHelperTools/fit.mole.MoleDesktop.smc-helper"
        )
        XCTAssertNil(
            SMCFanHelperManager.sudoersRulePath.rangeOfCharacter(from: .whitespacesAndNewlines),
            "sudoersRulePath must not contain whitespace"
        )
        XCTAssertTrue(SMCFanHelperManager.sudoersRulePath.hasPrefix("/etc/sudoers.d/"))

        // 2. Install script stages sudoers via mktemp, checks with visudo -cf BEFORE atomic mv, and cleans up via trap
        let script = try SMCFanHelperManager.buildInstallScript(
            sourceHelperPath: "/tmp/build dir/mole-smc-helper",
            username: "feeling"
        )
        XCTAssertTrue(script.contains("mktemp"), "Install script must stage sudoers to a temporary file")
        XCTAssertTrue(script.contains("trap cleanup EXIT"), "Install script must register cleanup trap")
        XCTAssertFalse(
            script.contains("> '\(SMCFanHelperManager.sudoersRulePath)'"),
            "Install script must NEVER write directly to /etc/sudoers.d/ prior to visudo validation"
        )

        let visudoRange = try XCTUnwrap(script.range(of: "/usr/sbin/visudo -cf \"$tmp_sudoers\""))
        let mvSudoersRange = try XCTUnwrap(script.range(of: "/bin/mv -f \"$tmp_sudoers\" '\(SMCFanHelperManager.sudoersRulePath)'"))
        XCTAssertLessThan(
            visudoRange.lowerBound,
            mvSudoersRange.lowerBound,
            "visudo -cf must validate temp file strictly BEFORE atomic mv into /etc/sudoers.d/"
        )

        // Verify invalid username is rejected
        XCTAssertThrowsError(try SMCFanHelperManager.buildInstallScript(sourceHelperPath: "/tmp/bin", username: "bad user; rm -rf /"))

        // 3. Validate the exact generated sudoers rule line syntax with real /usr/sbin/visudo -cf
        let tmpSudoersURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mole_test_sudoers_\(UUID().uuidString)")
        let sudoersLine = "feeling ALL=(root) NOPASSWD: \(SMCFanHelperManager.installedHelperPath)\n"
        try sudoersLine.write(to: tmpSudoersURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmpSudoersURL) }

        let visudoProc = Process()
        let visudoErr = Pipe()
        visudoProc.executableURL = URL(fileURLWithPath: "/usr/sbin/visudo")
        visudoProc.arguments = ["-cf", tmpSudoersURL.path]
        visudoProc.standardOutput = Pipe()
        visudoProc.standardError = visudoErr
        try visudoProc.run()
        visudoProc.waitUntilExit()
        XCTAssertEqual(
            visudoProc.terminationStatus,
            0,
            "Generated sudoers line must pass real visudo -cf syntax validation: \(String(data: visudoErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")"
        )

        // 4. Bundle-first precompiled helper resolution + version enforcement
        let mockResDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mole_mock_bundle_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: mockResDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: mockResDir) }

        let mgr = SMCFanHelperManager()
        XCTAssertNil(mgr.bundledHelperBinaryPath(resourceURL: mockResDir))

        let mockBin = mockResDir.appendingPathComponent(SMCFanHelperManager.bundledHelperResourceName)
        try "#!/bin/sh\necho '0.9.0'\n".write(to: mockBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockBin.path)
        XCTAssertNil(mgr.bundledHelperBinaryPath(resourceURL: mockResDir), "Mismatched bundled helper version must be ignored")

        try "#!/bin/sh\necho '\(SMCFanHelperManager.helperVersion)'\n".write(to: mockBin, atomically: true, encoding: .utf8)
        XCTAssertEqual(mgr.bundledHelperBinaryPath(resourceURL: mockResDir), mockBin.path)
    }

    // MARK: - 4. Custom Fan Curve Hysteresis Anti-Oscillation

    func testFanCurveRuleLinearPiecewiseAndHysteresis() {
        let rule = FanCurveRule(
            sensorID: FanCurveRule.cpuPeakSensorID,
            lowTempC: 50,
            highTempC: 90,
            minPercent: 20,
            maxPercent: 100,
            hysteresisC: 3.0
        )

        // Raw linear interpolation
        XCTAssertEqual(rule.rawTargetPercent(for: 40), 20.0, accuracy: 0.01)
        XCTAssertEqual(rule.rawTargetPercent(for: 70), 60.0, accuracy: 0.01)
        XCTAssertEqual(rule.rawTargetPercent(for: 95), 100.0, accuracy: 0.01)

        // Initial application always applies
        let initial = rule.evaluateWithHysteresis(currentTempC: 70, previousTargetPercent: nil, previousAppliedTempC: nil)
        XCTAssertTrue(initial.shouldApply)
        XCTAssertEqual(initial.targetPercent, 60.0, accuracy: 0.01)

        // Small temperature drop (70 -> 68.2, delta 1.8°C < 3.0°C hysteresis) MUST NOT ramp down (anti-hunting)
        let minorDrop = rule.evaluateWithHysteresis(
            currentTempC: 68.2,
            previousTargetPercent: initial.targetPercent,
            previousAppliedTempC: 70.0
        )
        XCTAssertFalse(minorDrop.shouldApply)
        XCTAssertEqual(minorDrop.targetPercent, 60.0, accuracy: 0.01)

        // Significant temperature drop (70 -> 65.5, delta 4.5°C >= 3.0°C hysteresis) ramps down cleanly
        let majorDrop = rule.evaluateWithHysteresis(
            currentTempC: 65.5,
            previousTargetPercent: initial.targetPercent,
            previousAppliedTempC: 70.0
        )
        XCTAssertTrue(majorDrop.shouldApply)
        XCTAssertLessThan(majorDrop.targetPercent, 60.0)

        // Temperature rise responds promptly
        let rise = rule.evaluateWithHysteresis(
            currentTempC: 75.0,
            previousTargetPercent: initial.targetPercent,
            previousAppliedTempC: 70.0
        )
        XCTAssertTrue(rise.shouldApply)
        XCTAssertEqual(rise.targetPercent, 70.0, accuracy: 0.01)

        // Piecewise custom points
        let stepRule = FanCurveRule(
            sensorID: FanCurveRule.gpuPeakSensorID,
            hysteresisC: 2.0,
            stepPoints: [
                FanCurvePoint(temperatureC: 45, speedPercent: 15),
                FanCurvePoint(temperatureC: 65, speedPercent: 55),
                FanCurvePoint(temperatureC: 85, speedPercent: 100)
            ]
        )
        XCTAssertEqual(stepRule.rawTargetPercent(for: 55), 35.0, accuracy: 0.01)
        XCTAssertEqual(stepRule.rawTargetPercent(for: 75), 77.5, accuracy: 0.01)
    }

    // MARK: - 5. Process Termination Security Guardrails

    func testProcessTerminationSafetyGuardrails() {
        let myPID: Int32 = 4242
        let myUID: uid_t = 501

        // Invalid / kernel / init PIDs rejected
        XCTAssertEqual(
            ProcessMonitorService.validateTermination(pid: 0, uid: myUID, processName: "kernel_task", currentPID: myPID, currentUID: myUID),
            .invalidPID
        )
        XCTAssertEqual(
            ProcessMonitorService.validateTermination(pid: 1, uid: myUID, processName: "launchd", currentPID: myPID, currentUID: myUID),
            .invalidPID
        )

        // Self process rejected
        XCTAssertEqual(
            ProcessMonitorService.validateTermination(pid: myPID, uid: myUID, processName: "MoleDesktop", currentPID: myPID, currentUID: myUID),
            .selfProcess
        )

        // Different user (e.g. root uid=0) rejected
        XCTAssertEqual(
            ProcessMonitorService.validateTermination(pid: 888, uid: 0, processName: "someDaemon", currentPID: myPID, currentUID: myUID),
            .differentUser(targetUID: 0, currentUID: myUID)
        )

        // Critical macOS core processes rejected even under current UID
        for protectedName in ["WindowServer", "Finder", "Dock", "loginwindow", "launchd", "coreaudiod"] {
            let reason = ProcessMonitorService.validateTermination(
                pid: 999,
                uid: myUID,
                processName: protectedName,
                currentPID: myPID,
                currentUID: myUID
            )
            XCTAssertEqual(reason, .protectedSystemProcess(name: protectedName))
        }

        // Protected bundle ID rejected even if localized display name differs
        XCTAssertNotNil(
            ProcessMonitorService.validateTermination(
                pid: 1001,
                uid: myUID,
                processName: "访达",
                bundleIdentifier: "com.apple.finder",
                currentPID: myPID,
                currentUID: myUID
            )
        )

        // Ordinary user app allowed
        XCTAssertNil(
            ProcessMonitorService.validateTermination(
                pid: 12345,
                uid: myUID,
                processName: "Google Chrome Helper",
                bundleIdentifier: "com.google.Chrome.helper",
                currentPID: myPID,
                currentUID: myUID
            )
        )

        // Runtime terminateProcess rejects self and PID 1 before touching kill()
        let service = ProcessMonitorService(signalSender: { _, _ in
            XCTFail("signalSender must never be called for blocked PIDs")
            return -1
        })
        XCTAssertEqual(service.terminateProcess(pid: 1, force: true), .blocked(reason: .invalidPID))
        XCTAssertEqual(service.terminateProcess(pid: getpid(), force: false), .blocked(reason: .selfProcess))
    }

    // MARK: - 6. Clean Category Localization, Chinese Receipt, Category Byte Consistency & 0.00 GB Fix

    func testCleanCategoryLocalizationAndChineseTrashReceipt() {
        let expectedMappings: [(String, String)] = [
            ("Cloud & Office", "云盘与办公"),
            ("Developer tools", "开发工具缓存"),
            ("  developer tools  ", "开发工具缓存"),
            ("Apps & utilities", "应用与实用工具"),
            ("Virtualization", "虚拟化与容器"),
            ("Application Support", "应用支持数据"),
            ("App leftovers", "应用卸载残留"),
            ("System caches", "系统缓存"),
            ("User caches", "用户缓存"),
            ("Browser caches", "浏览器缓存"),
            ("Logs", "系统与运行日志"),
            ("Crash reports", "崩溃与诊断报告"),
            ("Trash", "废纸篓"),
            ("Downloads", "下载目录"),
            ("Mail", "邮件附件与缓存")
        ]

        for (raw, expectedZh) in expectedMappings {
            XCTAssertEqual(L10n.cleanCategoryName(raw, .zhHans), expectedZh, "Expected Chinese localization for '\(raw)'")
            XCTAssertEqual(L10n.cleanCategoryName(raw, .en), raw.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Chinese receipt summary contains ZERO English "Moved ... to Trash" text
        let zhPartial = L10n.trashReceiptSummary(
            trashedCount: 12,
            freedBytes: 42_000_000,
            failureReasons: ["Protected path"],
            trashedPaths: ["/tmp/a"],
            noun: "item",
            language: .zhHans
        )
        XCTAssertFalse(zhPartial.message.contains("Moved"))
        XCTAssertFalse(zhPartial.message.contains("blocked or failed"))
        XCTAssertTrue(zhPartial.message.contains("已将 12 项移至废纸篓"))
        XCTAssertTrue(zhPartial.message.contains("1 项被拦截或失败"))
        XCTAssertTrue(zhPartial.details.first?.hasPrefix("已移除 ·") == true)

        // English receipt remains natural and backward-compatible
        let enPartial = L10n.trashReceiptSummary(
            trashedCount: 12,
            freedBytes: 42_000_000,
            failureReasons: ["Protected path"],
            trashedPaths: ["/tmp/a"],
            noun: "item",
            language: .en
        )
        XCTAssertTrue(enPartial.message.contains("Moved 12 items to Trash"))
        XCTAssertTrue(enPartial.message.contains("1 blocked or failed"))
    }

    func testCleanCategoryByteConsistencyAndSmallVolumeFormatting() {
        // Reproduces real screenshot bug: Developer tools had 12 MB stale summary but only 1 remaining 4 KB file
        let smallFile = CleanFileEntry(
            category: "Developer tools",
            path: "/Users/tester/.cache/tiny.tmp",
            sizeBytes: 4_096,
            sizeDisplay: "4KB",
            isSelected: true
        )
        let staleSummary = CleanSummaryItem(
            title: "Dev caches",
            detail: "12 MB",
            estimatedBytes: 12_000_000,
            itemCount: 3,
            kind: .cleanable
        )
        let devCategory = CleanCategory(
            name: "Developer tools",
            summaryItems: [staleSummary],
            files: [smallFile]
        )
        // Parent category MUST match its actual expandable file list (4_096 B), NOT stale 12 MB!
        XCTAssertEqual(devCategory.displayEstimatedBytes, 4_096)

        // Summary-only category (no detail files attached) still falls back to summaryEstimatedBytes
        let summaryOnlyCat = CleanCategory(name: "System caches", summaryItems: [staleSummary], files: [])
        XCTAssertEqual(summaryOnlyCat.displayEstimatedBytes, 12_000_000)

        // Post-trash pruning immediately removes trashed files and recomputes totals cleanly
        let scan = CleanScanResult(
            categories: [devCategory],
            potentialSpaceText: "4 KB",
            potentialSpaceBytes: 4_096,
            totalItemCount: 1
        )
        let afterTrash = scan.removingTrashedPaths([smallFile.path])
        XCTAssertEqual(afterTrash.potentialSpaceBytes, 0)
        XCTAssertEqual(afterTrash.totalItemCount, 0)
        XCTAssertEqual(afterTrash.categories.first?.displayEstimatedBytes, 0)

        // ByteFormatting.formatCompactGB MUST NEVER produce "0.00 GB" for small positive volumes
        XCTAssertEqual(ByteFormatting.formatCompactGB(4_096), "4 KB")
        XCTAssertEqual(ByteFormatting.formatCompactGB(2_400_000), "2.4 MB")
        XCTAssertEqual(ByteFormatting.formatCompactGB(42_000_000), "42 MB")
        XCTAssertEqual(ByteFormatting.formatCompactGB(0), "0 B")
        XCTAssertFalse(ByteFormatting.formatCompactGB(4_096).contains("0.00 GB"))
        XCTAssertEqual(ByteFormatting.formatCompactGB(1_560_000_000), "1.56 GB")
        XCTAssertEqual(ByteFormatting.formatCompactGB(52_400_000_000), "52.4 GB")
        XCTAssertEqual(ByteFormatting.formatCompactGB(128_000_000_000), "128 GB")
    }

    // MARK: - 7. GPU -1.0% Sentinel Filtering

    func testGPUNegativeSentinelFiltering() {
        let invalidGPU = GPUMetric(name: "Apple M6", usage: -1.0, coreCount: 10)
        XCTAssertNil(invalidGPU.validUsage)

        let nanGPU = GPUMetric(name: "Apple M6", usage: .nan)
        XCTAssertNil(nanGPU.validUsage)

        let validGPU = GPUMetric(name: "Apple M6", usage: 34.5)
        XCTAssertEqual(validGPU.validUsage ?? -1, 34.5, accuracy: 0.001)

        let snapWithInvalid = StatusSnapshot(
            host: "Mac",
            platform: "darwin",
            uptime: "1h",
            procs: 100,
            hardware: .placeholder,
            healthScore: 95,
            healthScoreMsg: "Excellent",
            cpu: .empty,
            gpu: [invalidGPU],
            memory: .empty,
            disks: []
        )
        XCTAssertNil(snapWithInvalid.primaryValidGPUUsage, "Negative GPU sentinel (-1.0%) must be filtered out")

        let snapMixed = StatusSnapshot(
            host: "Mac",
            platform: "darwin",
            uptime: "1h",
            procs: 100,
            hardware: .placeholder,
            healthScore: 95,
            healthScoreMsg: "Excellent",
            cpu: .empty,
            gpu: [invalidGPU, validGPU],
            memory: .empty,
            disks: []
        )
        XCTAssertEqual(snapMixed.primaryValidGPUUsage ?? -1, 34.5, accuracy: 0.001)
    }

    // MARK: - 8. Live Read-Only Hardware Smoke Verification (Apple Silicon / macOS)

    func testLiveReadOnlyHardwareServicesZeroCrash() {
        // 1. Thermal & Fan (read-only, zero privileges)
        let thermalSvc = ThermalAndFanService()
        let thermalSnap = thermalSvc.sampleReadOnly()
        XCTAssertFalse(thermalSnap.osThermalPressure.isEmpty)
        for sensor in thermalSnap.sensors {
            XCTAssertGreaterThan(sensor.celsius, 0)
            XCTAssertLessThan(sensor.celsius, 150)
        }

        // 2. Native Disk I/O & Network Traffic
        let diskIO = NativeDiskIOMonitor().sample()
        if let diskIO {
            XCTAssertGreaterThanOrEqual(diskIO.readBytesPerSec, 0)
            XCTAssertGreaterThanOrEqual(diskIO.writeBytesPerSec, 0)
        }
        let netTraffic = NativeNetworkTrafficMonitor().sample()
        if let netTraffic {
            XCTAssertGreaterThanOrEqual(netTraffic.rxBytesPerSec, 0)
            XCTAssertGreaterThanOrEqual(netTraffic.txBytesPerSec, 0)
        }

        // 3. Process Monitor
        let topProcs = ProcessMonitorService().sampleTopProcesses(limit: 5, sortBy: .memory)
        XCTAssertFalse(topProcs.isEmpty)

        // 4. CoreAudio
        let audioSnap = AudioControlService().readSnapshot()
        XCTAssertGreaterThanOrEqual(audioSnap.outputVolume, 0)
        XCTAssertLessThanOrEqual(audioSnap.outputVolume, 1)

        // 5. Wi-Fi & Bluetooth (read-only)
        let netBt = NetworkBluetoothService()
        _ = netBt.readWiFiSnapshot()
        _ = netBt.readBluetoothSnapshot()

        // 6. Power & Battery
        let powerSnap = PowerBatteryService().readSnapshot()
        XCTAssertGreaterThan(powerSnap.uptimeSeconds, 0)

        // 7. Quick Actions & Trash stats
        let quickSvc = QuickActionsService()
        let trash = quickSvc.inspectTrashStatus()
        XCTAssertGreaterThanOrEqual(trash.itemCount, 0)
        XCTAssertGreaterThanOrEqual(trash.totalBytes, 0)
        _ = quickSvc.readNightShiftState()
    }

    // MARK: - 9. Menu Bar 5-Layout Display Formatting & Threshold Severity

    func testMenuBarFiveLayoutsTextFormattingAndThresholdSeverity() {
        let baseDisk = DiskMetric(
            mount: "/",
            device: "disk3s1s1",
            used: 320_000_000_000,
            total: 500_000_000_000,
            usedPercent: 64.0,
            fstype: "apfs",
            external: false
        )
        let normalSnap = StatusSnapshot(
            host: "MacStudio",
            platform: "darwin",
            uptime: "3d 4h",
            procs: 310,
            hardware: .placeholder,
            healthScore: 92,
            healthScoreMsg: "Healthy",
            cpu: CPUMetrics(usage: 24.4, perCore: [22, 26], load1: 1.4, load5: 1.2, load15: 1.0, coreCount: 12, logicalCPU: 12),
            gpu: nil,
            memory: MemoryMetrics(used: 18_000_000_000, total: 36_000_000_000, available: 18_000_000_000, usedPercent: 50.0),
            disks: [baseDisk]
        )
        let activeFanThermal = ThermalAndFanSnapshot(
            sensors: [
                ThermalSensorReading(id: "cpu0", name: "CPU Die", category: .cpu, celsius: 58.2, source: .iohid, rawKey: "Tp01")
            ],
            fans: [
                FanReading(index: 0, name: "System Fan", currentRPM: 1840, minRPM: 1100, maxRPM: 4800, targetRPM: 1850, isManualMode: false)
            ],
            capability: .controllable(fanCount: 1),
            systemPowerWatts: 22.4
        )

        // 1. .iconOnly
        let iconOut = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .iconOnly, colorizeByThreshold: true),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(iconOut.topLine, "")
        XCTAssertNil(iconOut.bottomLine)
        XCTAssertEqual(iconOut.severity, .normal)

        // 2. .legacySingleLine (all 4 legacy styles)
        let freeOut = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .legacySingleLine, legacyStyle: .diskFree),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(freeOut.topLine, "180 GB")
        XCTAssertNil(freeOut.bottomLine)

        let cpuRamOut = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .legacySingleLine, legacyStyle: .cpuAndMemory),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(cpuRamOut.topLine, "CPU 24% · RAM 50%")

        let compactOut = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .legacySingleLine, legacyStyle: .compactAll),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(compactOut.topLine, "24% · 50% · 180 GB")

        // 3. .dualLineCompact
        let dualOut = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .dualLineCompact),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(dualOut.topLine, "CPU 24%")
        XCTAssertEqual(dualOut.bottomLine, "RAM 50%")
        XCTAssertEqual(dualOut.severity, .normal)

        // 3b. .trioIntegrated (with thermal and fallback to disk free)
        let trioOut = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .trioIntegrated),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(trioOut.topLine, "CPU 24% · RAM 50%")
        XCTAssertEqual(trioOut.bottomLine, "58°C")
        XCTAssertEqual(trioOut.severity, .normal)

        let trioFallback = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .trioIntegrated),
            thermal: .empty,
            unit: .celsius
        )
        XCTAssertEqual(trioFallback.topLine, "CPU 24% · RAM 50%")
        XCTAssertEqual(trioFallback.bottomLine, "180 GB")
        XCTAssertEqual(trioFallback.severity, .normal)

        // 4. .thermalAndFan (active fan in °C, then fanless in °F)
        let thermalFanC = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .thermalAndFan, showFanWhenActive: true),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(thermalFanC.topLine, "58°C")
        XCTAssertEqual(thermalFanC.bottomLine, "1840 RPM")

        let fanlessThermal = ThermalAndFanSnapshot(
            sensors: [
                ThermalSensorReading(id: "cpu0", name: "CPU Die", category: .cpu, celsius: 82.0, source: .iohid, rawKey: "Tp01")
            ],
            fans: [],
            capability: .fanless
        )
        let thermalFanlessF = MenuBarDisplayFormatter.render(
            snapshot: normalSnap,
            config: MenuBarDisplayConfig(layout: .thermalAndFan, colorizeByThreshold: true, showFanWhenActive: true),
            thermal: fanlessThermal,
            unit: .fahrenheit
        )
        XCTAssertEqual(thermalFanlessF.topLine, "180°F")
        XCTAssertNil(thermalFanlessF.bottomLine)
        XCTAssertEqual(thermalFanlessF.severity, .warning)

        // 5. .microRing with critical CPU threshold & disabled-colorize check
        let hotSnap = StatusSnapshot(
            host: "MacStudio",
            platform: "darwin",
            uptime: "3d 4h",
            procs: 310,
            hardware: .placeholder,
            healthScore: 60,
            healthScoreMsg: "Hot",
            cpu: CPUMetrics(usage: 94.6, perCore: [95], load1: 9.0, load5: 7.0, load15: 5.0, coreCount: 12, logicalCPU: 12),
            gpu: nil,
            memory: MemoryMetrics(used: 33_000_000_000, total: 36_000_000_000, available: 3_000_000_000, usedPercent: 91.6),
            disks: [baseDisk]
        )
        let ringHot = MenuBarDisplayFormatter.render(
            snapshot: hotSnap,
            config: MenuBarDisplayConfig(layout: .microRing, colorizeByThreshold: true),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(ringHot.topLine, "95%")
        XCTAssertNil(ringHot.bottomLine)
        XCTAssertEqual(ringHot.severity, .critical)

        let ringUncolored = MenuBarDisplayFormatter.render(
            snapshot: hotSnap,
            config: MenuBarDisplayConfig(layout: .microRing, colorizeByThreshold: false),
            thermal: activeFanThermal,
            unit: .celsius
        )
        XCTAssertEqual(ringUncolored.severity, .normal)
    }

    // MARK: - 10. Desktop Mac vs MacBook Power & Battery Snapshot States

    func testPowerBatteryDesktopVsMacBookSnapshotStates() {
        let desktopUptime: Int64 = (3 * 86_400) + (5 * 3_600) + (42 * 60)
        let desktop = PowerBatterySnapshot(
            hasBattery: false,
            isExternalPowerConnected: true,
            isCharging: false,
            isFullyCharged: false,
            systemPowerInWatts: 28.6,
            isLowPowerModeEnabled: false,
            uptimeSeconds: desktopUptime,
            osThermalPressure: "Nominal"
        )
        XCTAssertFalse(desktop.hasBattery)
        XCTAssertTrue(desktop.isExternalPowerConnected)
        XCTAssertNil(desktop.chargePercent)
        XCTAssertEqual(desktop.formattedUptime, "3d 5h 42m")

        let macBookUptime: Int64 = (6 * 3_600) + (18 * 60)
        let chargePct: Double = 78.0
        let maxCapPct: Double = 96.4
        let tempC: Double = 31.4
        let volts: Double = 12.64
        let amps: Double = 2.35
        let estWatts: Double = 29.7
        let macBookCharging = PowerBatterySnapshot(
            hasBattery: true,
            isExternalPowerConnected: true,
            isCharging: true,
            isFullyCharged: false,
            chargePercent: chargePct,
            timeRemainingMinutes: 46,
            cycleCount: 112,
            maxCapacityPercent: maxCapPct,
            designCapacityMah: 6075,
            rawMaxCapacityMah: 5856,
            healthCondition: "Good",
            temperatureC: tempC,
            voltageVolts: volts,
            amperageAmps: amps,
            estimatedWatts: estWatts,
            adapterWatts: 96,
            isLowPowerModeEnabled: false,
            uptimeSeconds: macBookUptime,
            osThermalPressure: "Fair"
        )
        XCTAssertTrue(macBookCharging.hasBattery)
        XCTAssertTrue(macBookCharging.isCharging)
        XCTAssertEqual(macBookCharging.chargePercent ?? -1, 78.0, accuracy: 0.01)
        XCTAssertEqual(macBookCharging.formattedUptime, "6h 18m")

        let freshBootUptime: Int64 = 25 * 60
        let freshBoot = PowerBatterySnapshot(uptimeSeconds: freshBootUptime)
        XCTAssertEqual(freshBoot.formattedUptime, "25m")
    }

    // MARK: - 10b. CoreBrightness CBBlueLightClient Status Byte Parsing

    func testBlueLightStatusByteLayoutParsing() {
        // Real macOS capture with Night Shift disabled while schedule window active=1, mode=0, available=1:
        // Previously misread Int32[1] (bytes 4..7 = mode) instead of byte 1 (enabled).
        var disabledBytes = [UInt8](repeating: 0, count: 40)
        disabledBytes[0] = 1   // active = true
        disabledBytes[1] = 0   // enabled = false
        disabledBytes[2] = 1   // sunSchedulePermitted = true
        disabledBytes[4] = 0   // mode = 0 (off)
        disabledBytes[8] = 22  // from 22:00
        disabledBytes[16] = 7  // to 07:00
        disabledBytes[32] = 1  // available = true

        let parsedDisabled = QuickActionsService.parseBlueLightStatusPayload(bytes: disabledBytes)
        XCTAssertEqual(
            parsedDisabled,
            BlueLightStatusPayload(
                active: true,
                enabled: false,
                sunSchedulePermitted: true,
                mode: 0,
                available: true
            )
        )
        XCTAssertEqual(
            QuickActionsService.parseBlueLightStatus(bytes: disabledBytes),
            NightShiftState(isSupported: true, isEnabled: false)
        )

        // Night Shift enabled via setEnabled(true): byte 1 flips to 1 while mode remains 0
        var enabledBytes = disabledBytes
        enabledBytes[1] = 1
        XCTAssertEqual(
            QuickActionsService.parseBlueLightStatus(bytes: enabledBytes),
            NightShiftState(isSupported: true, isEnabled: true)
        )

        // Custom schedule configured (mode = 2 at bytes 4..7) while Night Shift currently off (byte 1 = 0)
        // Must report isEnabled == false (regression guard against reading Int32 offset 1 = mode)
        var scheduledOffBytes = [UInt8](repeating: 0, count: 40)
        scheduledOffBytes[0] = 0
        scheduledOffBytes[1] = 0
        scheduledOffBytes[4] = 2 // mode = 2
        scheduledOffBytes[32] = 1
        let scheduledPayload = QuickActionsService.parseBlueLightStatusPayload(bytes: scheduledOffBytes)
        XCTAssertEqual(scheduledPayload?.mode, 2)
        XCTAssertEqual(scheduledPayload?.enabled, false)
        XCTAssertEqual(
            QuickActionsService.parseBlueLightStatus(bytes: scheduledOffBytes),
            NightShiftState(isSupported: true, isEnabled: false)
        )

        // Unsupported display (available = 0, enabled = 0)
        let unsupportedBytes = [UInt8](repeating: 0, count: 40)
        XCTAssertEqual(
            QuickActionsService.parseBlueLightStatus(bytes: unsupportedBytes),
            NightShiftState(isSupported: false, isEnabled: false)
        )

        // Truncated buffer must safely return .unsupported
        XCTAssertEqual(
            QuickActionsService.parseBlueLightStatus(bytes: [1, 1, 1, 0]),
            .unsupported
        )
    }

    // MARK: - 11. Module & Quick-Action Orchestration Filtering & Reordering

    @MainActor
    func testHUDModuleAndQuickActionOrchestrationFilteringAndReorder() {
        let suiteName = "com.moledesktop.tests.orchestration.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = HUDPreferencesStore(defaults: defaults)
        XCTAssertEqual(store.visibleModules, HUDModuleID.defaultOrder)

        // Disable 2 modules and reorder another to top -> visibleModules must respect exact order & filtering
        store.setModuleEnabled(.audioControl, false)
        store.setModuleEnabled(.powerAndBattery, false)
        store.moveModule(.moleQuickClean, toIndex: 0)

        XCTAssertEqual(store.visibleModules.first, .moleQuickClean)
        XCTAssertFalse(store.visibleModules.contains(.audioControl))
        XCTAssertFalse(store.visibleModules.contains(.powerAndBattery))
        XCTAssertEqual(store.visibleModules.count, HUDModuleID.allCases.count - 2)

        // Quick action toggle + reorder + reset
        store.setQuickActionEnabled(.screenSaver, true)
        store.moveQuickAction(.screenSaver, toIndex: 0)
        XCTAssertEqual(store.visibleQuickActions.first, .screenSaver)

        store.setQuickActionEnabled(.keepScreenAwake, false)
        XCTAssertFalse(store.visibleQuickActions.contains(.keepScreenAwake))

        store.resetQuickActions()
        XCTAssertEqual(store.quickActionOrder, HUDQuickActionID.defaultOrder)
        XCTAssertTrue(store.isQuickActionEnabled(.keepScreenAwake))
        XCTAssertEqual(store.quickActionColumns, 3)

        store.resetAllToDefaults()
        XCTAssertEqual(store.visibleModules, HUDModuleID.defaultOrder)
        XCTAssertEqual(store.materialStyle, .liquidGlass)
    }

    // MARK: - 11b. Schema v1 -> v2 Liquid Glass Default Migration (Idempotent & Preserves User Choices)

    @MainActor
    func testHUDPreferencesSchemaV1ToV2LiquidGlassMigrationAndPreservation() throws {
        // Case A: Existing v1.2.0 install with schemaVersion = 1 and old default .classicMaterial
        // MUST auto-upgrade once to .liquidGlass and persist schemaVersion = 2.
        let suiteA = "com.moledesktop.tests.hudmigration.v1classic.\(UUID().uuidString)"
        guard let defaultsA = UserDefaults(suiteName: suiteA) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { defaultsA.removePersistentDomain(forName: suiteA) }

        let legacyV1Classic = HUDPreferencesSnapshot(
            schemaVersion: 1,
            materialStyle: .classicMaterial,
            hoverToOpenEnabled: true
        )
        defaultsA.set(try JSONEncoder().encode(legacyV1Classic), forKey: HUDPreferencesStore.storageKey)

        let migratedStore = HUDPreferencesStore(defaults: defaultsA)
        XCTAssertEqual(migratedStore.materialStyle, .liquidGlass)
        XCTAssertEqual(migratedStore.snapshot.schemaVersion, 2)
        XCTAssertTrue(migratedStore.hoverToOpenEnabled, "Non-material v1 preferences must remain intact")

        // Verify write-back persisted schemaVersion = 2 + liquidGlass directly in UserDefaults
        let persistedData = try XCTUnwrap(defaultsA.data(forKey: HUDPreferencesStore.storageKey))
        let persistedDecoded = try JSONDecoder().decode(HUDPreferencesSnapshot.self, from: persistedData)
        XCTAssertEqual(persistedDecoded.schemaVersion, 2)
        XCTAssertEqual(persistedDecoded.materialStyle, .liquidGlass)

        // Once on schemaVersion >= 2, manually switching back to .classicMaterial or .solid MUST persist faithfully
        migratedStore.materialStyle = .classicMaterial
        let reloadedClassic = HUDPreferencesStore(defaults: defaultsA)
        XCTAssertEqual(reloadedClassic.materialStyle, .classicMaterial)
        XCTAssertEqual(reloadedClassic.snapshot.schemaVersion, 2)

        reloadedClassic.materialStyle = .solid
        let reloadedSolid = HUDPreferencesStore(defaults: defaultsA)
        XCTAssertEqual(reloadedSolid.materialStyle, .solid)
        XCTAssertEqual(reloadedSolid.snapshot.schemaVersion, 2)

        // Case B: Existing v1.2.0 install where user explicitly chose .solid MUST preserve .solid while bumping schemaVersion to 2
        let suiteB = "com.moledesktop.tests.hudmigration.v1solid.\(UUID().uuidString)"
        guard let defaultsB = UserDefaults(suiteName: suiteB) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { defaultsB.removePersistentDomain(forName: suiteB) }

        let legacyV1Solid = HUDPreferencesSnapshot(schemaVersion: 1, materialStyle: .solid)
        defaultsB.set(try JSONEncoder().encode(legacyV1Solid), forKey: HUDPreferencesStore.storageKey)

        let solidStore = HUDPreferencesStore(defaults: defaultsB)
        XCTAssertEqual(solidStore.materialStyle, .solid)
        XCTAssertEqual(solidStore.snapshot.schemaVersion, 2)
        let persistedSolidData = try XCTUnwrap(defaultsB.data(forKey: HUDPreferencesStore.storageKey))
        let persistedSolidDecoded = try JSONDecoder().decode(HUDPreferencesSnapshot.self, from: persistedSolidData)
        XCTAssertEqual(persistedSolidDecoded.schemaVersion, 2)
        XCTAssertEqual(persistedSolidDecoded.materialStyle, .solid)
    }

    // MARK: - 12. Wi-Fi Privacy Fallback & Bluetooth Peripheral Filtering

    func testWiFiDisplayNetworkNameAndBluetoothSnapshotFiltering() {
        let connectedWiFi = WiFiSnapshot(isAvailable: true, isPoweredOn: true, ssid: "Studio-6GHz", rssi: -52)
        XCTAssertEqual(connectedWiFi.displayNetworkName(.zhHans), "Studio-6GHz")
        XCTAssertEqual(connectedWiFi.displayNetworkName(.en), "Studio-6GHz")

        let redactedWiFi = WiFiSnapshot(
            isAvailable: true,
            isPoweredOn: true,
            ssid: nil,
            isSSIDRedactedByLocationPrivacy: true,
            rssi: -58
        )
        XCTAssertEqual(redactedWiFi.displayNetworkName(.zhHans), "已连接 Wi-Fi（需定位权限显示名称）")
        XCTAssertEqual(redactedWiFi.displayNetworkName(.en), "Wi-Fi Connected (Location Privacy)")

        let ethernetOnly = WiFiSnapshot(
            isAvailable: true,
            isPoweredOn: false,
            hasActiveEthernet: true,
            ethernetInterfaceName: "en0",
            ethernetIPAddress: "192.168.1.42"
        )
        XCTAssertEqual(ethernetOnly.displayNetworkName(.zhHans), "以太网已连接")

        let poweredOff = WiFiSnapshot(isAvailable: true, isPoweredOn: false)
        XCTAssertEqual(poweredOff.displayNetworkName(.zhHans), "Wi-Fi 已关闭")

        let bt = BluetoothSnapshot(
            isPoweredOn: true,
            devices: [
                BluetoothDeviceInfo(address: "aa:bb", name: "AirPods Pro", category: .headphones, isConnected: true, isPaired: true, leftBatteryPercent: 95, rightBatteryPercent: 90, caseBatteryPercent: 80),
                BluetoothDeviceInfo(address: "cc:dd", name: "Magic Trackpad", category: .trackpad, isConnected: false, isPaired: true, batteryPercent: 64)
            ]
        )
        XCTAssertEqual(bt.connectedDevices.count, 1)
        XCTAssertEqual(bt.connectedDevices.first?.name, "AirPods Pro")
    }

    // MARK: - 13. Thermal Snapshot Aggregates & Capability Semantics

    func testThermalSnapshotAggregatesAndCapabilitySemantics() {
        let sensors = [
            ThermalSensorReading(id: "cpu.p1", name: "CPU P-Core 1", category: .cpu, celsius: 64.0, source: .iohid, rawKey: "Tp01"),
            ThermalSensorReading(id: "cpu.p2", name: "CPU P-Core 2", category: .cpu, celsius: 70.0, source: .iohid, rawKey: "Tp05"),
            ThermalSensorReading(id: "gpu.1", name: "GPU Cluster 1", category: .gpu, celsius: 58.0, source: .iohid, rawKey: "Tg05"),
            ThermalSensorReading(id: "ssd.1", name: "SSD NAND", category: .ssd, celsius: 44.0, source: .smc, rawKey: "TH0a")
        ]
        let snap = ThermalAndFanSnapshot(
            sensors: sensors,
            fans: [
                FanReading(index: 0, name: "Left Fan", currentRPM: 2400, minRPM: 1200, maxRPM: 5200, targetRPM: 2400, isManualMode: true)
            ],
            capability: .controllable(fanCount: 1),
            systemPowerWatts: 36.2
        )

        XCTAssertEqual(snap.peakCPUTempC ?? -1, 70.0, accuracy: 0.01)
        XCTAssertEqual(snap.avgCPUTempC ?? -1, 67.0, accuracy: 0.01)
        XCTAssertEqual(snap.peakGPUTempC ?? -1, 58.0, accuracy: 0.01)
        XCTAssertEqual(snap.ssdTempC ?? -1, 44.0, accuracy: 0.01)
        XCTAssertEqual(snap.temperatureForCurveSensor(FanCurveRule.cpuPeakSensorID) ?? -1, 70.0, accuracy: 0.01)
        XCTAssertEqual(snap.temperatureForCurveSensor(FanCurveRule.gpuPeakSensorID) ?? -1, 58.0, accuracy: 0.01)
        XCTAssertEqual(snap.temperatureForCurveSensor(FanCurveRule.ssdSensorID) ?? -1, 44.0, accuracy: 0.01)
        XCTAssertEqual(snap.temperatureForCurveSensor("cpu.p1") ?? -1, 64.0, accuracy: 0.01)

        XCTAssertTrue(FanHardwareCapability.controllable(fanCount: 2).supportsControl)
        XCTAssertFalse(FanHardwareCapability.fanless.supportsControl)
        XCTAssertFalse(FanHardwareCapability.readOnly(fanCount: 1, reason: "Locked").supportsControl)
        XCTAssertEqual(FanHardwareCapability.fanless.fanCount, 0)
        XCTAssertEqual(FanHardwareCapability.controllable(fanCount: 2).localizedDescription(.zhHans), "支持调速 · 2 枚风扇")
    }

    // MARK: - 14. Bluetooth Authorization States, Bilingual Copy & Privacy Deep Link

    func testBluetoothAuthorizationStatesAndBilingualGuidance() {
        XCTAssertEqual(
            NetworkBluetoothService.bluetoothPrivacySettingsURLString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        )

        // .notDetermined -> one-click authorize CTA
        let notDet = BluetoothAuthorizationStatus.notDetermined
        XCTAssertFalse(notDet.isAuthorized)
        XCTAssertFalse(notDet.requiresSettingsAction)
        XCTAssertEqual(notDet.compactBadgeTitle(.zhHans), "授权")
        XCTAssertEqual(notDet.compactBadgeTitle(.en), "Allow")
        XCTAssertEqual(notDet.primaryActionTitle(.zhHans), "授权蓝牙")
        XCTAssertEqual(notDet.primaryActionTitle(.en), "Authorize Bluetooth")
        XCTAssertNotNil(notDet.guidanceTitle(.zhHans))
        XCTAssertNotNil(notDet.guidanceMessage(.zhHans))
        XCTAssertNotNil(notDet.guidanceTitle(.en))
        XCTAssertNotNil(notDet.guidanceMessage(.en))

        // .denied -> clear settings path + Open System Settings CTA
        let denied = BluetoothAuthorizationStatus.denied
        XCTAssertFalse(denied.isAuthorized)
        XCTAssertTrue(denied.requiresSettingsAction)
        XCTAssertEqual(denied.primaryActionTitle(.zhHans), "打开系统设置")
        XCTAssertEqual(denied.primaryActionTitle(.en), "Open System Settings")
        XCTAssertTrue(denied.guidanceMessage(.zhHans)?.contains("隐私与安全性") == true)
        XCTAssertTrue(denied.guidanceMessage(.en)?.contains("Privacy & Security") == true)

        // .restricted -> restricted guidance + Open System Settings CTA
        let restricted = BluetoothAuthorizationStatus.restricted
        XCTAssertFalse(restricted.isAuthorized)
        XCTAssertTrue(restricted.requiresSettingsAction)
        XCTAssertEqual(restricted.primaryActionTitle(.zhHans), "打开系统设置")
        XCTAssertEqual(restricted.primaryActionTitle(.en), "Open System Settings")
        XCTAssertTrue(restricted.guidanceTitle(.zhHans)?.contains("受系统限制") == true)
        XCTAssertTrue(restricted.guidanceTitle(.en)?.contains("Restricted") == true)

        // .allowedAlways -> no permission banner or CTA
        let allowed = BluetoothAuthorizationStatus.allowedAlways
        XCTAssertTrue(allowed.isAuthorized)
        XCTAssertFalse(allowed.requiresSettingsAction)
        XCTAssertNil(allowed.compactBadgeTitle(.zhHans))
        XCTAssertNil(allowed.compactSubtitle(.en))
        XCTAssertNil(allowed.guidanceTitle(.zhHans))
        XCTAssertNil(allowed.guidanceMessage(.en))
        XCTAssertNil(allowed.primaryActionTitle(.zhHans))

        // Re-check label
        XCTAssertEqual(BluetoothAuthorizationStatus.recheckActionTitle(.zhHans), "重新检查")
        XCTAssertEqual(BluetoothAuthorizationStatus.recheckActionTitle(.en), "Re-check")

        // BluetoothSnapshot derivation & backward compatibility
        let snapDenied = BluetoothSnapshot(isAvailable: true, isPoweredOn: true, authorizationStatus: .denied)
        XCTAssertEqual(snapDenied.authorizationStatus, .denied)
        XCTAssertTrue(snapDenied.needsPermissionHint)

        let snapAllowed = BluetoothSnapshot(isAvailable: true, isPoweredOn: true, authorizationStatus: .allowedAlways)
        XCTAssertEqual(snapAllowed.authorizationStatus, .allowedAlways)
        XCTAssertFalse(snapAllowed.needsPermissionHint)

        let legacyHint = BluetoothSnapshot(isAvailable: true, isPoweredOn: true, needsPermissionHint: true)
        XCTAssertEqual(legacyHint.authorizationStatus, .notDetermined)
        XCTAssertTrue(legacyHint.needsPermissionHint)
    }

    // MARK: - 15. HUD Panel Placement: Right-First, Bilateral Fallback & Screen Bounds Clamping

    func testHUDPanelPlacementRightFirstBilateralAndBoundsClamping() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let pad: CGFloat = 8
        let primaryW: CGFloat = 372
        let detailW: CGFloat = 344
        let dividerW: CGFloat = 1
        let expandedW = primaryW + dividerW + detailW // 717
        let extraW = detailW + dividerW // 345

        // 1. Anchor with plenty of space on the right -> pure rightward expansion, primary column stays locked
        let leftAnchor = CGRect(x: 280, y: 876, width: 64, height: 24)
        let rightExpanded = HUDPanelPlacementGeometry.compute(
            visibleFrame: screen,
            anchorRect: leftAnchor,
            desiredHeight: 560,
            isExpanded: true,
            sideBySideEnabled: true
        )
        XCTAssertEqual(rightExpanded.strategy, .expandRight)
        XCTAssertEqual(rightExpanded.detailEdge, .trailing)
        XCTAssertTrue(rightExpanded.isSideBySideExpanded)
        XCTAssertEqual(rightExpanded.frame.width, expandedW, accuracy: 0.01)
        XCTAssertEqual(rightExpanded.frame.minX, rightExpanded.collapsedFrame.minX, accuracy: 0.01, "Primary column must stay fixed when expanding right")
        XCTAssertEqual(rightExpanded.leftGrowth, 0, accuracy: 0.01)
        XCTAssertEqual(rightExpanded.rightGrowth, extraW, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(rightExpanded.frame.minX, screen.minX + pad)
        XCTAssertLessThanOrEqual(rightExpanded.frame.maxX, screen.maxX - pad)

        // 2. Anchor near right side with partial right room (< 345pt, > 0pt) -> bilateral expansion
        let midRightAnchor = CGRect(x: 1080, y: 876, width: 64, height: 24) // collapsed ~ [926, 1298], spaceRight ~ 134pt
        let bilateral = HUDPanelPlacementGeometry.compute(
            visibleFrame: screen,
            anchorRect: midRightAnchor,
            desiredHeight: 560,
            isExpanded: true,
            sideBySideEnabled: true
        )
        XCTAssertEqual(bilateral.strategy, .expandBilateral)
        XCTAssertTrue(bilateral.isSideBySideExpanded)
        XCTAssertEqual(bilateral.frame.width, expandedW, accuracy: 0.01)
        XCTAssertGreaterThan(bilateral.leftGrowth, 0, "Bilateral fallback must expand leftward")
        XCTAssertGreaterThan(bilateral.rightGrowth, 0, "Bilateral fallback must utilize available right space")
        XCTAssertEqual(bilateral.leftGrowth + bilateral.rightGrowth, extraW, accuracy: 1.0)
        XCTAssertGreaterThanOrEqual(bilateral.frame.minX, screen.minX + pad)
        XCTAssertLessThanOrEqual(bilateral.frame.maxX, screen.maxX - pad)

        // 3. Anchor flush at far right edge (0pt right room) -> pure leftward expansion, primary column stays anchored on right
        let farRightAnchor = CGRect(x: 1380, y: 876, width: 52, height: 24)
        let leftExpanded = HUDPanelPlacementGeometry.compute(
            visibleFrame: screen,
            anchorRect: farRightAnchor,
            desiredHeight: 560,
            isExpanded: true,
            sideBySideEnabled: true
        )
        XCTAssertEqual(leftExpanded.strategy, .expandLeft)
        XCTAssertEqual(leftExpanded.detailEdge, .leading)
        XCTAssertEqual(leftExpanded.frame.width, expandedW, accuracy: 0.01)
        XCTAssertEqual(leftExpanded.frame.maxX, leftExpanded.collapsedFrame.maxX, accuracy: 0.01, "Primary column must stay fixed on right edge when expanding left")
        XCTAssertEqual(leftExpanded.rightGrowth, 0, accuracy: 0.01)
        XCTAssertEqual(leftExpanded.leftGrowth, extraW, accuracy: 0.01)
        XCTAssertLessThanOrEqual(leftExpanded.frame.maxX, screen.maxX - pad)

        // 4. Collapsed panel -> single column 372pt
        let collapsed = HUDPanelPlacementGeometry.compute(
            visibleFrame: screen,
            anchorRect: midRightAnchor,
            desiredHeight: 560,
            isExpanded: false,
            sideBySideEnabled: true
        )
        XCTAssertEqual(collapsed.strategy, .singleColumn)
        XCTAssertFalse(collapsed.isSideBySideExpanded)
        XCTAssertEqual(collapsed.frame.width, primaryW, accuracy: 0.01)

        // 5. Narrow screen (< 733pt) -> cannot fit side-by-side, falls back to single-column inline drawer
        let narrowScreen = CGRect(x: 0, y: 0, width: 680, height: 700)
        let narrowResult = HUDPanelPlacementGeometry.compute(
            visibleFrame: narrowScreen,
            anchorRect: CGRect(x: 300, y: 676, width: 60, height: 24),
            desiredHeight: 520,
            isExpanded: true,
            sideBySideEnabled: true
        )
        XCTAssertFalse(narrowResult.canFitSideBySide)
        XCTAssertFalse(narrowResult.isSideBySideExpanded)
        XCTAssertEqual(narrowResult.strategy, .singleColumn)
        XCTAssertEqual(narrowResult.frame.width, primaryW, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(narrowResult.frame.minX, narrowScreen.minX + pad)
        XCTAssertLessThanOrEqual(narrowResult.frame.maxX, narrowScreen.maxX - pad)

        // 6. Multi-monitor sweep (secondary display on left with negative X, and right with positive X)
        let multiScreens = [
            CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            CGRect(x: 1440, y: 40, width: 1280, height: 800),
            CGRect(x: 0, y: 0, width: 760, height: 640) // tight side-by-side screen
        ]
        for visible in multiScreens {
            var x = visible.minX
            while x <= visible.maxX {
                let anchor = CGRect(x: x, y: visible.maxY - 24, width: 48, height: 24)
                let res = HUDPanelPlacementGeometry.compute(
                    visibleFrame: visible,
                    anchorRect: anchor,
                    desiredHeight: 540,
                    isExpanded: true,
                    sideBySideEnabled: true
                )
                XCTAssertGreaterThanOrEqual(res.frame.minX, visible.minX + pad, "Frame minX overflowed left bound for anchor \(x) on \(visible)")
                XCTAssertLessThanOrEqual(res.frame.maxX, visible.maxX - pad, "Frame maxX overflowed right bound for anchor \(x) on \(visible)")
                XCTAssertGreaterThanOrEqual(res.frame.minY, visible.minY + pad, "Frame minY overflowed bottom bound on \(visible)")
                XCTAssertLessThanOrEqual(res.frame.maxY, visible.maxY, "Frame maxY overflowed top bound on \(visible)")
                x += 40
            }
        }
    }
}
