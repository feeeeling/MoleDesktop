import Darwin
import Foundation
import XCTest
@testable import MoleDesktopCore

final class Phase7R3CoreSafetyTests: XCTestCase {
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

    // MARK: - Sandbox & Mock Helpers (/tmp/mole-r3core-test-*)

    private func makeSandbox(label: String) throws -> URL {
        let url = URL(
            fileURLWithPath: "/tmp/mole-r3core-test-\(label)-\(UUID().uuidString)",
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

    private func makeMockExecutableScript(in sandbox: URL, name: String = "mo", body: String) throws -> MoleCLI {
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

    // MARK: - 1. R3-02 & R3-08: FileIdentitySnapshot, .alreadyInTrash & Non-Silent trashExecutor

    func testFileIdentityReplacementAndParentRedirectionAreBlocked() throws {
        let sandbox = try makeSandbox(label: "identity")
        let fakeHome = sandbox.appendingPathComponent("home")
        let caches = fakeHome.appendingPathComponent("Library/Caches/AppCache")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)

        let targetFile = caches.appendingPathComponent("session.cache")
        try Data("original-cache-payload".utf8).write(to: targetFile)

        guard let originalIdentity = FileIdentitySnapshot.capture(at: targetFile.path, homeDirectory: fakeHome.path) else {
            XCTFail("Expected FileIdentitySnapshot capture to succeed")
            return
        }
        XCTAssertFalse(originalIdentity.isSymbolicLink)

        // Replace the file at the exact same path with a newly created file (different inode)
        try FileManager.default.removeItem(at: targetFile)
        // Create an unrelated spacer file first to guarantee a fresh inode allocation on APFS
        let spacerFile = caches.appendingPathComponent("spacer.dat")
        try Data("spacer".utf8).write(to: spacerFile)
        let replacementFile = caches.appendingPathComponent("replacement.tmp")
        try Data("important-user-document".utf8).write(to: replacementFile)
        try FileManager.default.moveItem(at: replacementFile, to: targetFile)

        let report = PathSafetyGuard.revalidateBeforeCommit(
            paths: [targetFile.path],
            expectedIdentities: [originalIdentity.standardizedPath: originalIdentity],
            homeDirectory: fakeHome.path
        )
        XCTAssertTrue(report.readyPaths.isEmpty)
        XCTAssertEqual(report.blockedItems.count, 1)
        if case .identityChanged(let detail) = report.blockedItems[0].reason {
            XCTAssertTrue(detail.contains("inode") || detail.contains("changed"))
        } else {
            XCTFail("Expected .identityChanged block reason, got \(report.blockedItems[0].reason)")
        }

        // Direct safeTrashItemDetailed must also block and leave the replacement file untouched
        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)
        let outcome = PathSafetyGuard.safeTrashItemDetailed(
            at: targetFile.path,
            expectedIdentity: originalIdentity,
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertFalse(outcome.didMoveToTrash)
        if case .identityChanged = outcome {
            XCTAssertTrue(FileManager.default.fileExists(atPath: targetFile.path))
        } else {
            XCTFail("Expected .identityChanged outcome, got \(outcome)")
        }

        // Parent directory symlink redirection must also be caught via resolvedParentPath mismatch
        let redirectedDir = fakeHome.appendingPathComponent("Library/Caches/RedirectParent")
        let victimDir = fakeHome.appendingPathComponent("ImportantVault")
        try FileManager.default.createDirectory(at: redirectedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: victimDir, withIntermediateDirectories: true)
        let childInRedirect = redirectedDir.appendingPathComponent("payload.bin")
        let victimChild = victimDir.appendingPathComponent("payload.bin")
        try Data("safe".utf8).write(to: childInRedirect)
        try Data("secret".utf8).write(to: victimChild)

        let preRedirectIdentity = try XCTUnwrap(
            FileIdentitySnapshot.capture(at: childInRedirect.path, homeDirectory: fakeHome.path)
        )
        try FileManager.default.removeItem(at: redirectedDir)
        try FileManager.default.createSymbolicLink(at: redirectedDir, withDestinationURL: victimDir)

        let redirectOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: childInRedirect.path,
            expectedIdentity: preRedirectIdentity,
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertFalse(redirectOutcome.didMoveToTrash)
        if case .identityChanged = redirectOutcome {
            XCTAssertTrue(FileManager.default.fileExists(atPath: victimChild.path))
        } else {
            XCTFail("Expected .identityChanged on parent symlink redirection, got \(redirectOutcome)")
        }
    }

    func testAlreadyInTrashAndNilTrashExecutorNeverReportSuccessAndPreserveAllFailures() throws {
        let sandbox = try makeSandbox(label: "trash-safety")
        let fakeHome = sandbox.appendingPathComponent("home")
        let userTrash = fakeHome.appendingPathComponent(".Trash")
        let externalTrashes = sandbox.appendingPathComponent("Volumes/USB/.Trashes/501")
        let caches = fakeHome.appendingPathComponent("Library/Caches")
        try FileManager.default.createDirectory(at: userTrash, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalTrashes, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)

        let itemInUserTrash = userTrash.appendingPathComponent("old.dmg")
        let itemInExternalTrash = externalTrashes.appendingPathComponent("archived.zip")
        try Data("trash1".utf8).write(to: itemInUserTrash)
        try Data("trash2".utf8).write(to: itemInExternalTrash)

        XCTAssertTrue(PathSafetyGuard.isInTrash(itemInUserTrash.path, homeDirectory: fakeHome.path))
        XCTAssertTrue(PathSafetyGuard.isInTrash(userTrash.path, homeDirectory: fakeHome.path))
        XCTAssertTrue(PathSafetyGuard.isInTrash(itemInExternalTrash.path, homeDirectory: fakeHome.path))

        let report = PathSafetyGuard.revalidateBeforeCommit(
            paths: [itemInUserTrash.path, itemInExternalTrash.path],
            homeDirectory: fakeHome.path
        )
        XCTAssertTrue(report.readyPaths.isEmpty)
        XCTAssertEqual(report.blockedItems.map(\.reason), [.alreadyInTrash, .alreadyInTrash])

        let directTrashOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: itemInUserTrash.path,
            homeDirectory: fakeHome.path
        )
        XCTAssertEqual(directTrashOutcome, .alreadyInTrash(path: itemInUserTrash.standardizedFileURL.path))
        XCTAssertFalse(directTrashOutcome.didMoveToTrash)

        // Fault injection: trashExecutor returning nil MUST return .failed and NEVER .trashed
        let fileA = caches.appendingPathComponent("alpha.cache")
        let fileB = caches.appendingPathComponent("beta.cache")
        try Data("a".utf8).write(to: fileA)
        try Data("b".utf8).write(to: fileB)

        let nilReturningExecutor: PathSafetyGuard.TrashExecutor = { _ in nil }
        let nilOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: fileA.path,
            homeDirectory: fakeHome.path,
            trashExecutor: nilReturningExecutor
        )
        XCTAssertFalse(nilOutcome.didMoveToTrash)
        if case .failed(let failedPath, _) = nilOutcome {
            XCTAssertEqual(failedPath, fileA.standardizedFileURL.path)
        } else {
            XCTFail("Expected .failed when trashExecutor returns nil, got \(nilOutcome)")
        }

        // Batch execution must retain ALL partial failure reasons, not just the first
        let whitelistSvc = WhitelistService(
            configDirectory: sandbox.appendingPathComponent("config/mole").path,
            homeDirectory: fakeHome.path
        )
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let snapA = FileIdentitySnapshot.capture(at: fileA.path, homeDirectory: fakeHome.path)
        let snapB = FileIdentitySnapshot.capture(at: fileB.path, homeDirectory: fakeHome.path)
        let snapTrash = FileIdentitySnapshot.capture(at: itemInUserTrash.path, homeDirectory: fakeHome.path)
        let entries = [
            CleanFileEntry(category: "Caches", path: fileA.path, sizeBytes: 100, sizeDisplay: "100B", identitySnapshot: snapA, isSelected: true),
            CleanFileEntry(category: "Caches", path: fileB.path, sizeBytes: 200, sizeDisplay: "200B", identitySnapshot: snapB, isSelected: true),
            CleanFileEntry(category: "Caches", path: itemInUserTrash.path, sizeBytes: 300, sizeDisplay: "300B", identitySnapshot: snapTrash, isSelected: true)
        ]
        let plan = cleanSvc.prepareExecutionPlan(from: entries)
        XCTAssertEqual(plan.readyCount, 2)
        XCTAssertEqual(plan.blockedItems.count, 1)

        let batchReport = cleanSvc.commitExecutionPlan(plan, trashExecutor: nilReturningExecutor)
        XCTAssertEqual(batchReport.trashedCount, 0)
        XCTAssertEqual(batchReport.freedBytes, 0)
        XCTAssertEqual(batchReport.failureReasons.count, 3, "Must preserve 1 pre-block + 2 execution failures in full")
    }

