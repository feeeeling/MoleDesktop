import XCTest
@testable import MoleDesktopCore

final class MoleDesktopTests: XCTestCase {

    func testHumanSizeParsing() {
        XCTAssertEqual(ByteFormatting.parseHumanSize("15.61GB"), 15_610_000_000)
        XCTAssertEqual(ByteFormatting.parseHumanSize("416.7MB"), 416_700_000)
        XCTAssertEqual(ByteFormatting.parseHumanSize("86KB"), 86_000)
        XCTAssertEqual(ByteFormatting.parseHumanSize("0B"), 0)
        XCTAssertEqual(ByteFormatting.parseHumanSize("35 items, 1.13GB dry"), 1_130_000_000)
    }

    func testProtectedPathSafetyGuard() {
        let home = "/Users/tester"
        XCTAssertTrue(PathSafetyGuard.isProtected("/", homeDirectory: home))
        XCTAssertTrue(PathSafetyGuard.isProtected("/System/Library", homeDirectory: home))
        XCTAssertTrue(PathSafetyGuard.isProtected("/usr/local", homeDirectory: home))
        XCTAssertTrue(PathSafetyGuard.isProtected("/Users/tester", homeDirectory: home))
        XCTAssertTrue(PathSafetyGuard.isProtected("/Users/tester/Library", homeDirectory: home))
        XCTAssertTrue(PathSafetyGuard.isProtected("/Users/tester/Documents", homeDirectory: home))
        XCTAssertFalse(PathSafetyGuard.isProtected("/Users/tester/Library/Caches/com.example.app", homeDirectory: home))
        XCTAssertFalse(PathSafetyGuard.isProtected("/Users/tester/Downloads/Installer.dmg", homeDirectory: home))
    }

    func testParseVersionOutput() {
        let sample = """

        Mole version 1.78.0
        macOS: 27.0.1
        Architecture: arm64
        Kernel: 27.0.0
        SIP: Enabled
        Disk Free: 51.96GB
        Install: Homebrew
        Shell: /bin/zsh
        """
        let info = MoleOutputParser.parseVersionOutput(sample, cliPath: "/opt/homebrew/bin/mo")
        XCTAssertTrue(info.isAvailable)
        XCTAssertEqual(info.version, "1.78.0")
        XCTAssertEqual(info.macOSVersion, "27.0.1")
        XCTAssertEqual(info.architecture, "arm64")
        XCTAssertEqual(info.sipStatus, "Enabled")
        XCTAssertEqual(info.installMethod, "Homebrew")
    }

    func testParseCleanDryRunAndCleanList() {
        let stdout = """
        Clean Your Mac
        Dry Run Mode, Preview only, no deletions
        ◎ System caches need sudo, run sudo -v && mo clean --dry-run for full preview
        ⚙ Whitelist: 29 core patterns active

        ➤ User essentials
          ○ User app cache · 35 items, 1.13GB dry
          ○ User app logs · 44 items, 5.8MB dry

        ➤ Cloud & Office
          ✓ Nothing to clean

        ➤ Developer tools
          ○ npm cache directory · 4 items, 940.8MB dry
          ⊙ OrbStack container data · 585.6MB

        ======================================================================
        Dry run complete - no changes made
        Potential space: 15.61GB · 888 items
        Detailed file list: /tmp/clean-list.txt
        Skipped in this preview · Chrome, Antigravity
        ======================================================================
        """

        let cleanList = """
        # Mole Cleanup Preview

        === User essentials ===
        /Users/tester/Library/Caches/Foo  # 120.5MB
        /Users/tester/Library/Caches/Bar  # 41KB

        === Developer tools ===
        /Users/tester/.npm/_cacache  # 940.8MB
        """

        let result = MoleOutputParser.parseCleanDryRun(stdout: stdout, cleanListContent: cleanList)
        XCTAssertTrue(result.systemCachesNeedSudo)
        XCTAssertEqual(result.potentialSpaceText, "15.61GB")
        XCTAssertEqual(result.potentialSpaceBytes, 15_610_000_000)
        XCTAssertEqual(result.totalItemCount, 888)
        XCTAssertEqual(result.detailListPath, "/tmp/clean-list.txt")
        XCTAssertEqual(result.categories.count, 3)

        let essentials = result.categories.first(where: { $0.name == "User essentials" })
        XCTAssertNotNil(essentials)
        XCTAssertEqual(essentials?.files.count, 2)
        XCTAssertEqual(essentials?.files.first?.fileName, "Foo")
        XCTAssertEqual(essentials?.summaryItems.count, 2)
    }

