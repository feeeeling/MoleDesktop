import Darwin
import Foundation
import XCTest
@testable import MoleDesktopCore

final class Phase7R4FinalHardeningTests: XCTestCase {
    private var createdSandboxes: [URL] = []
    private var lockedPathsToRestore: [String] = []

    override func tearDown() {
        let fm = FileManager.default
        for lockedPath in lockedPathsToRestore.reversed() {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: lockedPath, isDirectory: &isDir) {
                let perms: Int = isDir.boolValue ? 0o755 : 0o644
                try? fm.setAttributes([.posixPermissions: perms], ofItemAtPath: lockedPath)
            } else {
                _ = Darwin.chmod(lockedPath, mode_t(0o755))
            }
        }
        lockedPathsToRestore.removeAll()

        for dir in createdSandboxes.reversed() {
            restorePermissionsRecursively(at: dir)
            try? fm.removeItem(at: dir)
        }
        createdSandboxes.removeAll()
        super.tearDown()
    }

    private func makeSandbox(label: String) throws -> URL {
        let url = URL(
            fileURLWithPath: "/tmp/mole-r4test-\(label)-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        createdSandboxes.append(url)
        return url
    }

    private func lockPermissions(_ path: String, mode: Int) throws {
        lockedPathsToRestore.append(path)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
    }

    private func restorePermissionsRecursively(at root: URL) {
        _ = Darwin.chmod(root.path, mode_t(0o755))
        guard let enumerator = FileManager.default.enumerator(atPath: root.path) else { return }
        for case let rel as String in enumerator {
            let full = (root.path as NSString).appendingPathComponent(rel)
            _ = Darwin.chmod(full, mode_t(0o755))
        }
    }

    private func makeMockCLI(in sandbox: URL, name: String, body: String) throws -> MoleCLI {
        let binDir = sandbox.appendingPathComponent("mock-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let scriptURL = binDir.appendingPathComponent(name)
        let content = "#!/bin/bash\nset -euo pipefail\n\(body)\n"
        try Data(content.utf8).write(to: scriptURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        let fakeHome = sandbox.appendingPathComponent("home").path
        return MoleCLI(
            candidatePaths: [scriptURL.path],
            allowPATHFallback: false,
            environmentOverrides: ["HOME": fakeHome]
        )
    }

    private func makeIsolatedTrashExecutor(trashRoot: URL) -> PathSafetyGuard.TrashExecutor {
        { sourceURL in
            let fm = FileManager.default
            if !fm.fileExists(atPath: trashRoot.path) {
                try fm.createDirectory(at: trashRoot, withIntermediateDirectories: true)
            }
            let dest = trashRoot.appendingPathComponent("\(UUID().uuidString)-\(sourceURL.lastPathComponent)")
            try fm.moveItem(at: sourceURL, to: dest)
            return dest
        }
    }

    // MARK: - 1. R3-01: Maintenance Attention Scope Drift & Exact Engine Action ID Whitelist

    func testR301MaintenanceAttentionScopeDriftAfterAppsQuitAndExactActionIDWhitelist() async throws {
        let sandbox = try makeSandbox(label: "r301-opt-scope")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)

        // Mock CLI that mirrors real Mole 1.78.0 dry-run and live optimize behavior
        let flagFile = sandbox.appendingPathComponent("apps-open.flag")
        try Data("open".utf8).write(to: flagFile)
        let cli = try makeMockCLI(
            in: sandbox,
            name: "mo-opt-flow",
            body: """
            if [[ "${1:-}" == "optimize" && "${2:-}" == "--dry-run" ]]; then
              echo "➤ Finder Cache Refresh"
              echo "  ○ Would refresh QuickLook thumbnails"
              echo "➤ Database Optimization"
              if [[ -f "\(flagFile.path)" ]]; then
                echo "  ⚠ Close these apps before database optimization: Mail Safari"
              else
                echo "  ○ Would optimize 2 databases for Mail, Safari, Messages"
              fi
              echo "Would apply 1 optimizations"
              exit 0
            elif [[ "${1:-}" == "optimize" ]]; then
              echo "➤ Finder Cache Refresh"
              echo "  ✓ QuickLook thumbnails refreshed"
              echo "➤ Database Optimization"
              echo "  ✓ Optimized 2 databases for Mail, Safari, Messages"
              echo "Applied 2 optimizations"
              exit 0
            fi
            exit 1
            """
        )

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let inspector = TestRunningAppInspector(apps: [
            RunningAppDescriptor(bundleID: "com.apple.mail", displayName: "Mail", processIdentifier: 101),
            RunningAppDescriptor(bundleID: "com.apple.Safari", displayName: "Safari", processIdentifier: 102)
        ])
        let optSvc = OptimizeService(
            cli: cli,
            whitelistService: whitelistSvc,
            runningAppInspector: inspector,
            homeDirectory: fakeHome.path
        )

        // Step 1: Dry-run while Mail & Safari are open -> Database Optimization parsed as .attention
        let scanWithAppsOpen = try await optSvc.runDryRun()
        let sqliteTask = try XCTUnwrap(scanWithAppsOpen.tasks.first(where: { $0.actionID == "sqlite_vacuum" }))
        XCTAssertEqual(sqliteTask.outcome, .attention)

        // Plan while apps are open blocks on running apps
        let planWhileOpen = optSvc.prepareExecutionPlan(from: scanWithAppsOpen)
        XCTAssertFalse(planWhileOpen.canCommit)
        XCTAssertTrue(planWhileOpen.blockedTasks.contains(where: { $0.actionID == "sqlite_vacuum" }))

        // Step 2: User quits Mail & Safari WITHOUT re-running dry-run!
        // R3-01: sqlite_vacuum MUST NOT silently drop into nonActionableTasks; plan MUST block with .staleDryRunScopeChanged!
        inspector.apps = []
        let planAfterQuitWithoutRefresh = optSvc.prepareExecutionPlan(from: scanWithAppsOpen)
        XCTAssertFalse(planAfterQuitWithoutRefresh.canCommit, "Must block stale dry-run when closed apps expand real CLI scope")
        XCTAssertTrue(
            planAfterQuitWithoutRefresh.commitBlockReasons.contains(.staleDryRunScopeChanged(actionIDs: ["sqlite_vacuum"])),
            "Expected .staleDryRunScopeChanged, got \(planAfterQuitWithoutRefresh.commitBlockReasons)"
        )

        // Step 3: Re-run dry-run after apps closed -> both tasks ready -> execute succeeds!
        try FileManager.default.removeItem(at: flagFile)
        let freshScan = try await optSvc.runDryRun()
        let freshPlan = optSvc.prepareExecutionPlan(from: freshScan)
        XCTAssertTrue(freshPlan.canCommit)
        XCTAssertEqual(Set(freshPlan.readyTasks.map(\.actionID)), Set(["cache_refresh", "sqlite_vacuum"]))
        let receipt = try await optSvc.execute(plan: freshPlan)
        XCTAssertTrue(receipt.completedWithoutFailures)
        XCTAssertEqual(receipt.appliedTasks.count, 2)

        // Step 4: Exact action ID whitelist matching (must NOT match display title or random path)
        try whitelistSvc.saveOptimizeProtectionPaths(["Database Optimization", "/Users/test/SomeFolder"])
        let planWithTitleOnly = optSvc.prepareExecutionPlan(from: freshScan)
        XCTAssertTrue(
            planWithTitleOnly.readyTasks.contains(where: { $0.actionID == "sqlite_vacuum" }),
            "Display title must NOT be treated as a valid engine whitelist action ID"
        )

        try whitelistSvc.saveOptimizeProtectionPaths(["sqlite_vacuum"])
        let planWithActionID = optSvc.prepareExecutionPlan(from: freshScan)
        XCTAssertFalse(planWithActionID.readyTasks.contains(where: { $0.actionID == "sqlite_vacuum" }))
        XCTAssertTrue(planWithActionID.nonActionableTasks.contains(where: { $0.actionID == "sqlite_vacuum" }))
        XCTAssertTrue(OptimizeTaskCatalog.isActionWhitelisted("network_optimization", whitelist: ["system_maintenance"]))
    }

    // MARK: - 2. R3-02: Strictly Forbid nil Scan Identity Lazy Recapture

    func testR302MissingScanIdentityIsStrictlyBlockedAndNeverLazilyRecaptured() throws {
        let sandbox = try makeSandbox(label: "r302-nil-snapshot")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        let latePath = cachesDir.appendingPathComponent("appeared-later.dat")

        // Parse clean-list.txt BEFORE file exists -> snapshot == nil and isSelected == false
        let parsedMap = MoleOutputParser.parseCleanListFile(
            "=== User essentials ===\n\(latePath.path)  # 4.0MB\n",
            homeDirectory: fakeHome.path
        )
        let parsedEntry = try XCTUnwrap(parsedMap["User essentials"]?.first)
        XCTAssertNil(parsedEntry.identitySnapshot)
        XCTAssertFalse(parsedEntry.isSelected, "Entry missing scan identity MUST NOT default to selected")

        // Now create a file at that exact path AFTER scan
        try Data("new-unrelated-file".utf8).write(to: latePath)

        // Force-select the entry with identitySnapshot == nil and build CleanExecutionPlan
        var forcedEntry = parsedEntry
        forcedEntry.isSelected = true
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)

        let cleanPlan = cleanSvc.prepareExecutionPlan(from: [forcedEntry])
        XCTAssertFalse(cleanPlan.canCommit)
        XCTAssertTrue(cleanPlan.readyItems.isEmpty, "Missing scan snapshot must NEVER be lazily recaptured into readyItems")
        XCTAssertEqual(cleanPlan.blockedItems.first?.reason, .missingScanIdentity)

        // Same strict guarantee in SoftwareService.prepareUninstallPlan
        let app = InstalledApp(name: "GhostApp", bundleID: "com.test.ghost", path: fakeHome.appendingPathComponent("Applications/GhostApp.app").path)
        let leftoverWithoutSnapshot = AppLeftover(
            path: latePath.path,
            kind: .caches,
            sizeBytes: 1024,
            confidence: .exact,
            identitySnapshot: nil,
            isSelected: true
        )
        let softwareSvc = SoftwareService(
            whitelistService: whitelistSvc,
            runningAppInspector: TestRunningAppInspector(apps: []),
            homeDirectory: fakeHome.path
        )
        let uninstallPlan = softwareSvc.prepareUninstallPlan(for: app, leftovers: [leftoverWithoutSnapshot])
        XCTAssertFalse(uninstallPlan.canCommit)
        XCTAssertTrue(uninstallPlan.readyItems.isEmpty)
        XCTAssertEqual(uninstallPlan.blockedItems.first?.reason, .missingScanIdentity)

        // Verify untouched on disk
        _ = cleanSvc.commitExecutionPlan(cleanPlan, trashExecutor: makeIsolatedTrashExecutor(trashRoot: trashDir))
        XCTAssertTrue(FileManager.default.fileExists(atPath: latePath.path))
    }

    // MARK: - 3. R3-03: $HOME / ${HOME} Expansion, First-Write Default Seeding & Mandatory Safety Rules

    func testR303HomeVariableExpansionFirstWriteDefaultSeedingAndSafetyRules() throws {
        let sandbox = try makeSandbox(label: "r303-whitelist-parity")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches")
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        // 1. $HOME and ${HOME} expansion in PathSafetyGuard (exact + wildcard + sentinels)
        let targetDollar = "\(fakeHome.path)/Library/Caches/com.example.dollar/data.bin"
        let targetBraced = "\(fakeHome.path)/Library/Caches/com.example.braced/item.cache"
        let dsStorePath = "\(fakeHome.path)/Library/Caches/.DS_Store"
        let appleDoublePath = "\(fakeHome.path)/Library/Caches/._resource"

        let rules = [
            "$HOME/Library/Caches/com.example.dollar/*",
            "${HOME}/Library/Caches/com.example.braced",
            WhitelistService.dsStoreSentinel,
            WhitelistService.finderMetadataSentinel
        ]
        XCTAssertNotNil(PathSafetyGuard.matchingWhitelistPattern(for: targetDollar, whitelist: rules, homeDirectory: fakeHome.path))
        XCTAssertNotNil(PathSafetyGuard.matchingWhitelistPattern(for: targetBraced, whitelist: rules, homeDirectory: fakeHome.path))
        XCTAssertEqual(
            PathSafetyGuard.matchingWhitelistPattern(for: dsStorePath, whitelist: rules, homeDirectory: fakeHome.path),
            WhitelistService.dsStoreSentinel
        )
        XCTAssertEqual(
            PathSafetyGuard.matchingWhitelistPattern(for: appleDoublePath, whitelist: rules, homeDirectory: fakeHome.path),
            WhitelistService.finderMetadataSentinel
        )

        // 2. First write when ~/.config/mole/whitelist does NOT exist yet MUST preserve CLI default protections!
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        XCTAssertEqual(whitelistSvc.loadCleanProtectionOutcome(), .unconfigured(filePath: whitelistSvc.cleanProtectionFilePath))

        try whitelistSvc.addCleanProtectionPath("$HOME/Library/Caches/com.custom.keep/*")
        let writtenPatterns = try whitelistSvc.loadCleanProtectionPathsStrict()
        XCTAssertTrue(writtenPatterns.contains("$HOME/Library/Caches/com.custom.keep/*"))
        XCTAssertTrue(
            writtenPatterns.contains("$HOME/Library/Caches/ms-playwright"),
            "First write MUST seed Mole CLI DEFAULT_WHITELIST_PATTERNS rather than starting from []"
        )
        XCTAssertTrue(writtenPatterns.contains("$HOME/.ollama/models/*"))

        let rawFile = try String(contentsOfFile: whitelistSvc.cleanProtectionFilePath, encoding: .utf8)
        XCTAssertTrue(rawFile.contains("# mole_whitelist_format=2"))

        // 3. Effective clean protection patterns ALWAYS merge mandatory SAFETY_WHITELIST_PATTERNS
        try whitelistSvc.saveCleanProtectionPaths(["$HOME/Library/Caches/only-one-custom"])
        let effective = try whitelistSvc.loadEffectiveCleanProtectionPatternsStrict()
        XCTAssertTrue(effective.contains("$HOME/Library/Caches/only-one-custom"))
        XCTAssertTrue(effective.contains("$HOME/Library/Caches/com.apple.FontRegistry*"))
        XCTAssertTrue(effective.contains("$HOME/Library/Caches/CloudKit*"))
        XCTAssertTrue(effective.contains("$HOME/Library/Caches/llama.cpp"))
    }

    // MARK: - 4. R3-05: Same-Name Different Bundle ID & Dual Install Downgraded to Heuristic

    func testR305SameNameDifferentBundleIDIsDowngradedToHeuristic() async throws {
        let sandbox = try makeSandbox(label: "r305-same-name")
        let fakeHome = sandbox.appendingPathComponent("home")
        let lib = fakeHome.appendingPathComponent("Library")
        let appVendorA = sandbox.appendingPathComponent("Applications/Nova.app")
        let appVendorB = fakeHome.appendingPathComponent("Applications/Nova.app")

        try FileManager.default.createDirectory(at: appVendorA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appVendorB, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lib.appendingPathComponent("Application Support/Nova"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lib.appendingPathComponent("Caches/com.vendora.nova"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lib.appendingPathComponent("Caches/com.vendorb.nova"), withIntermediateDirectories: true)

        let installedA = InstalledApp(name: "Nova", bundleID: "com.vendora.nova", path: appVendorA.path, bundleSizeBytes: 2048)
        let service = SoftwareService(homeDirectory: fakeHome.path)
        let leftovers = await service.discoverLeftovers(for: installedA, libraryRoot: lib.path, includeMoleDryRun: false)
        let byName = Dictionary(uniqueKeysWithValues: leftovers.map { ($0.fileName, $0) })

        XCTAssertEqual(byName["Nova.app"]?.confidence, .exact)
        XCTAssertEqual(byName["Nova.app"]?.isSelected, true)
        XCTAssertEqual(byName["com.vendora.nova"]?.confidence, .exact)
        XCTAssertEqual(byName["com.vendora.nova"]?.isSelected, true)

        // Shared name-only Application Support/Nova MUST be .heuristic and NOT auto-selected
        XCTAssertEqual(byName["Nova"]?.confidence, .heuristic)
        XCTAssertEqual(byName["Nova"]?.isSelected, false)
        XCTAssertNil(byName["com.vendorb.nova"])
    }

    // MARK: - 5. R3-06: Abnormal Maintenance Outputs Never Success + Strict clean-list.txt Binding

    func testR306AbnormalOptimizeOutputsNeverSuccessAndMismatchedCleanListRejected() async throws {
        let dummyPlan = MaintenanceExecutionPlan(
            scopeCapability: .cliBatchAllNonWhitelisted,
            readyTasks: [],
            excludedTasks: [],
            blockedTasks: [],
            nonActionableTasks: [],
            blockingDatabaseApps: [],
            frozenOptimizeWhitelist: [],
            commitBlockReasons: []
        )
        let dummyPreflight = MaintenancePreflightRecheckResult(
            planID: dummyPlan.id,
            currentRunningDatabaseApps: [],
            newlyLaunchedDatabaseApps: [],
            whitelistOutcome: .unconfigured(filePath: "/tmp/wl"),
            blockReasons: []
        )

        // 1. Zero tasks parsed from exit-0 empty output -> completedWithoutFailures == false
        let emptyParsed = MoleOutputParser.parseOptimizeOutput("", isDryRun: false)
        let emptyReceipt = MaintenanceExecutionReceipt(plan: dummyPlan, preflight: dummyPreflight, scanResult: emptyParsed)
        XCTAssertFalse(emptyReceipt.completedWithoutFailures)
        XCTAssertNotNil(emptyReceipt.abnormalRunExplanation)

        // 2. All tasks skipped -> completedWithoutFailures == false
        let allSkippedOutput = """
        ➤ Finder Cache Refresh
          ✓ Skipped (whitelisted): Finder Cache Refresh
        ➤ Database Optimization
          - Database optimization unavailable
        """
        let skippedParsed = MoleOutputParser.parseOptimizeOutput(allSkippedOutput, isDryRun: false)
        let skippedReceipt = MaintenanceExecutionReceipt(plan: dummyPlan, preflight: dummyPreflight, scanResult: skippedParsed)
        XCTAssertFalse(skippedReceipt.completedWithoutFailures)
        XCTAssertNotNil(skippedReceipt.abnormalRunExplanation)

        // 3. Unknown / unrecognized message MUST NOT default to .applied
        let unknownOutput = """
        ➤ Finder Cache Refresh
          ✓ Mysterious unexpected status token XYZ
        """
        let unknownParsed = MoleOutputParser.parseOptimizeOutput(unknownOutput, isDryRun: false)
        XCTAssertEqual(unknownParsed.tasks.first?.outcome, .attention)
        let unknownReceipt = MaintenanceExecutionReceipt(plan: dummyPlan, preflight: dummyPreflight, scanResult: unknownParsed)
        XCTAssertFalse(unknownReceipt.completedWithoutFailures)

        // 4. CleanService rejects clean-list.txt with disjoint sections (concurrent/wrong-run binding)
        let sandbox = try makeSandbox(label: "r306-list-binding")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let cacheDir = fakeHome.appendingPathComponent("Library/Caches/MismatchItem")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let mismatchedCLI = try makeMockCLI(
            in: sandbox,
            name: "mo-mismatch",
            body: """
            mkdir -p "$HOME/.config/mole"
            cat > "$HOME/.config/mole/clean-list.txt" <<EOF
            # Mole Cleanup Preview - 2020-01-01 00:00:00
            === Unrelated Old Section ===
            \(cacheDir.path)  # 9.0MB
            EOF
            echo "➤ User essentials"
            echo "  ○ User app cache · 1 item, 9.0MB dry"
            echo "Detailed file list: $HOME/.config/mole/clean-list.txt"
            exit 0
            """
        )
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(cli: mismatchedCLI, whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let scan = try await cleanSvc.runDryRunScan()
        XCTAssertTrue(scan.staleDetailListRejected, "clean-list.txt with old header timestamp or disjoint sections must be rejected")
        XCTAssertTrue(scan.categories.flatMap(\.files).isEmpty)
    }

    // MARK: - 6. R3-10 & R2-02: Engine-Aligned SQLite App Catalog & WAL Exclusion

    func testR310AndR202SQLiteBlockingAppsMatchEngineAndWALFilesNotCountedAsSavings() throws {
        let sandbox = try makeSandbox(label: "r310-r202")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let messagesDir = fakeHome.appendingPathComponent("Library/Messages")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: messagesDir, withIntermediateDirectories: true)

        // Create a huge 20MB -wal file to verify OptimizeService NEVER mistakes WAL size for vacuum savings
        let walFile = messagesDir.appendingPathComponent("chat.db-wal")
        try Data(repeating: 0xAB, count: 2 * 1024 * 1024).write(to: walFile)

        // Chrome, Arc, Slack, Notes MUST NOT trigger SQLite database blocking (engine only monitors Mail, Safari, Messages)
        let unrelatedRunning = [
            RunningAppDescriptor(bundleID: "com.google.Chrome", displayName: "Google Chrome", processIdentifier: 1),
            RunningAppDescriptor(bundleID: "company.thebrowser.Browser", displayName: "Arc", processIdentifier: 2),
            RunningAppDescriptor(bundleID: "com.tinyspeck.slackmacgap", displayName: "Slack", processIdentifier: 3),
            RunningAppDescriptor(bundleID: "com.apple.Notes", displayName: "Notes", processIdentifier: 4)
        ]
        XCTAssertTrue(OptimizeDatabaseAppCatalog.matchingBlockingApps(from: unrelatedRunning).isEmpty)

        // Mail, Safari, Messages DO trigger SQLite blocking
        let engineTargets = [
            RunningAppDescriptor(bundleID: "com.apple.mail", displayName: "Mail", processIdentifier: 5),
            RunningAppDescriptor(bundleID: "com.apple.Safari", displayName: "Safari", processIdentifier: 6),
            RunningAppDescriptor(bundleID: "com.apple.MobileSMS", displayName: "Messages", processIdentifier: 7)
        ]
        let matched = OptimizeDatabaseAppCatalog.matchingBlockingApps(from: engineTargets)
        XCTAssertEqual(matched.map(\.displayName), ["Mail", "Messages", "Safari"])

        // When sqlite_vacuum is already healthy, running Mail MUST NOT block an unrelated batch
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let optSvc = OptimizeService(
            whitelistService: whitelistSvc,
            runningAppInspector: TestRunningAppInspector(apps: engineTargets),
            homeDirectory: fakeHome.path
        )
        let healthySQLiteScan = OptimizeScanResult(
            tasks: [
                OptimizeTaskItem(title: "Finder Cache Refresh", description: "Refresh caches", messages: ["Would refresh"], outcome: .wouldApply),
                OptimizeTaskItem(title: "Database Optimization", description: "SQLite", messages: ["Already optimized"], outcome: .healthy)
            ],
            wouldApplyCount: 1,
            isDryRun: true
        )
        let plan = optSvc.prepareExecutionPlan(from: healthySQLiteScan)
        XCTAssertTrue(plan.canCommit)
        let preflight = optSvc.recheckBeforeExecute(plan: plan)
        XCTAssertTrue(preflight.canProceed, "Running Mail/Safari must NOT block when sqlite_vacuum is healthy/not in readyTasks")
    }

    // MARK: - 7. R3-21: LaunchAgent Executability & Relative Path Verification

    func testR321LaunchAgentRequiresExecutableFileAndRejectsRelativePath() throws {
        let sandbox = try makeSandbox(label: "r321-launch-exec")
        let agentsDir = sandbox.appendingPathComponent("LaunchAgents")
        let binDir = sandbox.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        // 1. Existing regular file WITHOUT +x permission (0644) -> .notExecutable (binaryExists == false)
        let nonExecFile = binDir.appendingPathComponent("readme.txt")
        try Data("not a binary".utf8).write(to: nonExecFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: nonExecFile.path)

        let nonExecPlist = agentsDir.appendingPathComponent("com.test.nonexec.plist")
        let nonExecData = try PropertyListSerialization.data(
            fromPropertyList: ["Label": "com.test.nonexec", "Program": nonExecFile.path],
            format: .xml,
            options: 0
        )
        try nonExecData.write(to: nonExecPlist)

        // 2. Relative path -> .unknown (binaryExists == false)
        let relPlist = agentsDir.appendingPathComponent("com.test.relative.plist")
        let relData = try PropertyListSerialization.data(
            fromPropertyList: ["Label": "com.test.relative", "Program": "my-relative-helper"],
            format: .xml,
            options: 0
        )
        try relData.write(to: relPlist)

        // 3. Executable +x binary (0755) -> .verified (binaryExists == true)
        let execFile = binDir.appendingPathComponent("real-helper")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: execFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execFile.path)

        let execPlist = agentsDir.appendingPathComponent("com.test.exec.plist")
        let execData = try PropertyListSerialization.data(
            fromPropertyList: ["Label": "com.test.exec", "Program": execFile.path],
            format: .xml,
            options: 0
        )
        try execData.write(to: execPlist)

        let service = SoftwareService(homeDirectory: sandbox.path)
        let entries = service.loadLaunchAgents(directories: [(agentsDir.path, "User")])
        let byLabel = Dictionary(uniqueKeysWithValues: entries.map { ($0.label, $0) })

        XCTAssertEqual(byLabel["com.test.nonexec"]?.binaryStatus, .notExecutable)
        XCTAssertEqual(byLabel["com.test.nonexec"]?.binaryExists, false)

        XCTAssertEqual(byLabel["com.test.relative"]?.binaryStatus, .unknown)
        XCTAssertEqual(byLabel["com.test.relative"]?.binaryExists, false)

        XCTAssertEqual(byLabel["com.test.exec"]?.binaryStatus, .verified)
        XCTAssertEqual(byLabel["com.test.exec"]?.binaryExists, true)
    }

    // MARK: - 8. R4-02: counted under Parsing & Caches/Installers Cross-Domain Deduplication

    func testR402CountedUnderAndCrossDomainPhysicalIdentityDeduplication() throws {
        let sandbox = try makeSandbox(label: "r402-dedup")
        let fakeHome = sandbox.appendingPathComponent("home")
        let parentDir = fakeHome.appendingPathComponent("Library/Caches/Homebrew")
        let childDmg = parentDir.appendingPathComponent("tool.dmg")
        let standaloneDmg = fakeHome.appendingPathComponent("Downloads/other.dmg")
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: standaloneDmg.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 4096).write(to: childDmg)
        try Data(repeating: 0x22, count: 2048).write(to: standaloneDmg)

        let listText = """
        === Package caches ===
        \(parentDir.path)  # 10.0MB, 2 items
        \(childDmg.path)  # 4.0MB, counted under \(parentDir.path)
        """
        let parsed = MoleOutputParser.parseCleanListFile(listText, homeDirectory: fakeHome.path)
        let entries = try XCTUnwrap(parsed["Package caches"])
        XCTAssertEqual(entries.count, 2)

        let childEntry = try XCTUnwrap(entries.first(where: { $0.path == childDmg.standardizedFileURL.path }))
        XCTAssertEqual(childEntry.coveredByAncestorPath, parentDir.standardizedFileURL.path)

        let category = CleanCategory(name: "Package caches", files: entries)
        // Parent is 10 MB, child is 4 MB counted under parent -> deduplicated total MUST be 10 MB (not 14 MB)!
        let tenMB = ByteFormatting.parseHumanSize("10.0MB") ?? 0
        XCTAssertEqual(category.selectedFileBytes, tenMB, "counted under child must not double-count ancestor bytes")

        // Cross-domain deduplication between Caches and Installers
        let cachesIndex = StorageDeduplicationIndex.buildIndex(from: entries, homeDirectory: fakeHome.path)
        let instOverlap = InstallerEntry(
            fileName: "tool.dmg",
            sourceLabel: "Homebrew",
            resolvedPath: childDmg.path,
            sizeDisplay: "4.0MB",
            sizeBytes: 4_000_000,
            identitySnapshot: FileIdentitySnapshot.capture(at: childDmg.path, homeDirectory: fakeHome.path),
            isSelected: true
        )
        let instUnique = InstallerEntry(
            fileName: "other.dmg",
            sourceLabel: "Downloads",
            resolvedPath: standaloneDmg.path,
            sizeDisplay: "2.0MB",
            sizeBytes: 2_000_000,
            identitySnapshot: FileIdentitySnapshot.capture(at: standaloneDmg.path, homeDirectory: fakeHome.path),
            isSelected: true
        )

        XCTAssertTrue(cachesIndex.contains(path: instOverlap.resolvedPath, identity: instOverlap.identitySnapshot, homeDirectory: fakeHome.path))
        XCTAssertFalse(cachesIndex.contains(path: instUnique.resolvedPath, identity: instUnique.identitySnapshot, homeDirectory: fakeHome.path))

        let dedupInstallersTotal = StorageDeduplicationIndex.deduplicatedByteTotal(
            for: [instOverlap, instUnique],
            excluding: cachesIndex,
            homeDirectory: fakeHome.path
        )
        XCTAssertEqual(dedupInstallersTotal, 2_000_000, "Overlapping Homebrew installer already in Caches must be excluded from combined total")
    }

    // MARK: - 9. R3-19: Structured Enumeration Reports Read Errors Instead of Silent try? Skip

    func testR319EnumerationReportsPermissionErrorsInsteadOfSilentEmpty() async throws {
        guard geteuid() != 0 else {
            throw XCTSkip("POSIX chmod 000 permission enforcement is bypassed when running as root")
        }

        let sandbox = try makeSandbox(label: "r319-enum-errors")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let lockedRoot = sandbox.appendingPathComponent("LockedProjects")
        let lockedAgents = sandbox.appendingPathComponent("LockedLaunchAgents")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lockedRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lockedAgents, withIntermediateDirectories: true)

        try lockPermissions(lockedRoot.path, mode: 0o000)
        try lockPermissions(lockedAgents.path, mode: 0o000)

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        try whitelistSvc.saveProjectScanRoots([lockedRoot.path])
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let purgeDetailed = cleanSvc.scanConfiguredProjectArtifactsDetailed()
        XCTAssertFalse(purgeDetailed.readErrors.isEmpty, "Unreadable project scan root must report readErrors")

        let softwareSvc = SoftwareService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let appsDetailed = await softwareSvc.loadInstalledAppsDetailed(searchDirectories: [lockedRoot.path], includeMoleCLIEnrichment: false)
        XCTAssertFalse(appsDetailed.readErrors.isEmpty, "Unreadable Applications directory must report readErrors")

        let agentsDetailed = softwareSvc.loadLaunchAgentsDetailed(directories: [(lockedAgents.path, "User")])
        XCTAssertFalse(agentsDetailed.readErrors.isEmpty, "Unreadable LaunchAgents directory must report readErrors")
    }

    // MARK: - 10. R3-07: Cooperative Cancellation Stops Batch Trash Loop

    func testR307CooperativeCancellationStopsCleanCommitLoop() async throws {
        let sandbox = try makeSandbox(label: "r307-cancel-loop")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        var entries: [CleanFileEntry] = []
        for idx in 0..<5 {
            let fileURL = cachesDir.appendingPathComponent("item-\(idx).cache")
            try Data("payload-\(idx)".utf8).write(to: fileURL)
            entries.append(
                CleanFileEntry(
                    category: "Caches",
                    path: fileURL.path,
                    sizeBytes: 128,
                    sizeDisplay: "128B",
                    identitySnapshot: FileIdentitySnapshot.capture(at: fileURL.path, homeDirectory: fakeHome.path),
                    isSelected: true
                )
            )
        }

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let plan = cleanSvc.prepareExecutionPlan(from: entries)
        XCTAssertEqual(plan.readyCount, 5)

        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)
        let cancelledTask = Task<TrashBatchExecutionReport, Never> {
            // Wait until cancelled before invoking commit loop
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
            return cleanSvc.commitExecutionPlan(plan, trashExecutor: executor)
        }
        cancelledTask.cancel()
        let report = await cancelledTask.value

        XCTAssertEqual(report.trashedCount, 0, "Cancelled task must not move any remaining files to Trash")
        for entry in entries {
            XCTAssertTrue(FileManager.default.fileExists(atPath: entry.path))
        }
    }

    // MARK: - 11. P9 / R3-01: Mixed Optimize Output Must Never Short-Circuit to .healthy or .skipped

    func testP9R301MixedOptimizeOutputNeverShortCircuitsToHealthyOrSkipped() throws {
        // Exact real engine counterexample from lib/optimize/tasks.sh:686-703
        let mixedAlreadyOutput = """
        ➤ Database Optimization
          ○ Optimized 1 databases for Mail, Safari, Messages
          ○ Already optimal for 1 databases
        """
        let dryRunMixedAlready = MoleOutputParser.parseOptimizeOutput(mixedAlreadyOutput, isDryRun: true)
        let dryTaskAlready = try XCTUnwrap(dryRunMixedAlready.tasks.first)
        XCTAssertEqual(dryTaskAlready.actionID, "sqlite_vacuum")
        XCTAssertEqual(dryTaskAlready.outcome, .wouldApply, "Mixed actionable + already output must stay .wouldApply in dry-run")

        let liveMixedAlready = MoleOutputParser.parseOptimizeOutput(mixedAlreadyOutput, isDryRun: false)
        XCTAssertEqual(liveMixedAlready.tasks.first?.outcome, .applied, "Mixed actionable + already output must stay .applied on execute")

        // Mixed actionable + skipped over 100 MB safety limit
        let mixedSkippedOutput = """
        ➤ Database Optimization
          ○ Would optimize 1 databases for Mail, Safari, Messages
          ○ Skipped 1 databases over the 100 MB safety limit
        """
        let dryRunMixedSkipped = MoleOutputParser.parseOptimizeOutput(mixedSkippedOutput, isDryRun: true)
        XCTAssertEqual(dryRunMixedSkipped.tasks.first?.outcome, .wouldApply, "Mixed actionable + skipped output must stay .wouldApply")

        // Verify OptimizeService includes the mixed SQLite task in readyTasks so it cannot escape confirmation scope
        let sandbox = try makeSandbox(label: "p9-r301-mixed")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        let optSvc = OptimizeService(
            whitelistService: WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path),
            runningAppInspector: TestRunningAppInspector(apps: []),
            homeDirectory: fakeHome.path
        )
        let plan = optSvc.prepareExecutionPlan(from: dryRunMixedAlready)
        XCTAssertTrue(plan.canCommit)
        XCTAssertEqual(plan.readyTasks.map(\.actionID), ["sqlite_vacuum"])

        // Pure already / pure skipped must still classify accurately
        let pureAlready = MoleOutputParser.parseOptimizeOutput(
            "➤ Database Optimization\n  ○ Already optimal for 2 databases\n",
            isDryRun: true
        )
        XCTAssertEqual(pureAlready.tasks.first?.outcome, .healthy)

        let pureSkipped = MoleOutputParser.parseOptimizeOutput(
            "➤ Database Optimization\n  ○ Skipped 2 databases over the 100 MB safety limit\n",
            isDryRun: true
        )
        XCTAssertEqual(pureSkipped.tasks.first?.outcome, .skipped)
    }

    // MARK: - 12. P9 / R3-03: Legacy Whitelist Upgrade Preserves Implicit FINDER_METADATA & DS_STORE

    func testP9R303LegacyWhitelistUpgradePreservesImplicitFinderMetadataAndDSStore() throws {
        let sandbox = try makeSandbox(label: "p9-r303-legacy-upgrade")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)

        // 1. Seed a legacy pre-format-2 whitelist file (no format=2 header, no explicit FINDER_METADATA / DS_STORE)
        let legacyContent = """
        # Mole Whitelist - Legacy Format
        $HOME/Library/Caches/com.legacy.keepA
        $HOME/Library/Caches/com.legacy.keepB
        """
        try Data(legacyContent.utf8).write(to: URL(fileURLWithPath: whitelistSvc.cleanProtectionFilePath))

        // Adding a new rule upgrades header to format 2 AND must inherit both implicit sentinels
        try whitelistSvc.addCleanProtectionPath("$HOME/Library/Caches/com.legacy.keepC")
        let afterAddRaw = try String(contentsOfFile: whitelistSvc.cleanProtectionFilePath, encoding: .utf8)
        XCTAssertTrue(afterAddRaw.contains("# mole_whitelist_format=2"))
        let afterAddPatterns = try whitelistSvc.loadCleanProtectionPathsStrict()
        XCTAssertTrue(afterAddPatterns.contains("$HOME/Library/Caches/com.legacy.keepA"))
        XCTAssertTrue(afterAddPatterns.contains("$HOME/Library/Caches/com.legacy.keepC"))
        XCTAssertTrue(afterAddPatterns.contains(WhitelistService.finderMetadataSentinel), "Legacy upgrade via add MUST preserve FINDER_METADATA")
        XCTAssertTrue(afterAddPatterns.contains(WhitelistService.dsStoreSentinel), "Legacy upgrade via add MUST preserve DS_STORE")

        // 2. Re-seed legacy file and test removal of an unrelated rule -> must STILL preserve both implicit sentinels
        try Data(legacyContent.utf8).write(to: URL(fileURLWithPath: whitelistSvc.cleanProtectionFilePath))
        try whitelistSvc.removeCleanProtectionPath("$HOME/Library/Caches/com.legacy.keepA")
        let afterRemovePatterns = try whitelistSvc.loadCleanProtectionPathsStrict()
        XCTAssertFalse(afterRemovePatterns.contains("$HOME/Library/Caches/com.legacy.keepA"))
        XCTAssertTrue(afterRemovePatterns.contains("$HOME/Library/Caches/com.legacy.keepB"))
        XCTAssertTrue(afterRemovePatterns.contains(WhitelistService.finderMetadataSentinel), "Legacy upgrade via remove MUST preserve FINDER_METADATA")
        XCTAssertTrue(afterRemovePatterns.contains(WhitelistService.dsStoreSentinel), "Legacy upgrade via remove MUST preserve DS_STORE")

        // 3. Re-seed legacy file and test explicit removal of DS_STORE -> keeps FINDER_METADATA, honors removing DS_STORE
        try Data(legacyContent.utf8).write(to: URL(fileURLWithPath: whitelistSvc.cleanProtectionFilePath))
        try whitelistSvc.removeCleanProtectionPath(WhitelistService.dsStoreSentinel)
        let afterExplicitRemove = try whitelistSvc.loadCleanProtectionPathsStrict()
        XCTAssertTrue(afterExplicitRemove.contains(WhitelistService.finderMetadataSentinel))
        XCTAssertFalse(afterExplicitRemove.contains(WhitelistService.dsStoreSentinel))
    }

    // MARK: - 13. P9 / R3-06: Required Timestamp Header on clean-list.txt & Receipt-vs-Plan Scope Consistency

    func testP9R306MissingTimestampHeaderCleanListRejectedAndOptimizeReceiptMustMatchFrozenPlan() async throws {
        let sandbox = try makeSandbox(label: "p9-r306-strict")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let cacheDir = fakeHome.appendingPathComponent("Library/Caches/NoHeaderCache")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        // 1. Fresh mtime + matching category, but MISSING timestamp header -> MUST be rejected!
        let missingHeaderCLI = try makeMockCLI(
            in: sandbox,
            name: "mo-no-timestamp",
            body: """
            mkdir -p "$HOME/.config/mole"
            cat > "$HOME/.config/mole/clean-list.txt" <<EOF
            # Mole Cleanup Preview
            === User essentials ===
            \(cacheDir.path)  # 4.0MB
            EOF
            echo "➤ User essentials"
            echo "  ○ User app cache · 1 item, 4.0MB dry"
            echo "Detailed file list: $HOME/.config/mole/clean-list.txt"
            exit 0
            """
        )
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(cli: missingHeaderCLI, whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let noHeaderScan = try await cleanSvc.runDryRunScan()
        XCTAssertTrue(noHeaderScan.staleDetailListRejected, "clean-list.txt missing timestamp header must be rejected even when mtime & category match")
        XCTAssertTrue(noHeaderScan.categories.flatMap(\.files).isEmpty)

        // 2. MaintenanceExecutionReceipt must enforce exact set equality against frozen readyTasks
        let taskCache = OptimizeTaskItem(title: "Finder Cache Refresh", description: "Refresh", messages: ["Would refresh"], outcome: .wouldApply)
        let taskSQLite = OptimizeTaskItem(title: "Database Optimization", description: "Vacuum", messages: ["Would optimize"], outcome: .wouldApply)
        let frozenPlan = MaintenanceExecutionPlan(
            scopeCapability: .cliBatchAllNonWhitelisted,
            readyTasks: [taskCache, taskSQLite],
            excludedTasks: [],
            blockedTasks: [],
            nonActionableTasks: [],
            blockingDatabaseApps: [],
            frozenOptimizeWhitelist: [],
            commitBlockReasons: []
        )
        let preflight = MaintenancePreflightRecheckResult(
            planID: frozenPlan.id,
            currentRunningDatabaseApps: [],
            newlyLaunchedDatabaseApps: [],
            whitelistOutcome: .unconfigured(filePath: "/tmp/wl"),
            blockReasons: []
        )

        // 2a. Missing planned task (only cache_refresh applied, sqlite_vacuum absent) -> NOT green success
        let partialOutput = MoleOutputParser.parseOptimizeOutput(
            "➤ Finder Cache Refresh\n  ✓ QuickLook thumbnails refreshed\n",
            isDryRun: false
        )
        let partialReceipt = MaintenanceExecutionReceipt(plan: frozenPlan, preflight: preflight, scanResult: partialOutput)
        XCTAssertFalse(partialReceipt.completedWithoutFailures)
        XCTAssertFalse(partialReceipt.matchesFrozenPlanScope)
        XCTAssertEqual(partialReceipt.missingPlannedActionIDs, ["sqlite_vacuum"])
        XCTAssertNotNil(partialReceipt.abnormalRunExplanation)

        // 2b. Unplanned extra task applied (network_optimization applied outside frozen plan) -> NOT green success
        let extraOutput = MoleOutputParser.parseOptimizeOutput(
            """
            ➤ Finder Cache Refresh
              ✓ QuickLook thumbnails refreshed
            ➤ Database Optimization
              ✓ Optimized 1 databases for Mail, Safari, Messages
            ➤ Network Cache Refresh
              ✓ DNS cache flushed
            """,
            isDryRun: false
        )
        let extraReceipt = MaintenanceExecutionReceipt(plan: frozenPlan, preflight: preflight, scanResult: extraOutput)
        XCTAssertFalse(extraReceipt.completedWithoutFailures)
        XCTAssertFalse(extraReceipt.matchesFrozenPlanScope)
        XCTAssertEqual(extraReceipt.unexpectedAppliedActionIDs, ["network_optimization"])
        XCTAssertNotNil(extraReceipt.abnormalRunExplanation)

        // 2c. Exact match with frozen readyTasks -> green success
        let exactOutput = MoleOutputParser.parseOptimizeOutput(
            """
            ➤ Finder Cache Refresh
              ✓ QuickLook thumbnails refreshed
            ➤ Database Optimization
              ✓ Optimized 1 databases for Mail, Safari, Messages
            """,
            isDryRun: false
        )
        let exactReceipt = MaintenanceExecutionReceipt(plan: frozenPlan, preflight: preflight, scanResult: exactOutput)
        XCTAssertTrue(exactReceipt.completedWithoutFailures)
        XCTAssertTrue(exactReceipt.matchesFrozenPlanScope)
        XCTAssertNil(exactReceipt.abnormalRunExplanation)
    }

    // MARK: - 14. P9 / R2-02: Engine `cleaned (was …)` Original DB Size Never Counted as Reclaimable Savings

    func testP9R202EngineCleanedWasOriginalSizeNeverCountedAsReclaimableSavings() throws {
        // Real engine lines from lib/optimize/tasks.sh:1618, 1734
        let rawOutput = """
        ➤ Notifications
          ○ Notification Center database cleaned (was 45.2MB)
        ➤ Usage Data
          ○ Knowledge database cleaned (was 128.4MB)
        ➤ Finder Cache Refresh
          ○ Would free 12.5MB from thumbnail cache
        """
        let parsed = MoleOutputParser.parseOptimizeOutput(rawOutput, isDryRun: true)
        let byAction = Dictionary(uniqueKeysWithValues: parsed.tasks.map { ($0.actionID, $0) })

        XCTAssertNil(byAction["notification_cleanup"]?.estimatedBytes, "Original DB size `(was 45.2MB)` must NOT be treated as reclaimable savings")
        XCTAssertNil(byAction["coreduet_cleanup"]?.estimatedBytes, "Original DB size `(was 128.4MB)` must NOT be treated as reclaimable savings")
        XCTAssertEqual(byAction["cache_refresh"]?.estimatedBytes, 12_500_000, "Explicit `Would free 12.5MB` should parse accurately")
        XCTAssertEqual(parsed.totalEstimatedReclaimableBytes, 12_500_000)
    }

    // MARK: - 15. P9 / R4-02: Installers Frozen Execution Plan Excludes Caches Overlap Consistently With Net Total

    func testP9R402InstallersFrozenPlanExcludesCachesOverlapConsistentlyWithNetTotal() throws {
        let sandbox = try makeSandbox(label: "p9-r402-installers-plan")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let brewDir = fakeHome.appendingPathComponent("Library/Caches/Homebrew")
        let downloadsDir = fakeHome.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: brewDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

        let overlapDmg = brewDir.appendingPathComponent("shared.dmg")
        let uniqueDmg = downloadsDir.appendingPathComponent("standalone.dmg")
        try Data(repeating: 0xAA, count: 4096).write(to: overlapDmg)
        try Data(repeating: 0xBB, count: 2048).write(to: uniqueDmg)

        let cacheEntry = CleanFileEntry(
            category: "Package caches",
            path: overlapDmg.path,
            sizeBytes: 4_000_000,
            sizeDisplay: "4.0MB",
            identitySnapshot: FileIdentitySnapshot.capture(at: overlapDmg.path, homeDirectory: fakeHome.path),
            isSelected: true
        )
        let cachesIndex = StorageDeduplicationIndex.buildIndex(from: [cacheEntry], homeDirectory: fakeHome.path)

        let instOverlap = InstallerEntry(
            fileName: "shared.dmg",
            sourceLabel: "Homebrew",
            resolvedPath: overlapDmg.path,
            sizeDisplay: "4.0MB",
            sizeBytes: 4_000_000,
            identitySnapshot: FileIdentitySnapshot.capture(at: overlapDmg.path, homeDirectory: fakeHome.path),
            isSelected: true
        )
        let instUnique = InstallerEntry(
            fileName: "standalone.dmg",
            sourceLabel: "Downloads",
            resolvedPath: uniqueDmg.path,
            sizeDisplay: "2.0MB",
            sizeBytes: 2_000_000,
            identitySnapshot: FileIdentitySnapshot.capture(at: uniqueDmg.path, homeDirectory: fakeHome.path),
            isSelected: true
        )

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)

        // Case A: Only overlapping installer selected -> net total == 0 AND frozen plan readyBytes == 0 (cannot commit)
        let overlapOnlyNet = StorageDeduplicationIndex.deduplicatedByteTotal(
            for: [instOverlap],
            excluding: cachesIndex,
            homeDirectory: fakeHome.path
        )
        let overlapOnlyPlan = cleanSvc.prepareExecutionPlan(
            from: [instOverlap],
            excluding: cachesIndex,
            homeDirectory: fakeHome.path
        )
        XCTAssertEqual(overlapOnlyNet, 0)
        XCTAssertEqual(overlapOnlyPlan.readyBytes, overlapOnlyNet)
        XCTAssertFalse(overlapOnlyPlan.canCommit)
        XCTAssertEqual(overlapOnlyPlan.blockedItems.count, 1)

        // Case B: Overlap + unique installer -> net total == 2 MB AND frozen plan readyBytes == 2 MB (exact match!)
        let combinedNet = StorageDeduplicationIndex.deduplicatedByteTotal(
            for: [instOverlap, instUnique],
            excluding: cachesIndex,
            homeDirectory: fakeHome.path
        )
        let combinedPlan = cleanSvc.prepareExecutionPlan(
            from: [instOverlap, instUnique],
            excluding: cachesIndex,
            homeDirectory: fakeHome.path
        )
        XCTAssertEqual(combinedNet, 2_000_000)
        XCTAssertEqual(combinedPlan.readyBytes, combinedNet)
        XCTAssertEqual(combinedPlan.readyCount, 1)
        XCTAssertEqual(combinedPlan.readyPaths, [uniqueDmg.standardizedFileURL.path])
    }

    // MARK: - 16. P9 / R3-17: Disk Map Frozen Plan Carries Scan Generation & Blocks Expired Generation on Commit

    func testP9R317DiskMapFrozenPlanCarriesGenerationAndBlocksExpiredGenerationOnCommit() throws {
        let sandbox = try makeSandbox(label: "p9-r317-diskmap-gen")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        let targetFile = fakeHome.appendingPathComponent("Downloads/stale-node.bin")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: targetFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xCC, count: 4096).write(to: targetFile)

        let snapshot = try XCTUnwrap(FileIdentitySnapshot.capture(at: targetFile.path, homeDirectory: fakeHome.path))
        let candidate = CleanExecutionCandidate(
            path: targetFile.path,
            category: "Disk Map",
            sizeBytes: 4096,
            scannedIdentity: snapshot
        )

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let frozenPlan = cleanSvc.prepareExecutionPlan(
            candidates: [candidate],
            source: .diskMap,
            homeDirectory: fakeHome.path,
            scanGeneration: 42
        )
        XCTAssertEqual(frozenPlan.scanGeneration, 42)
        XCTAssertTrue(frozenPlan.isGenerationCurrent(42))
        XCTAssertFalse(frozenPlan.isGenerationCurrent(43))

        // Commit against newer generation 43 -> MUST block and leave file untouched!
        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)
        let expiredReport = cleanSvc.commitExecutionPlan(
            frozenPlan,
            expectedScanGeneration: 43,
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertEqual(expiredReport.trashedCount, 0)
        XCTAssertEqual(expiredReport.freedBytes, 0)
        XCTAssertFalse(expiredReport.failureReasons.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetFile.path), "Expired generation must block trashing")

        // Commit against matching generation 42 -> succeeds!
        let validReport = cleanSvc.commitExecutionPlan(
            frozenPlan,
            expectedScanGeneration: 42,
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertEqual(validReport.trashedCount, 1)
        XCTAssertEqual(validReport.freedBytes, 4096)
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetFile.path))
    }
}

private final class TestRunningAppInspector: RunningApplicationInspecting, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [RunningAppDescriptor]

    init(apps: [RunningAppDescriptor]) {
        self.storage = apps
    }

    var apps: [RunningAppDescriptor] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }

    func runningApplications() -> [RunningAppDescriptor] {
        apps
    }
}