    // MARK: - 2. R3-03: WhitelistService Fail-Closed & Domain Isolation

    func testWhitelistServiceFailClosedOnUnreadableOrCorruptedConfigAndIsolatesDomains() throws {
        let sandbox = try makeSandbox(label: "whitelist-failclosed")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = sandbox.appendingPathComponent("config/mole")
        let caches = fakeHome.appendingPathComponent("Library/Caches")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)

        let svc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let candidateFile = caches.appendingPathComponent("important.cache")
        try Data("payload".utf8).write(to: candidateFile)

        // 1. Genuinely unconfigured -> .unconfigured (safe empty)
        XCTAssertEqual(svc.loadCleanProtectionOutcome(), .unconfigured(filePath: svc.cleanProtectionFilePath))
        XCTAssertEqual(try svc.loadCleanProtectionPathsStrict(), [])

        // 2. Domain isolation across Clean, Optimize, and Software Uninstall whitelists
        try svc.saveCleanProtectionPaths(["~/Library/Caches/clean-only"])
        try svc.saveOptimizeProtectionPaths(["network_optimization"])
        try svc.saveUninstallProtectionPaths(["/Applications/ProtectedApp.app"])

        XCTAssertEqual(try svc.loadCleanProtectionPathsStrict(), ["~/Library/Caches/clean-only"])
        XCTAssertEqual(try svc.loadOptimizeProtectionPathsStrict(), ["network_optimization"])
        XCTAssertEqual(try svc.loadUninstallProtectionPathsStrict(), ["/Applications/ProtectedApp.app"])

