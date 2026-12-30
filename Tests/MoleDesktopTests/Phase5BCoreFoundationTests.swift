import XCTest
@testable import MoleDesktopCore

final class Phase5BCoreFoundationTests: XCTestCase {

    // MARK: - Isolated Temp Sandbox Helpers (/tmp/mole-p5b-test-*)

    private func makeTempDirectory(label: String) throws -> URL {
        let dir = URL(fileURLWithPath: "/tmp/mole-p5b-test-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedTrashExecutor(trashRoot: URL) -> PathSafetyGuard.TrashExecutor {
        { sourceURL in
            let fm = FileManager.default
            if !fm.fileExists(atPath: trashRoot.path) {
                try fm.createDirectory(at: trashRoot, withIntermediateDirectories: true)
            }
            let destination = trashRoot.appendingPathComponent("\(UUID().uuidString)-\(sourceURL.lastPathComponent)")
            try fm.moveItem(at: sourceURL, to: destination)
            return destination
        }
    }

    // MARK: - P0-1 (F53): Whitelist Protection vs Project Scan Roots Separation

    func testF53WhitelistAndProjectScanRootSemanticSeparation() throws {
        let sandbox = try makeTempDirectory(label: "f53-config")
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let fakeHome = sandbox.appendingPathComponent("home").path
        let configDir = sandbox.appendingPathComponent("config/mole").path
        let service = WhitelistService(configDirectory: configDir, homeDirectory: fakeHome)

        // 1. Default fallback project scan roots when purge_paths does not exist
        XCTAssertTrue(service.loadConfiguredProjectScanRootPaths().isEmpty)
        let fallbackRoots = service.loadProjectScanRoots(includeDefaultFallback: true)
        XCTAssertEqual(fallbackRoots.count, 3)
        XCTAssertTrue(fallbackRoots.allSatisfy(\.isDefaultFallback))
        XCTAssertEqual(
            fallbackRoots.map(\.resolvedPath),
            ["\(fakeHome)/Projects", "\(fakeHome)/Developer", "\(fakeHome)/Code"]
        )
        XCTAssertTrue(service.loadProjectScanRoots(includeDefaultFallback: false).isEmpty)

        // 2. Clean protection whitelist (~/.config/mole/whitelist)
        // R3-03: First write seeds Mole CLI built-in default protections before appending custom rules.
        let defaultCount = WhitelistService.defaultCleanWhitelistPatterns.count
        try service.addCleanProtectionPath("~/Library/Caches/com.spotify.client")
        try service.addCleanProtectionPath("~/Library/Caches/com.jetbrains.*")
        try service.addCleanProtectionPath("~/Library/Caches/com.spotify.client") // duplicate ignored

        let cleanPaths = service.loadCleanProtectionPaths()
        XCTAssertEqual(
            cleanPaths,
            WhitelistService.defaultCleanWhitelistPatterns + [
                "~/Library/Caches/com.spotify.client",
                "~/Library/Caches/com.jetbrains.*"
            ]
        )
        let cleanRules = service.loadCleanProtectionRules()
        XCTAssertEqual(cleanRules.count, defaultCount + 2)
        XCTAssertEqual(cleanRules[defaultCount].category, .cleanProtection)
        XCTAssertEqual(
            cleanRules[defaultCount].expandedPattern(homeDirectory: fakeHome),
            "\(fakeHome)/Library/Caches/com.spotify.client"
        )
        XCTAssertEqual(
            cleanRules[defaultCount + 1].expandedPattern(homeDirectory: fakeHome),
            "\(fakeHome)/Library/Caches/com.jetbrains.*"
        )

        // 3. Optimize / Maintenance protection whitelist (~/.config/mole/whitelist_optimize)
        try service.saveOptimizeProtectionPaths(["dns_cache_refresh", "sqlite_vacuum"])
        XCTAssertEqual(service.loadOptimizeProtectionPaths(), ["dns_cache_refresh", "sqlite_vacuum"])
        XCTAssertEqual(service.loadOptimizeProtectionRules().map(\.category), [.optimizeProtection, .optimizeProtection])

        // 4. Project scan roots (~/.config/mole/purge_paths) — completely isolated from protection lists
        try service.addProjectScanRoot("~/Workspaces")
        try service.addProjectScanRoot("\(fakeHome)/Workspaces") // equivalent resolved path deduplicated
        try service.addProjectScanRoot("/Volumes/ExternalDev/Repos")

        let configuredRoots = service.loadProjectScanRoots(includeDefaultFallback: true)
        XCTAssertEqual(configuredRoots.count, 2)
        XCTAssertTrue(configuredRoots.allSatisfy { !$0.isDefaultFallback })
        XCTAssertEqual(
            configuredRoots.map(\.resolvedPath),
            ["\(fakeHome)/Workspaces", "/Volumes/ExternalDev/Repos"]
        )

        // Ensure zero cross-contamination across the 3 files
        XCTAssertEqual(service.loadCleanProtectionPaths().count, defaultCount + 2)
        XCTAssertEqual(service.loadOptimizeProtectionPaths().count, 2)

        let rawCleanFile = try String(contentsOfFile: service.cleanProtectionFilePath, encoding: .utf8)
        let rawPurgeFile = try String(contentsOfFile: service.projectScanRootsFilePath, encoding: .utf8)
        XCTAssertTrue(rawCleanFile.contains("# mole_whitelist_format=2"))
        XCTAssertTrue(rawPurgeFile.contains("# Mole Purge Paths"))

        // Semantic explanation copy explicitly distinguishes protection vs scan scope
        XCTAssertNotEqual(WhitelistService.cleanProtectionExplanation, WhitelistService.projectScanRootsExplanation)
        XCTAssertTrue(WhitelistService.projectScanRootsExplanation.contains("does not protect"))

        // Legacy API delegation remains 100% backward compatible
        XCTAssertEqual(service.loadEntries(kind: .clean).count, defaultCount + 2)
        XCTAssertEqual(service.loadEntries(kind: .optimize).count, 2)
        try service.removePattern("~/Library/Caches/com.jetbrains.*", kind: .clean)
        XCTAssertEqual(
            service.loadCleanProtectionPaths(),
            WhitelistService.defaultCleanWhitelistPatterns + ["~/Library/Caches/com.spotify.client"]
        )

        try service.removeProjectScanRoot("\(fakeHome)/Workspaces")
        XCTAssertEqual(service.loadProjectScanRoots(includeDefaultFallback: false).map(\.resolvedPath), ["/Volumes/ExternalDev/Repos"])
    }

    func testProjectScanRootsDriveBuildArtifactDiscoveryNotProtection() throws {
        let sandbox = try makeTempDirectory(label: "f53-purge-scan")
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let fakeHome = sandbox.appendingPathComponent("home")
        let configDir = sandbox.appendingPathComponent("config/mole")
        let customRoot = fakeHome.appendingPathComponent("CustomProjects")
        let nodeModules = customRoot.appendingPathComponent("DemoWebApp/node_modules")
        try FileManager.default.createDirectory(at: nodeModules, withIntermediateDirectories: true)

        // Write 1.2 MB payload so CleanService (>= 1 MB threshold) detects it as a purge candidate
        try Data(repeating: 0xAB, count: 1_250_000).write(to: nodeModules.appendingPathComponent("bundle.bin"))

        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        try whitelistSvc.saveProjectScanRoots(["~/CustomProjects"])

        let cleanSvc = CleanService(whitelistService: whitelistSvc)
        let artifacts = cleanSvc.scanConfiguredProjectArtifacts()

        XCTAssertEqual(artifacts.count, 1)
        XCTAssertEqual(artifacts.first?.projectName, "DemoWebApp")
        XCTAssertEqual(artifacts.first?.artifactName, "node_modules")
        XCTAssertEqual(artifacts.first?.isSelected, false, "Discovered build artifacts must remain unselected by default")
        XCTAssertTrue(whitelistSvc.loadCleanProtectionPaths().isEmpty)
    }

    // MARK: - P0-2: SafeTrashOutcome, Pre-Commit Revalidation & ProtectedPathGuidance

    func testSafeTrashItemDetailedEliminatesSilentNilAndEnforcesProtectionAndWhitelist() throws {
        let sandbox = try makeTempDirectory(label: "safe-trash")
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let fakeHome = sandbox.appendingPathComponent("home")
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)

        // 1. Missing file -> .notFound (never misreported as trashed)
        let missingPath = cachesDir.appendingPathComponent("nonexistent.cache").path
        let missingOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: missingPath,
            whitelist: [],
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertEqual(missingOutcome, .notFound(path: URL(fileURLWithPath: missingPath).standardizedFileURL.path))
        XCTAssertFalse(missingOutcome.didMoveToTrash)

        // 2. Protected system & user roots -> .protected
        let libraryRoot = fakeHome.appendingPathComponent("Library").path
        let protectedOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: libraryRoot,
            whitelist: [],
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        if case .protected(let blockedPath, let reason) = protectedOutcome {
            XCTAssertEqual(blockedPath, URL(fileURLWithPath: libraryRoot).standardizedFileURL.path)
            XCTAssertFalse(reason.isEmpty)
        } else {
            XCTFail("Expected .protected outcome, got \(protectedOutcome)")
        }
        XCTAssertFalse(protectedOutcome.didMoveToTrash)

        // 3. Whitelisted exact, descendant, enclosing parent, and wildcard paths -> .whitelisted
        let spotifyCache = cachesDir.appendingPathComponent("com.spotify.client")
        let spotifyNested = spotifyCache.appendingPathComponent("Data/index.db")
        let jetbrainsCache = cachesDir.appendingPathComponent("com.jetbrains.IntelliJ")
        try FileManager.default.createDirectory(at: spotifyCache.appendingPathComponent("Data"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: jetbrainsCache, withIntermediateDirectories: true)
        try Data("spotify".utf8).write(to: spotifyNested)

        let rules = [
            "~/Library/Caches/com.spotify.client",
            "~/Library/Caches/com.jetbrains.*"
        ]

        XCTAssertEqual(
            PathSafetyGuard.safeTrashItemDetailed(
                at: spotifyCache.path,
                whitelist: rules,
                homeDirectory: fakeHome.path,
                trashExecutor: executor
            ),
            .whitelisted(path: spotifyCache.standardizedFileURL.path)
        )
        XCTAssertEqual(
            PathSafetyGuard.safeTrashItemDetailed(
                at: spotifyNested.path,
                whitelist: rules,
                homeDirectory: fakeHome.path,
                trashExecutor: executor
            ),
            .whitelisted(path: spotifyNested.standardizedFileURL.path)
        )
        XCTAssertEqual(
            PathSafetyGuard.safeTrashItemDetailed(
                at: cachesDir.path,
                whitelist: rules,
                homeDirectory: fakeHome.path,
                trashExecutor: executor
            ),
            .whitelisted(path: cachesDir.standardizedFileURL.path),
            "Enclosing parent folder must be blocked when it contains a whitelisted child"
        )
        XCTAssertEqual(
            PathSafetyGuard.safeTrashItemDetailed(
                at: jetbrainsCache.path,
                whitelist: rules,
                homeDirectory: fakeHome.path,
                trashExecutor: executor
            ),
            .whitelisted(path: jetbrainsCache.standardizedFileURL.path)
        )

        // 4. Eligible existing cache item -> .trashed into isolated sandbox .Trash
        let slackCache = cachesDir.appendingPathComponent("com.tinyspeck.slackmacgap")
        try FileManager.default.createDirectory(at: slackCache, withIntermediateDirectories: true)
        try Data("slack-cache".utf8).write(to: slackCache.appendingPathComponent("blob.dat"))

        let trashedOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: slackCache.path,
            whitelist: rules,
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertTrue(trashedOutcome.didMoveToTrash)
        if case .trashed(let originalPath, let trashURL) = trashedOutcome {
            XCTAssertEqual(originalPath, slackCache.standardizedFileURL.path)
            XCTAssertFalse(FileManager.default.fileExists(atPath: slackCache.path))
            XCTAssertNotNil(trashURL)
            if let trashURL {
                XCTAssertTrue(FileManager.default.fileExists(atPath: trashURL.path))
            }
        } else {
            XCTFail("Expected .trashed outcome, got \(trashedOutcome)")
        }
    }

    func testSafeTrashItemDetailedPermissionDeniedAndFailureClassification() throws {
        let sandbox = try makeTempDirectory(label: "permissions")
        let lockedDir = sandbox.appendingPathComponent("locked")
        let lockedFile = lockedDir.appendingPathComponent("immutable.bin")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try Data("locked".utf8).write(to: lockedFile)

        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
            try? FileManager.default.removeItem(at: sandbox)
        }

        // Remove write permission on parent directory (0555)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedDir.path)
        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)