    func testParseInstallerDryRun() {
        let sample = """
        ○ DRY RUN MODE, No installer files will be removed

          Antigravity.dmg                           236.0MB | Downloads 
          Clash.Verge_2.5.8_aarch64.dmg              81.8MB | Documents 
        """
        let entries = MoleOutputParser.parseInstallerDryRun(sample, homeDirectory: "/tmp/nonexistent-home")
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].fileName, "Antigravity.dmg")
        XCTAssertEqual(entries[0].sourceLabel, "Downloads")
        XCTAssertEqual(entries[0].sizeBytes, 236_000_000)
        XCTAssertEqual(entries[1].fileName, "Clash.Verge_2.5.8_aarch64.dmg")
    }

    func testParseOptimizeDryRun() {
        let sample = """
        Optimize
        ○ DRY RUN MODE, No files will be modified

        ⚙ System  11/16 GB RAM | 154/228 GB Disk | Uptime 0d

        Performance diagnosis
          ✓ No sustained high-CPU bottleneck detected

        ➤ Finder Cache Refresh
          ○ QuickLook thumbnails refreshed
          ○ Icon services cache rebuilt

        ➤ Network Cache Refresh
          ○ DNS cache refresh skipped, active VPN detected

        ➤ Database Optimization
          ◎ Close these apps before database optimization: Messages

        ➤ Broken Config Repair
          ○ All preference files valid

        ======================================================================
        Dry Run Complete, No Changes Made
        Would apply 2 optimizations
        11 unchanged | 4 skipped | 2 unavailable
        ======================================================================
        """
        let parsed = MoleOutputParser.parseOptimizeOutput(sample, isDryRun: true)
        XCTAssertEqual(parsed.tasks.count, 4)
        XCTAssertEqual(parsed.wouldApplyCount, 2)
        XCTAssertEqual(parsed.tasks[0].outcome, .wouldApply)
        XCTAssertEqual(parsed.tasks[1].outcome, .skipped)
        XCTAssertEqual(parsed.tasks[2].outcome, .attention)
        XCTAssertEqual(parsed.tasks[3].outcome, .healthy)
    }

    func testParseStatusJSONAndUninstallList() throws {
        let statusJSON = """
        {
          "host": "TestMac.local",
          "platform": "darwin 27.0.1",
          "uptime": "2h 10m",
          "procs": 412,
          "hardware": {
            "model": "Mac mini",
            "cpu_model": "Apple M6",
            "total_ram": "16.0 GB",
            "disk_size": "228.2 GB",
            "os_version": "macOS 27.0.1"
          },
          "health_score": 96,
          "health_score_msg": "Excellent",
          "cpu": { "usage": 12.5, "load1": 1.2, "load5": 1.1, "load15": 1.0, "core_count": 12, "logical_cpu": 12 },
          "memory": { "used": 8000000000, "total": 16000000000, "available": 8000000000, "used_percent": 50.0, "pressure": "normal" },
          "disks": [
            { "mount": "/", "device": "/dev/disk3s1s1", "used": 100000000000, "total": 200000000000, "used_percent": 50.0, "fstype": "apfs", "external": false }
          ]
        }
        """
        let snap = try MoleOutputParser.parseStatusJSON(statusJSON)
        XCTAssertEqual(snap.healthScore, 96)
        XCTAssertEqual(snap.primaryDisk?.free, 100_000_000_000)

        let uninstallJSON = """
        [
          {"name": "Snipaste", "bundle_id": "com.Snipaste", "source": "App", "uninstall_name": "Snipaste", "path": "/Applications/Snipaste.app", "size": "97.4MB"}
        ]
        """
        let list = MoleOutputParser.parseUninstallList(uninstallJSON)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].bundleID, "com.Snipaste")
    }

    func testNativeDiskAnalyzerOnTempDirectory() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("MoleDesktopDiskTest-\(UUID().uuidString)")
        let subA = tempDir.appendingPathComponent("Alpha")
        let subB = tempDir.appendingPathComponent("Beta")
        try fm.createDirectory(at: subA, withIntermediateDirectories: true)
        try fm.createDirectory(at: subB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        try Data(repeating: 0x41, count: 64_000).write(to: subA.appendingPathComponent("large.bin"))
        try Data(repeating: 0x42, count: 4_000).write(to: subB.appendingPathComponent("small.bin"))

        let analyzer = DiskAnalyzerService()
        let root = try await analyzer.scanDirectory(at: tempDir.path, maxDepthForTree: 2)
        XCTAssertEqual(root.children.count, 2)
        XCTAssertEqual(root.children.first?.name, "Alpha")
        XCTAssertGreaterThan(root.sizeBytes, 60_000)
    }

    func testSoftwareLeftoverDiscoveryOnTempDirectory() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("MoleDesktopLeftoverTest-\(UUID().uuidString)")
        let fakeApp = tempRoot.appendingPathComponent("DemoTool.app")
        let fakeLib = tempRoot.appendingPathComponent("Library")
        let caches = fakeLib.appendingPathComponent("Caches/com.example.demotool")
        let prefs = fakeLib.appendingPathComponent("Preferences")
        try fm.createDirectory(at: fakeApp, withIntermediateDirectories: true)
        try fm.createDirectory(at: caches, withIntermediateDirectories: true)
        try fm.createDirectory(at: prefs, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        try Data(repeating: 1, count: 8192).write(to: caches.appendingPathComponent("cache.db"))
        try Data(repeating: 2, count: 512).write(to: prefs.appendingPathComponent("com.example.demotool.plist"))

        let app = InstalledApp(
            name: "DemoTool",
            bundleID: "com.example.demotool",
            path: fakeApp.path,
            bundleSizeBytes: 1024
        )
        let service = SoftwareService()
        let leftovers = await service.discoverLeftovers(for: app, libraryRoot: fakeLib.path, includeMoleDryRun: false)
        XCTAssertEqual(leftovers.count, 3) // app bundle + cache + plist
        XCTAssertTrue(leftovers.contains(where: { $0.kind == .caches }))
        XCTAssertTrue(leftovers.contains(where: { $0.kind == .preferences }))
    }

    func testWhitelistPersistenceOnTempDirectory() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("MoleDesktopWhitelistTest-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tempDir) }

        let svc = WhitelistService(configDirectory: tempDir.path)
        try svc.addPattern("~/Library/Caches/com.keep.me", kind: .clean)
        try svc.addPattern("~/Library/Caches/com.keep.me", kind: .clean) // duplicate ignored
        var loaded = svc.loadEntries(kind: .clean)
        // R3-03: First write to clean whitelist seeds Mole CLI's built-in defaults alongside the added rule.
        let defaultCount = WhitelistService.defaultCleanWhitelistPatterns.count
        XCTAssertEqual(loaded.count, defaultCount + 1)
        XCTAssertTrue(loaded.contains(where: { $0.pattern == "~/Library/Caches/com.keep.me" }))

        try svc.removePattern("~/Library/Caches/com.keep.me", kind: .clean)
        loaded = svc.loadEntries(kind: .clean)
        XCTAssertEqual(loaded.count, defaultCount)
        XCTAssertFalse(loaded.contains(where: { $0.pattern == "~/Library/Caches/com.keep.me" }))
    }

    func testParseAnalyzeJSON() throws {
        let sampleJSON = """
        \u{001B}[32m{
          "scan_status": "complete",
          "path": "/Users/tester/Projects",
          "overview": false,
          "entries": [
            {
              "scan_status": "complete",
              "name": "SmallDir",
              "path": "/Users/tester/Projects/SmallDir",
              "size": 4096,
              "is_dir": true
            },
            {
              "scan_status": "complete",
              "name": "BigArchive.tar",
              "path": "/Users/tester/Projects/BigArchive.tar",
              "size": 52428800,
              "is_dir": false
            }
          ],
          "total_size": 52432896,
          "total_files": 12,
          "duration_ms": 42
        }\u{001B}[0m
        """

        let parsed = try MoleOutputParser.parseAnalyzeJSON(sampleJSON)
        XCTAssertEqual(parsed.scanStatus, "complete")
        XCTAssertEqual(parsed.path, "/Users/tester/Projects")
        XCTAssertEqual(parsed.overview, false)
        XCTAssertEqual(parsed.totalSize, 52_432_896)
        XCTAssertEqual(parsed.totalFiles, 12)
        XCTAssertEqual(parsed.durationMs, 42)
        XCTAssertEqual(parsed.entries.count, 2)

        let node = DiskAnalyzerService.diskNode(from: parsed)
        XCTAssertEqual(node.name, "Projects")
        XCTAssertEqual(node.sizeBytes, 52_432_896)
        XCTAssertEqual(node.itemCount, 12)
        XCTAssertEqual(node.children.count, 2)
        XCTAssertEqual(node.children.first?.name, "BigArchive.tar")
        XCTAssertEqual(node.children.first?.isDirectory, false)
        XCTAssertEqual(node.children.last?.name, "SmallDir")
        XCTAssertEqual(node.children.last?.isDirectory, true)

        XCTAssertThrowsError(try MoleOutputParser.parseAnalyzeJSON("not json output"))
    }

    func testParseUninstallDryRun() {
        let sample = """
        \u{001B}[1mUninstall Dry Run\u{001B}[0m
          ✓ /Applications/Snipaste.app · 97.4MB
          ○ ~/Library/Caches/com.Snipaste · 12.1MB
          • ~/Library/Preferences/com.Snipaste.plist · 4KB
          - /var/folders/xx/yy/C/com.Snipaste · 512KB
          ✓ /Applications/Snipaste.app · 97.4MB
          Not a path line
        """

        let paths = MoleOutputParser.parseUninstallDryRun(sample)
        let home = NSHomeDirectory()
        XCTAssertEqual(paths, [
            "/Applications/Snipaste.app",
            "\(home)/Library/Caches/com.Snipaste",
            "\(home)/Library/Preferences/com.Snipaste.plist",
            "/var/folders/xx/yy/C/com.Snipaste"
        ])
    }

    func testNativeSystemMetricsCaptureSnapshot() {
        let metrics = NativeSystemMetrics()
        let first = metrics.captureSnapshot()
        let second = metrics.captureSnapshot()

        for snapshot in [first, second] {
            XCTAssertGreaterThan(snapshot.memory.total, 0, "Expected positive total physical RAM")
            XCTAssertFalse(snapshot.disks.isEmpty, "Expected at least one mounted disk")
            XCTAssertTrue((10...100).contains(snapshot.healthScore), "Expected healthScore in 10...100, got \(snapshot.healthScore)")
            XCTAssertGreaterThan(snapshot.cpu.coreCount, 0)
            XCTAssertFalse(snapshot.hardware.model.isEmpty)
            XCTAssertFalse(snapshot.isFromCLI)
        }
    }

    func testPowerAssertionServiceEnableDisableToggle() {
        let service = PowerAssertionService()
        defer { service.disable() }

        XCTAssertFalse(service.isActive)

        XCTAssertTrue(service.enable(reason: "MoleDesktop Unit Test"))
        XCTAssertTrue(service.isActive)
        // Idempotent enable
        XCTAssertTrue(service.enable(reason: "MoleDesktop Unit Test"))
        XCTAssertTrue(service.isActive)

        service.disable()
        XCTAssertFalse(service.isActive)
        // Idempotent disable
        service.disable()
        XCTAssertFalse(service.isActive)

        let turnedOn = service.toggle()
        XCTAssertTrue(turnedOn)
        XCTAssertTrue(service.isActive)

        let turnedOff = service.toggle()
        XCTAssertFalse(turnedOff)
        XCTAssertFalse(service.isActive)
    }

    func testMoleCLITaskCancellationTerminatesProcess() async throws {
        guard FileManager.default.isExecutableFile(atPath: "/bin/sleep") else {
            throw XCTSkip("/bin/sleep not available")
        }
        let sleepCLI = MoleCLI(candidatePaths: ["/bin/sleep"])
        let start = Date()

        let task = Task {
            try await sleepCLI.run(arguments: ["30"], timeout: 60)
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected MoleCLIError.cancelled")
        } catch MoleCLIError.cancelled {
            let elapsed = Date().timeIntervalSince(start)
            XCTAssertLessThan(elapsed, 3.0, "Expected cancelled process to terminate promptly")
        } catch {
            XCTFail("Expected MoleCLIError.cancelled, got \(error)")
        }
    }

    func testSoftwareServiceReadsLastUsedDateOnTempApp() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("MoleDesktopAppMetaTest-\(UUID().uuidString)")
        let fakeApp = tempDir.appendingPathComponent("SampleApp.app")
        try fm.createDirectory(at: fakeApp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let service = SoftwareService()
        let apps = await service.loadInstalledApps(searchDirectories: [tempDir.path], includeMoleCLIEnrichment: false)
        XCTAssertEqual(apps.count, 1)
        XCTAssertEqual(apps.first?.name, "SampleApp")
        XCTAssertNotNil(apps.first?.lastUsedDate)
    }

    func testDiskAnalyzerScanDirectoryWithMoleJSONOnTempDirectory() async throws {
        guard MoleCLI.shared.locateBinary() != nil else {
            throw XCTSkip("mo CLI not installed in test environment")
        }
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("MoleDesktopAnalyzeJSONTest-\(UUID().uuidString)")
        let sub = tempDir.appendingPathComponent("Data")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        try Data(repeating: 0x5A, count: 32_768).write(to: sub.appendingPathComponent("payload.bin"))

        let analyzer = DiskAnalyzerService()
        let root = try await analyzer.scanDirectoryWithMoleJSON(at: tempDir.path, timeout: 30)
        XCTAssertEqual(root.name, tempDir.lastPathComponent)
        XCTAssertGreaterThan(root.sizeBytes, 0)
        XCTAssertEqual(root.children.first?.name, "Data")
    }

    func testLiveMoleCleanDryRunIntegration() async throws {
        let cli = MoleCLI.shared
        guard cli.locateBinary() != nil else {
            throw XCTSkip("mo CLI not installed in test environment")
        }
        let service = CleanService(cli: cli)
        let result = try await service.runDryRunScan()
        XCTAssertFalse(result.categories.isEmpty, "Expected parsed categories from real `mo clean --dry-run`")
        XCTAssertTrue(result.rawOutput.contains("Dry Run Mode") || result.rawOutput.contains("Dry run complete"))
    }
}