        // 3. Corrupted binary NUL / invalid UTF-8 content -> Fail-Closed!
        try Data([0xFF, 0xFE, 0x00, 0x80]).write(to: URL(fileURLWithPath: svc.cleanProtectionFilePath))
        let corruptedOutcome = svc.loadCleanProtectionOutcome()
        XCTAssertFalse(corruptedOutcome.isSafeToProceed)
        XCTAssertThrowsError(try svc.loadCleanProtectionPathsStrict())
        XCTAssertThrowsError(try svc.addCleanProtectionPath("~/Library/Caches/do-not-clobber"))

        let cleanSvc = CleanService(whitelistService: svc, homeDirectory: fakeHome.path)
        let corruptedPlan = cleanSvc.prepareExecutionPlan(from: [
            CleanFileEntry(category: "Caches", path: candidateFile.path, sizeBytes: 512, sizeDisplay: "512B", isSelected: true)
        ])
        XCTAssertFalse(corruptedPlan.canCommit)
        XCTAssertTrue(corruptedPlan.readyItems.isEmpty)
        XCTAssertNotNil(corruptedPlan.whitelistLoadError)
        if case .whitelistUnavailable = corruptedPlan.blockedItems.first?.reason {
            // expected fail-closed block
        } else {
            XCTFail("Expected .whitelistUnavailable block reason")
        }