        let permOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: lockedFile.path,
            whitelist: [],
            homeDirectory: sandbox.path,
            trashExecutor: executor
        )
        if geteuid() != 0 {
            if case .permissionDenied(let path, _) = permOutcome {
                XCTAssertEqual(path, lockedFile.standardizedFileURL.path)
            } else {
                XCTFail("Expected .permissionDenied on read-only parent directory, got \(permOutcome)")
            }
        }

        // Restore permissions and verify generic I/O failure classification
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
        let failingExecutor: PathSafetyGuard.TrashExecutor = { _ in
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteVolumeReadOnlyError,
                userInfo: [NSLocalizedDescriptionKey: "Simulated read-only volume"]
            )
        }

        let failedOutcome = PathSafetyGuard.safeTrashItemDetailed(
            at: lockedFile.path,
            whitelist: [],
            homeDirectory: sandbox.path,
            trashExecutor: failingExecutor
        )
        if case .failed(let path, let detail) = failedOutcome {
            XCTAssertEqual(path, lockedFile.standardizedFileURL.path)
            XCTAssertTrue(detail.contains("Simulated read-only volume"))
        } else {
            XCTFail("Expected .failed outcome, got \(failedOutcome)")
        }
    }

    func testPreCommitRevalidationPartitionsReadyAndBlockedPaths() throws {
        let sandbox = try makeTempDirectory(label: "precommit")
        let fakeHome = sandbox.appendingPathComponent("home")
        let caches = fakeHome.appendingPathComponent("Library/Caches")
        let lockedParent = caches.appendingPathComponent("LockedContainer")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lockedParent, withIntermediateDirectories: true)

        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedParent.path)
            try? FileManager.default.removeItem(at: sandbox)
        }

        let validDir = caches.appendingPathComponent("com.clean.parent")
        let nestedChild = validDir.appendingPathComponent("sub/item.dat")
        let validSingle = caches.appendingPathComponent("com.clean.single.cache")
        let whitelistedDir = caches.appendingPathComponent("com.spotify.client")
        let lockedChild = lockedParent.appendingPathComponent("cannot_trash.dat")
        let missingPath = caches.appendingPathComponent("already_deleted.cache").path
        let protectedPath = fakeHome.appendingPathComponent("Library").path

        try FileManager.default.createDirectory(at: validDir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data("child".utf8).write(to: nestedChild)
        try Data("single".utf8).write(to: validSingle)
        try FileManager.default.createDirectory(at: whitelistedDir, withIntermediateDirectories: true)
        try Data("locked".utf8).write(to: lockedChild)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedParent.path)

        let candidatePaths = [
            validDir.path,
            validSingle.path,
            protectedPath,
            whitelistedDir.path,
            missingPath,
            validSingle.path, // duplicate
            nestedChild.path, // child inside already-queued validDir
            lockedChild.path  // inside 0555 parent
        ]

        let report = PathSafetyGuard.revalidatePathsBeforeCommit(
            candidatePaths,
            whitelist: ["~/Library/Caches/com.spotify.client"],
            homeDirectory: fakeHome.path
        )

        XCTAssertEqual(report.readyPaths, [
            validDir.standardizedFileURL.path,
            validSingle.standardizedFileURL.path
        ])
        XCTAssertTrue(report.hasBlockedItems)
        XCTAssertFalse(report.isCleanToCommit)

        let reasons = report.blockedItems.map(\.reason)
        XCTAssertTrue(reasons.contains(where: { if case .protected = $0 { return true }; return false }))
        XCTAssertTrue(reasons.contains(.whitelisted(matchedPattern: "~/Library/Caches/com.spotify.client")))
        XCTAssertTrue(reasons.contains(.notFound))
        XCTAssertTrue(reasons.contains(.duplicate(canonicalPath: validSingle.standardizedFileURL.path)))
        XCTAssertTrue(reasons.contains(.ancestorAlreadyQueued(ancestorPath: validDir.standardizedFileURL.path)))
        if geteuid() != 0 {
            XCTAssertTrue(reasons.contains(where: { if case .permissionDenied = $0 { return true }; return false }))
        }
    }

    func testProtectedPathGuidanceForSchemeD3Inspector() throws {
        let sandbox = try makeTempDirectory(label: "guidance")
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let fakeHome = "/Users/tester"

        // ~/Library -> Protected, cannot trash, CAN drill down & reveal in Finder
        let libraryGuidance = PathSafetyGuard.inspectProtection(for: "~/Library", homeDirectory: fakeHome)
        XCTAssertTrue(libraryGuidance.isProtected)
        XCTAssertEqual(libraryGuidance.kind, .libraryRoot)
        XCTAssertFalse(libraryGuidance.canTrash)
        XCTAssertTrue(libraryGuidance.canDrillDown)
        XCTAssertTrue(libraryGuidance.canRevealInFinder)
        XCTAssertFalse(libraryGuidance.reason.contains("PathSafetyGuard"), "User-facing copy must not leak internal class names")

        // /System -> Protected, cannot trash, CANNOT drill down for deletion, CAN reveal in Finder
        let systemGuidance = PathSafetyGuard.inspectProtection(for: "/System", homeDirectory: fakeHome)
        XCTAssertTrue(systemGuidance.isProtected)
        XCTAssertEqual(systemGuidance.kind, .macOSSystem)
        XCTAssertFalse(systemGuidance.canTrash)
        XCTAssertFalse(systemGuidance.canDrillDown)
        XCTAssertTrue(systemGuidance.canRevealInFinder)

        // /dev -> Protected, cannot drill down, cannot reveal in Finder
        let devGuidance = PathSafetyGuard.inspectProtection(for: "/dev", homeDirectory: fakeHome)
        XCTAssertTrue(devGuidance.isProtected)
        XCTAssertFalse(devGuidance.canDrillDown)
        XCTAssertFalse(devGuidance.canRevealInFinder)

        // /Applications -> Protected container, CAN drill down & reveal in Finder
        let appsGuidance = PathSafetyGuard.inspectProtection(for: "/Applications", homeDirectory: fakeHome)
        XCTAssertTrue(appsGuidance.isProtected)
        XCTAssertEqual(appsGuidance.kind, .applicationsRoot)
        XCTAssertFalse(appsGuidance.canTrash)
        XCTAssertTrue(appsGuidance.canDrillDown)
        XCTAssertTrue(appsGuidance.canRevealInFinder)

        // ~/.ssh/id_ed25519 -> Protected credentials, cannot drill down
        let sshGuidance = PathSafetyGuard.inspectProtection(for: "~/.ssh/id_ed25519", homeDirectory: fakeHome)
        XCTAssertTrue(sshGuidance.isProtected)
        XCTAssertEqual(sshGuidance.kind, .securityCredentials)
        XCTAssertFalse(sshGuidance.canTrash)
        XCTAssertFalse(sshGuidance.canDrillDown)

        // Eligible real directory vs file in sandbox
        let cleanDir = sandbox.appendingPathComponent("CleanableFolder")
        let cleanFile = cleanDir.appendingPathComponent("archive.zip")
        try FileManager.default.createDirectory(at: cleanDir, withIntermediateDirectories: true)
        try Data("zip".utf8).write(to: cleanFile)

        let dirGuidance = PathSafetyGuard.inspectProtection(for: cleanDir.path, homeDirectory: fakeHome)
        XCTAssertFalse(dirGuidance.isProtected)
        XCTAssertTrue(dirGuidance.canTrash)
        XCTAssertTrue(dirGuidance.canDrillDown)
        XCTAssertTrue(dirGuidance.canRevealInFinder)

        let fileGuidance = PathSafetyGuard.inspectProtection(for: cleanFile.path, homeDirectory: fakeHome)
        XCTAssertFalse(fileGuidance.isProtected)
        XCTAssertTrue(fileGuidance.canTrash)
        XCTAssertFalse(fileGuidance.canDrillDown)
        XCTAssertTrue(fileGuidance.canRevealInFinder)
    }

    func testDiskAnalyzerServiceSafeTrashAndBatchRevalidation() throws {
        let sandbox = try makeTempDirectory(label: "disk-analyzer-trash")
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let fakeHome = sandbox.appendingPathComponent("home")
        let caches = fakeHome.appendingPathComponent("Library/Caches")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)

        let validFile = caches.appendingPathComponent("xcode-derived.bin")
        let whitelistedFile = caches.appendingPathComponent("keep-cache.bin")
        try Data(repeating: 0x11, count: 4096).write(to: validFile)
        try Data(repeating: 0x22, count: 4096).write(to: whitelistedFile)

        let validNode = DiskNode(name: "xcode-derived.bin", path: validFile.path, sizeBytes: 4096, isDirectory: false)
        let missingNode = DiskNode(name: "stale.bin", path: caches.appendingPathComponent("stale.bin").path, sizeBytes: 1024, isDirectory: false)
        let protectedNode = DiskNode(name: "Library", path: fakeHome.appendingPathComponent("Library").path, sizeBytes: 8192, isDirectory: true)
        let whitelistedNode = DiskNode(name: "keep-cache.bin", path: whitelistedFile.path, sizeBytes: 4096, isDirectory: false)

        let analyzer = DiskAnalyzerService()
        let executor = makeIsolatedTrashExecutor(trashRoot: trashDir)

        let protectionInfo = analyzer.inspectProtection(for: protectedNode, homeDirectory: fakeHome.path)
        XCTAssertTrue(protectionInfo.isProtected)
        XCTAssertTrue(protectionInfo.canDrillDown)

        // Single missing node must return .notFound (fixing AppState.trashAnalyzedNode silent swallow defect)
        let missingResult = analyzer.trashAnalyzedNode(
            missingNode,
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertEqual(missingResult, .notFound(path: URL(fileURLWithPath: missingNode.path).standardizedFileURL.path))
        XCTAssertFalse(missingResult.didMoveToTrash)

        // Batch trash with pre-commit revalidation
        let outcomes = analyzer.trashAnalyzedNodes(
            [validNode, missingNode, protectedNode, whitelistedNode],
            whitelist: ["~/Library/Caches/keep-cache.bin"],
            homeDirectory: fakeHome.path,
            trashExecutor: executor
        )
        XCTAssertEqual(outcomes.count, 4)
        XCTAssertTrue(outcomes[0].didMoveToTrash)
        XCTAssertEqual(outcomes[1], .notFound(path: URL(fileURLWithPath: missingNode.path).standardizedFileURL.path))
        if case .protected = outcomes[2] {
            // expected
        } else {
            XCTFail("Expected .protected for ~/Library node, got \(outcomes[2])")
        }
        XCTAssertEqual(outcomes[3], .whitelisted(path: whitelistedFile.standardizedFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: whitelistedFile.path))
    }

    // MARK: - Scheme D1: Workbench Domains, Workspace Tabs & Legacy Shortcut Mapping

    func testSchemeD1WorkbenchDomainsTabsAndLegacyShortcuts() {
        XCTAssertEqual(WorkbenchDomain.allCases, [.home, .storage, .software, .maintenance])
        XCTAssertEqual(WorkbenchDomain.home.shortcutDisplay, "⌘1")
        XCTAssertEqual(WorkbenchDomain.storage.shortcutDisplay, "⌘2")
        XCTAssertEqual(WorkbenchDomain.software.shortcutDisplay, "⌘3")
        XCTAssertEqual(WorkbenchDomain.maintenance.shortcutDisplay, "⌘4")

        XCTAssertEqual(StorageWorkspaceTab.allCases, [.caches, .installers, .buildArtifacts, .diskMap])
        XCTAssertEqual(SoftwareWorkspaceTab.allCases, [.applications, .launchItems])

        // Muscle-memory shortcut mappings: ⌘1..⌘6, ⌘,
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: "1"), .home)
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: "2"), .storage(.caches))
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: "3"), .software(.applications))
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: "4"), .maintenance)
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: "5"), .storage(.diskMap))
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: "6"), .settings)
        XCTAssertEqual(WorkbenchRoute.route(forCommandKey: ","), .settings)

        // String shortcut parser variants
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘1"), .home)
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘2"), .storage(.caches))
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘3"), .software(.applications))
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘4"), .maintenance)
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘5"), .storage(.diskMap))
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘6"), .settings)
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "⌘,"), .settings)
        XCTAssertEqual(WorkbenchRoute.route(forShortcut: "cmd+5"), .storage(.diskMap))

        // P0-10: ⌘N must remain disabled
        XCTAssertNil(WorkbenchRoute.route(forCommandKey: "n"))
        XCTAssertNil(WorkbenchRoute.route(forCommandKey: "N"))
        XCTAssertNil(WorkbenchRoute.route(forShortcut: "⌘N"))

        // Legacy NavigationItem & CleanTab bidirectional compatibility
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .status), .home)
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .clean, cleanTab: .caches), .storage(.caches))
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .clean, cleanTab: .installers), .storage(.installers))
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .clean, cleanTab: .artifacts), .storage(.buildArtifacts))
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .software), .software(.applications))
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .optimize), .maintenance)
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .analyze), .storage(.diskMap))
        XCTAssertEqual(WorkbenchRoute.route(fromLegacy: .settings), .settings)

        XCTAssertEqual(WorkbenchRoute.storage(.diskMap).legacyNavigationItem, .analyze)
        XCTAssertEqual(WorkbenchRoute.storage(.caches).legacyNavigationItem, .clean)
        XCTAssertEqual(WorkbenchRoute.maintenance.legacyNavigationItem, .optimize)
        XCTAssertEqual(WorkbenchRoute.settings.isSettings, true)
        XCTAssertNil(WorkbenchRoute.settings.domain)
    }
}