        // 4. Permission denied (chmod 000 on whitelist file) -> Fail-Closed!
        if geteuid() != 0 {
            try Data("~/Library/Caches/protected\n".utf8).write(to: URL(fileURLWithPath: svc.cleanProtectionFilePath))
            try lockPermissions(svc.cleanProtectionFilePath, mode: 0o000)

            let permOutcome = svc.loadCleanProtectionOutcome()
            XCTAssertFalse(permOutcome.isSafeToProceed)
            if case .failed(_, .permissionDenied) = permOutcome {
                // expected
            } else {
                XCTFail("Expected .permissionDenied outcome, got \(permOutcome)")
            }

            let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)
            let trashResult = PathSafetyGuard.safeTrashItemDetailed(
                at: candidateFile.path,
                whitelistOutcome: permOutcome,
                homeDirectory: fakeHome.path,
                trashExecutor: executor
            )
            XCTAssertFalse(trashResult.didMoveToTrash)
            if case .whitelistUnavailable = trashResult {
                XCTAssertTrue(FileManager.default.fileExists(atPath: candidateFile.path))
            } else {
                XCTFail("Expected .whitelistUnavailable from safeTrashItemDetailed, got \(trashResult)")
            }
        }
    }

    // MARK: - 3. R3-04: Immutable CleanExecutionPlan Snapshot Freezing

    func testImmutableCleanExecutionPlanFreezesSelectionBytesAndIdentities() throws {
        let sandbox = try makeSandbox(label: "clean-plan")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = sandbox.appendingPathComponent("config/mole")
        let caches = fakeHome.appendingPathComponent("Library/Caches")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)

        let approvedA = caches.appendingPathComponent("approved-a.cache")
        let approvedB = caches.appendingPathComponent("approved-b.cache")
        let unselectedC = caches.appendingPathComponent("unselected-c.cache")
        let missingThenAppears = caches.appendingPathComponent("late-arrival.cache")

        try Data(repeating: 0x11, count: 1_000).write(to: approvedA)
        try Data(repeating: 0x22, count: 2_500).write(to: approvedB)
        try Data(repeating: 0x33, count: 9_000).write(to: unselectedC)

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let cleanSvc = CleanService(whitelistService: whitelistSvc, homeDirectory: fakeHome.path)

        let snapApprovedA = FileIdentitySnapshot.capture(at: approvedA.path, homeDirectory: fakeHome.path)
        let snapApprovedB = FileIdentitySnapshot.capture(at: approvedB.path, homeDirectory: fakeHome.path)
        let snapUnselectedC = FileIdentitySnapshot.capture(at: unselectedC.path, homeDirectory: fakeHome.path)

        var mutableEntries: [CleanFileEntry] = [
            CleanFileEntry(category: "Caches", path: approvedA.path, sizeBytes: 1_000, sizeDisplay: "1KB", identitySnapshot: snapApprovedA, isSelected: true),
            CleanFileEntry(category: "Caches", path: approvedB.path, sizeBytes: 2_500, sizeDisplay: "2.5KB", identitySnapshot: snapApprovedB, isSelected: true),
            CleanFileEntry(category: "Caches", path: unselectedC.path, sizeBytes: 9_000, sizeDisplay: "9KB", identitySnapshot: snapUnselectedC, isSelected: false),
            CleanFileEntry(category: "Caches", path: missingThenAppears.path, sizeBytes: 5_000, sizeDisplay: "5KB", identitySnapshot: nil, isSelected: true)
        ]
        // Also inject 10 extra missing items to prove blockedItems never truncates at 8
        for idx in 0..<10 {
            mutableEntries.append(
                CleanFileEntry(
                    category: "Caches",
                    path: caches.appendingPathComponent("missing-\(idx).tmp").path,
                    sizeBytes: 100,
                    sizeDisplay: "100B",
                    isSelected: true
                )
            )
        }

        let plan = cleanSvc.prepareExecutionPlan(from: mutableEntries)
        XCTAssertEqual(plan.readyCount, 2)
        XCTAssertEqual(plan.readyBytes, 3_500, "readyBytes must equal exact sum of readyItems only")
        XCTAssertEqual(plan.blockedItems.count, 11, "All 11 blocked items must be preserved without UI truncation")

        // Mutate external selections AND create the previously-missing file after plan freeze
        for i in mutableEntries.indices {
            mutableEntries[i].isSelected = true
        }
        try Data("appeared-after-confirm".utf8).write(to: missingThenAppears)

        // Commit the frozen plan: neither unselectedC nor late-arrival.cache may be touched!
        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)
        let receipt = cleanSvc.commitExecutionPlan(plan, trashExecutor: executor)

        XCTAssertEqual(receipt.trashedCount, 2)
        XCTAssertEqual(receipt.freedBytes, 3_500)
        XCTAssertFalse(FileManager.default.fileExists(atPath: approvedA.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: approvedB.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unselectedC.path), "Unselected item must remain untouched")
        XCTAssertTrue(FileManager.default.fileExists(atPath: missingThenAppears.path), "Blocked item that appeared later must never sneak into commit")
    }

    // MARK: - 4. R3-05 & R3-09: SoftwareService Conservative Matching & Running-App Uninstall Blocking

    func testSoftwareServiceDistinguishesExactSharedAndHeuristicLeftoversAndRejectsWideSubstrings() async throws {
        let sandbox = try makeSandbox(label: "software-matching")
        let fakeHome = sandbox.appendingPathComponent("home")
        let appBundle = fakeHome.appendingPathComponent("Applications/AcmeStudio.app")
        let lib = fakeHome.appendingPathComponent("Library")

        let dirs = [
            "Caches/com.acme.studio",                          // exact -> checked
            "Caches/com.acme.studio.ShipIt",                   // heuristic -> unchecked
            "Caches/acmestudio-updater",                       // heuristic -> unchecked
            "Caches/com.acme.studiopro",                       // unrelated neighbor -> MUST NOT MATCH
            "Application Support/AcmeStudio",                  // exact -> checked
            "Application Support/AcmeStudio_Plugins",          // heuristic -> unchecked
            "Application Support/AcmeStudioCloud",             // unanchored neighbor -> MUST NOT MATCH
            "Application Support/Studio",                      // generic substring -> MUST NOT MATCH
            "Group Containers/group.com.acme.studio",          // sharedOrGroup -> unchecked
            "Group Containers/N4RA379GBW.group.com.acme.studio", // sharedOrGroup -> unchecked
            "Group Containers/com.other.acme.studio",          // unanchored -> MUST NOT MATCH
            "Saved Application State/com.acme.studio.savedState" // exact -> checked
        ]
        try FileManager.default.createDirectory(at: appBundle, withIntermediateDirectories: true)
        for sub in dirs {
            let url = lib.appendingPathComponent(sub)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(repeating: 0x41, count: 256).write(to: url.appendingPathComponent("data.bin"))
        }

        let prefs = lib.appendingPathComponent("Preferences")
        let launchAgents = lib.appendingPathComponent("LaunchAgents")
        try FileManager.default.createDirectory(at: prefs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)

        try Data("plist".utf8).write(to: prefs.appendingPathComponent("com.acme.studio.plist")) // exact -> checked
        try Data("plist".utf8).write(to: prefs.appendingPathComponent("com.acme.studio.helper.plist")) // heuristic -> unchecked
        try Data("plist".utf8).write(to: prefs.appendingPathComponent("my.com.acme.studio.plist")) // unanchored -> MUST NOT MATCH
        try Data("plist".utf8).write(to: launchAgents.appendingPathComponent("com.acme.studio.agent.plist")) // heuristic -> unchecked
        try Data("plist".utf8).write(to: launchAgents.appendingPathComponent("AcmeStudio.plist")) // name-only LaunchAgent -> MUST NOT MATCH

        let app = InstalledApp(
            name: "AcmeStudio",
            bundleID: "com.acme.studio",
            path: appBundle.path,
            bundleSizeBytes: 4096
        )

        let runningInspector = MutableRunningAppInspector(apps: [])
        let whitelistSvc = WhitelistService(
            configDirectory: sandbox.appendingPathComponent("config/mole").path,
            homeDirectory: fakeHome.path
        )
        let service = SoftwareService(
            whitelistService: whitelistSvc,
            runningAppInspector: runningInspector,
            homeDirectory: fakeHome.path
        )

        let leftovers = await service.discoverLeftovers(for: app, libraryRoot: lib.path, includeMoleDryRun: false)
        let byName = Dictionary(uniqueKeysWithValues: leftovers.map { ($0.fileName, $0) })

        // High-confidence exact items MUST be selected by default (app bundle + exact Bundle ID only, R3-05)
        XCTAssertEqual(byName["AcmeStudio.app"]?.confidence, .exact)
        XCTAssertEqual(byName["AcmeStudio.app"]?.isSelected, true)
        XCTAssertEqual(byName["com.acme.studio"]?.confidence, .exact)
        XCTAssertEqual(byName["com.acme.studio"]?.isSelected, true)
        // R3-05: Name-only directory without Bundle ID ownership MUST be downgraded to .heuristic (unchecked)
        XCTAssertEqual(byName["AcmeStudio"]?.confidence, .heuristic)
        XCTAssertEqual(byName["AcmeStudio"]?.isSelected, false)
        XCTAssertEqual(byName["com.acme.studio.plist"]?.confidence, .exact)
        XCTAssertEqual(byName["com.acme.studio.plist"]?.isSelected, true)
        XCTAssertEqual(byName["com.acme.studio.savedState"]?.confidence, .exact)
        XCTAssertEqual(byName["com.acme.studio.savedState"]?.isSelected, true)

        // Shared Group Containers & heuristic helpers MUST default to unselected
        XCTAssertEqual(byName["group.com.acme.studio"]?.confidence, .sharedOrGroup)
        XCTAssertEqual(byName["group.com.acme.studio"]?.isSelected, false)
        XCTAssertEqual(byName["N4RA379GBW.group.com.acme.studio"]?.confidence, .sharedOrGroup)
        XCTAssertEqual(byName["N4RA379GBW.group.com.acme.studio"]?.isSelected, false)
        XCTAssertEqual(byName["com.acme.studio.ShipIt"]?.confidence, .heuristic)
        XCTAssertEqual(byName["com.acme.studio.ShipIt"]?.isSelected, false)
        XCTAssertEqual(byName["acmestudio-updater"]?.confidence, .heuristic)
        XCTAssertEqual(byName["acmestudio-updater"]?.isSelected, false)
        XCTAssertEqual(byName["AcmeStudio_Plugins"]?.confidence, .heuristic)
        XCTAssertEqual(byName["AcmeStudio_Plugins"]?.isSelected, false)
        XCTAssertEqual(byName["com.acme.studio.helper.plist"]?.confidence, .heuristic)
        XCTAssertEqual(byName["com.acme.studio.helper.plist"]?.isSelected, false)
        XCTAssertEqual(byName["com.acme.studio.agent.plist"]?.confidence, .heuristic)
        XCTAssertEqual(byName["com.acme.studio.agent.plist"]?.isSelected, false)

        // Unanchored substrings and neighbor apps MUST NOT appear at all
        XCTAssertNil(byName["com.acme.studiopro"])
        XCTAssertNil(byName["AcmeStudioCloud"])
        XCTAssertNil(byName["Studio"])
        XCTAssertNil(byName["com.other.acme.studio"])
        XCTAssertNil(byName["my.com.acme.studio.plist"])
        XCTAssertNil(byName["AcmeStudio.plist"])

        // R3-09: Running app detection blocks UninstallExecutionPlan AND aborts commit if launched mid-confirmation
        let planWhileClosed = service.prepareUninstallPlan(for: app, leftovers: leftovers)
        XCTAssertTrue(planWhileClosed.canCommit)

        // Simulate user launching AcmeStudio right before clicking Confirm
        runningInspector.apps = [
            RunningAppDescriptor(
                bundleID: "",
                displayName: "AcmeStudio",
                processIdentifier: 4242,
                bundleURL: nil,
                executableURL: appBundle.appendingPathComponent("Contents/MacOS/AcmeStudio")
            )
        ]
        let trashDir = sandbox.appendingPathComponent(".Trash")
        let receipt = service.commitUninstallPlan(
            planWhileClosed,
            trashExecutor: makeIsolatedTrashExecutor(trashRoot: trashDir)
        )
        XCTAssertTrue(receipt.didAbortBeforeTrash)
        XCTAssertEqual(receipt.batchReport.trashedCount, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: appBundle.path))
    }

    // MARK: - 5. R3-06 & R3-01/R3-10: Non-Zero Exit Blocking, Anti-Stale clean-list.txt & Maintenance Scope

    func testNonZeroExitCodeBlocksSuccessAndStaleCleanListIsRejected() async throws {
        let sandbox = try makeSandbox(label: "cli-exit-and-stale")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)

        // 1. Failing CLI script (exit 2) must throw MoleCLIError.executionFailed across MoleCLI, CleanService, OptimizeService
        let failingCLI = try makeMockExecutableScript(
            in: sandbox,
            name: "mo-fail",
            body: """
            echo "➤ User essentials"
            echo "  ○ User app cache · 10 items, 50.0MB dry"
            echo "fatal simulated failure" >&2
            exit 2
            """
        )
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let failingCleanSvc = CleanService(cli: failingCLI, whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let failingOptSvc = OptimizeService(cli: failingCLI, whitelistService: whitelistSvc, homeDirectory: fakeHome.path)

        do {
            _ = try await failingCleanSvc.runDryRunScan()
            XCTFail("Expected CleanService.runDryRunScan to throw on exit code 2")
        } catch let MoleCLIError.executionFailed(code, message) {
            XCTAssertEqual(code, 2)
            XCTAssertTrue(message.contains("fatal simulated failure"))
        }

        do {
            _ = try await failingOptSvc.runOptimize()
            XCTFail("Expected OptimizeService.runOptimize to throw on exit code 2")
        } catch let MoleCLIError.executionFailed(code, _) {
            XCTAssertEqual(code, 2)
        }

        // 2. Stale clean-list.txt from an old session MUST NOT be reused when CLI does not refresh it
        let externalStaleList = sandbox.appendingPathComponent("stale-clean-list.txt")
        let staleCachePath = fakeHome.appendingPathComponent("Library/Caches/OldGhostCache").path
        try Data("=== User essentials ===\n\(staleCachePath)  # 88.0MB\n".utf8).write(to: externalStaleList)
        let tenMinutesAgo = Date().addingTimeInterval(-600)
        try FileManager.default.setAttributes([.modificationDate: tenMinutesAgo], ofItemAtPath: externalStaleList.path)

        // Also seed a stale default ~/.config/mole/clean-list.txt
        let defaultCleanList = configDir.appendingPathComponent("clean-list.txt")
        try Data("=== User essentials ===\n\(staleCachePath)  # 88.0MB\n".utf8).write(to: defaultCleanList)
        try FileManager.default.setAttributes([.modificationDate: tenMinutesAgo], ofItemAtPath: defaultCleanList.path)

        let noRefreshCLI = try makeMockExecutableScript(
            in: sandbox,
            name: "mo-stale",
            body: """
            echo "➤ User essentials"
            echo "  ○ User app cache · 1 item, 12.0MB dry"
            echo "Detailed file list: \(externalStaleList.path)"
            exit 0
            """
        )
        let staleCleanSvc = CleanService(cli: noRefreshCLI, whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let staleScan = try await staleCleanSvc.runDryRunScan()
        XCTAssertTrue(staleScan.staleDetailListRejected, "Stale clean-list.txt must be explicitly rejected")
        XCTAssertTrue(staleScan.categories.flatMap(\.files).isEmpty, "Stale file paths must not pollute scan result")
        XCTAssertFalse(FileManager.default.fileExists(atPath: defaultCleanList.path), "Pre-existing stale default clean-list.txt must be cleared")

        // 3. Freshly written clean-list.txt during the current dry-run IS accepted
        let freshCacheDir = fakeHome.appendingPathComponent("Library/Caches/FreshCache")
        try FileManager.default.createDirectory(at: freshCacheDir, withIntermediateDirectories: true)
        let freshCLI = try makeMockExecutableScript(
            in: sandbox,
            name: "mo-fresh",
            body: """
            mkdir -p "$HOME/.config/mole"
            cat > "$HOME/.config/mole/clean-list.txt" <<EOF
            # Mole Cleanup Preview - $(date '+%Y-%m-%d %H:%M:%S')
            === User essentials ===
            \(freshCacheDir.path)  # 12.0MB
            EOF
            echo "➤ User essentials"
            echo "  ○ User app cache · 1 item, 12.0MB dry"
            echo "Detailed file list: $HOME/.config/mole/clean-list.txt"
            exit 0
            """
        )
        let freshCleanSvc = CleanService(cli: freshCLI, whitelistService: whitelistSvc, homeDirectory: fakeHome.path)
        let freshScan = try await freshCleanSvc.runDryRunScan()
        XCTAssertFalse(freshScan.staleDetailListRejected)
        XCTAssertEqual(freshScan.categories.flatMap(\.files).count, 1)
        XCTAssertNotNil(freshScan.categories.flatMap(\.files).first?.identitySnapshot)
    }

    func testOptimizeScopeContractStructuredBenefitsAndInstantRunningAppRecheck() throws {
        let sandbox = try makeSandbox(label: "optimize-plan")
        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = sandbox.appendingPathComponent("config/mole")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)

        let runningInspector = MutableRunningAppInspector(apps: [])
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let optSvc = OptimizeService(
            whitelistService: whitelistSvc,
            runningAppInspector: runningInspector,
            homeDirectory: fakeHome.path,
            executionScopeCapability: .cliBatchAllNonWhitelisted
        )

        let scan = OptimizeScanResult(
            tasks: [
                OptimizeTaskItem(
                    title: "Finder Cache Refresh",
                    description: "Refresh QuickLook thumbnails and Icon Services cache.",
                    messages: ["QuickLook thumbnails refreshed"],
                    outcome: .wouldApply,
                    estimatedBytes: 420_000_000
                ),
                OptimizeTaskItem(
                    title: "Database Optimization",
                    description: "Vacuum SQLite databases.",
                    messages: ["Optimized databases"],
                    outcome: .wouldApply,
                    estimatedBytes: 185_000_000
                )
            ],
            wouldApplyCount: 2,
            isDryRun: true
        )

        // Unchecking a single task under batch-only CLI MUST block silent full-batch commit
        let partialPlan = optSvc.prepareExecutionPlan(from: scan, excludedTaskIDs: ["cache_refresh"])
        XCTAssertFalse(partialPlan.canCommit)
        XCTAssertTrue(partialPlan.commitBlockReasons.contains(.cliBatchCannotExcludeTasks(excludedActionIDs: ["cache_refresh"])))

        // Full ready batch with no running DB apps CAN commit and exposes structured readyEstimatedBytes
        let fullPlan = optSvc.prepareExecutionPlan(from: scan)
        XCTAssertTrue(fullPlan.canCommit)
        XCTAssertEqual(fullPlan.readyEstimatedBytes, 605_000_000)

        // Instant secondary recheck before execute catches engine-monitored SQLite apps (Mail / Safari / Messages, R3-10)
        runningInspector.apps = [
            RunningAppDescriptor(bundleID: "com.apple.mail", displayName: "Mail", processIdentifier: 9001),
            RunningAppDescriptor(bundleID: "com.apple.Safari", displayName: "Safari", processIdentifier: 9002)
        ]
        let preflight = optSvc.recheckBeforeExecute(plan: fullPlan)
        XCTAssertFalse(preflight.canProceed)
        XCTAssertEqual(preflight.newlyLaunchedDatabaseApps.count, 2)
    }

    // MARK: - 6. R3-21: Malformed or Program-less LaunchAgents Plists Never Report binaryExists = true

    func testLaunchAgentsMalformedOrProgramlessPlistsNeverMisreportBinaryVerified() throws {
        let sandbox = try makeSandbox(label: "launch-agents")
        let agentsDir = sandbox.appendingPathComponent("LaunchAgents")
        let binDir = sandbox.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let realExec = binDir.appendingPathComponent("valid-helper")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: realExec)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: realExec.path)

        // 1. Corrupt non-XML plist -> .unreadable (binaryExists == false)
        let corruptPath = agentsDir.appendingPathComponent("com.test.corrupt.plist")
        try Data("<<<NOT A VALID PLIST>>>".utf8).write(to: corruptPath)

        // 2. Valid dictionary plist missing both Program and ProgramArguments -> .missing (binaryExists == false)
        let missingKeyPath = agentsDir.appendingPathComponent("com.test.noprog.plist")
        let noProgDict: [String: Any] = ["Label": "com.test.noprog", "RunAtLoad": true]
        let noProgData = try PropertyListSerialization.data(fromPropertyList: noProgDict, format: .xml, options: 0)
        try noProgData.write(to: missingKeyPath)

        // 3. Valid plist with empty ProgramArguments array -> .missing (binaryExists == false)
        let emptyArgsPath = agentsDir.appendingPathComponent("com.test.emptyargs.plist")
        let emptyArgsDict: [String: Any] = ["Label": "com.test.emptyargs", "ProgramArguments": [String]()]
        let emptyArgsData = try PropertyListSerialization.data(fromPropertyList: emptyArgsDict, format: .xml, options: 0)
        try emptyArgsData.write(to: emptyArgsPath)

        // 4. Valid plist referencing nonexistent binary -> .missing (binaryExists == false)
        let missingBinPath = agentsDir.appendingPathComponent("com.test.deadbin.plist")
        let deadBinDict: [String: Any] = [
            "Label": "com.test.deadbin",
            "Program": sandbox.appendingPathComponent("nonexistent/daemon").path
        ]
        let deadBinData = try PropertyListSerialization.data(fromPropertyList: deadBinDict, format: .xml, options: 0)
        try deadBinData.write(to: missingBinPath)

        // 5. Valid plist referencing real executable -> .verified (binaryExists == true)
        let validPath = agentsDir.appendingPathComponent("com.test.valid.plist")
        let validDict: [String: Any] = [
            "Label": "com.test.valid",
            "ProgramArguments": [realExec.path, "--daemon"]
        ]
        let validData = try PropertyListSerialization.data(fromPropertyList: validDict, format: .xml, options: 0)
        try validData.write(to: validPath)

        let service = SoftwareService(homeDirectory: sandbox.path)
        let entries = service.loadLaunchAgents(directories: [(agentsDir.path, "User")])
        let byLabel = Dictionary(uniqueKeysWithValues: entries.map { ($0.label, $0) })

        XCTAssertEqual(byLabel["com.test.corrupt"]?.binaryStatus, .unreadable)
        XCTAssertEqual(byLabel["com.test.corrupt"]?.binaryExists, false)

        XCTAssertEqual(byLabel["com.test.noprog"]?.binaryStatus, .missing)
        XCTAssertEqual(byLabel["com.test.noprog"]?.binaryExists, false)

        XCTAssertEqual(byLabel["com.test.emptyargs"]?.binaryStatus, .missing)
        XCTAssertEqual(byLabel["com.test.emptyargs"]?.binaryExists, false)

        XCTAssertEqual(byLabel["com.test.deadbin"]?.binaryStatus, .missing)
        XCTAssertEqual(byLabel["com.test.deadbin"]?.binaryExists, false)

        XCTAssertEqual(byLabel["com.test.valid"]?.binaryStatus, .verified)
        XCTAssertEqual(byLabel["com.test.valid"]?.binaryExists, true)
    }

    // MARK: - 7. R3-17 & R3-20: Disk Map Unreadable Directory vs Truly Empty & Telemetry Missing States

    func testDiskMapMarksPermissionDeniedExplicitlyInsteadOfSpoofingEmptyDirectoryAndValidatesGeneration() async throws {
        guard geteuid() != 0 else {
            throw XCTSkip("POSIX chmod 000 permission enforcement is bypassed when running as root")
        }

        let sandbox = try makeSandbox(label: "diskmap-permissions")
        let emptyDir = sandbox.appendingPathComponent("TrulyEmptyFolder")
        let forbiddenDir = sandbox.appendingPathComponent("RestrictedVault")
        let normalDir = sandbox.appendingPathComponent("ReadableProject")

        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: forbiddenDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: normalDir, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: forbiddenDir.appendingPathComponent("hidden.db"))
        try Data(repeating: 0x5A, count: 16_384).write(to: normalDir.appendingPathComponent("asset.bin"))

        try lockPermissions(forbiddenDir.path, mode: 0o000)

        let analyzer = DiskAnalyzerService()
        let observedProgress = LockedProgressCollector()
        let rootNode = try await analyzer.scanDirectory(
            at: sandbox.path,
            maxDepthForTree: 2,
            generation: 77
        ) { progress in
            observedProgress.append(progress)
        }

        XCTAssertEqual(rootNode.scanGeneration, 77)
        XCTAssertTrue(rootNode.isPartiallyReadable, "Parent containing an unreadable child must report .partiallyReadable")

        let childrenByName = Dictionary(uniqueKeysWithValues: rootNode.children.map { ($0.name, $0) })
        let emptyNode = try XCTUnwrap(childrenByName["TrulyEmptyFolder"])
        XCTAssertEqual(emptyNode.readState, .readable)
        XCTAssertEqual(emptyNode.itemCount, 0)
        XCTAssertTrue(emptyNode.isTrulyEmptyDirectory)
        XCTAssertFalse(emptyNode.isUnreadable)

        let restrictedNode = try XCTUnwrap(childrenByName["RestrictedVault"])
        XCTAssertTrue(restrictedNode.isUnreadable)
        XCTAssertFalse(restrictedNode.isTrulyEmptyDirectory, "Permission-denied folder must NEVER masquerade as truly empty")
        if case .permissionDenied = restrictedNode.readState {
            // expected
        } else {
            XCTFail("Expected .permissionDenied on RestrictedVault, got \(restrictedNode.readState)")
        }

        // Direct root scan on a 000 directory must also report .permissionDenied explicitly
        let directForbiddenRoot = try await analyzer.scanDirectory(
            at: forbiddenDir.path,
            maxDepthForTree: 2,
            generation: 78
        )
        XCTAssertTrue(directForbiddenRoot.isUnreadable)
        XCTAssertFalse(directForbiddenRoot.isTrulyEmptyDirectory)
        XCTAssertEqual(directForbiddenRoot.scanGeneration, 78)

        // Generation validation on DiskScanProgress
        for event in observedProgress.snapshot() {
            XCTAssertTrue(event.isValid(forGeneration: 77, expectedRootPath: sandbox.path))
            XCTAssertFalse(event.isValid(forGeneration: 78, expectedRootPath: sandbox.path))
        }
    }

    func testTelemetryExplicitMissingAvailabilityInDegradedBasicMode() {
        let nativeSnapshot = NativeSystemMetrics().captureSnapshot()
        XCTAssertFalse(nativeSnapshot.isFromCLI)
        XCTAssertTrue(nativeSnapshot.isBasicTelemetryMode)
        XCTAssertNil(nativeSnapshot.totalRxMBsIfAvailable)
        XCTAssertNil(nativeSnapshot.totalTxMBsIfAvailable)
        XCTAssertFalse(nativeSnapshot.networkThroughputAvailability.isAvailable)
        XCTAssertFalse(nativeSnapshot.diskIOAvailability.isAvailable)
        XCTAssertFalse(nativeSnapshot.thermalAvailability.isAvailable)
        XCTAssertFalse(nativeSnapshot.cpuTemperatureAvailability.isAvailable)
    }
}

private final class MutableRunningAppInspector: RunningApplicationInspecting, @unchecked Sendable {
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

private final class LockedProgressCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DiskScanProgress] = []

    func append(_ progress: DiskScanProgress) {
        lock.lock()
        items.append(progress)
        lock.unlock()
    }

    func snapshot() -> [DiskScanProgress] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}
