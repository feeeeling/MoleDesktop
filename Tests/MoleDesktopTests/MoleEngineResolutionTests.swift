import Foundation
import XCTest
@testable import MoleDesktopCore

final class MoleEngineResolutionTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs.reversed() {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    private func makeTempDir(label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MoleEngineTests-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func makeMockMoleBinary(
        at url: URL,
        version: String,
        installMethod: String,
        executable: Bool = true
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let script = """
        #!/bin/bash
        if [[ "${1:-}" == "--version" ]]; then
            echo "Mole version \(version)"
            echo "macOS: 15.4"
            echo "Architecture: arm64"
            echo "SIP: Enabled"
            echo "Install: \(installMethod)"
            exit 0
        fi
        echo "engine:\(version):$*"
        """
        try Data(script.utf8).write(to: url)
        let perms = executable ? 0o755 : 0o644
        try FileManager.default.setAttributes([.posixPermissions: perms], ofItemAtPath: url.path)
    }

    func testSystemBinaryTakesPriorityOverBundledEngine() async throws {
        let sandbox = try makeTempDir(label: "system-priority")
        let systemBin = sandbox.appendingPathComponent("system/bin/mo")
        let bundledBin = sandbox.appendingPathComponent("App.app/Contents/Resources/mole/mole")
        try makeMockMoleBinary(at: systemBin, version: "1.99.0-sys", installMethod: "Homebrew")
        try makeMockMoleBinary(at: bundledBin, version: "1.78.0-bundled", installMethod: "Manual")

        let cli = MoleCLI(
            candidatePaths: [systemBin.path],
            allowPATHFallback: false,
            bundledBinaryPath: bundledBin.path
        )

        let source = cli.resolveEngine()
        XCTAssertEqual(source, .system(path: systemBin.path))
        XCTAssertTrue(source.isSystem)
        XCTAssertFalse(source.isBundled)
        XCTAssertEqual(cli.locateBinary(), systemBin.path)

        let env = await cli.inspectEnvironment()
        XCTAssertTrue(env.isAvailable)
        XCTAssertEqual(env.version, "1.99.0-sys")
        XCTAssertEqual(env.installMethod, "Homebrew")
        XCTAssertEqual(env.engineSource, .system(path: systemBin.path))
        XCTAssertEqual(env.cliPath, systemBin.path)
    }

    func testBundledEngineFallbackExecutesWhenSystemBinaryAbsent() async throws {
        let sandbox = try makeTempDir(label: "bundled-fallback")
        let missingSystemBin = sandbox.appendingPathComponent("nonexistent/bin/mo")
        let bundledBin = sandbox.appendingPathComponent("App.app/Contents/Resources/mole/mole")
        try makeMockMoleBinary(at: bundledBin, version: "1.78.0", installMethod: "Manual")

        let cli = MoleCLI(
            candidatePaths: [missingSystemBin.path],
            allowPATHFallback: false,
            bundledBinaryPath: bundledBin.path
        )

        let source = cli.resolveEngine()
        XCTAssertEqual(source, .bundled(path: bundledBin.path))
        XCTAssertTrue(source.isBundled)
        XCTAssertFalse(source.isSystem)
        XCTAssertEqual(source.displayLabel, "Bundled Engine")
        XCTAssertEqual(cli.locateBinary(), bundledBin.path)

        let execResult = try await cli.run(arguments: ["status", "--json"], timeout: 10)
        XCTAssertEqual(execResult.exitCode, 0)
        XCTAssertEqual(execResult.executablePath, bundledBin.path)
        XCTAssertTrue(execResult.stdout.contains("engine:1.78.0:status --json"))

        let env = await cli.inspectEnvironment()
        XCTAssertTrue(env.isAvailable)
        XCTAssertEqual(env.version, "1.78.0")
        XCTAssertEqual(env.installMethod, "Bundled")
        XCTAssertEqual(env.engineSource, .bundled(path: bundledBin.path))
        XCTAssertEqual(env.cliPath, bundledBin.path)
    }

    func testUnavailableWhenNeitherSystemNorBundledExistsThrowsBinaryNotFound() async throws {
        let sandbox = try makeTempDir(label: "unavailable")
        let missingSystem = sandbox.appendingPathComponent("missing/mo")
        let missingBundled = sandbox.appendingPathComponent("missing/Resources/mole/mole")

        let cli = MoleCLI(
            candidatePaths: [missingSystem.path],
            allowPATHFallback: false,
            bundledBinaryPath: missingBundled.path
        )

        XCTAssertEqual(cli.resolveEngine(), .unavailable)
        XCTAssertNil(cli.locateBinary())

        do {
            _ = try await cli.run(arguments: ["--version"], timeout: 10)
            XCTFail("Expected MoleCLIError.binaryNotFound")
        } catch MoleCLIError.binaryNotFound {
            // expected
        } catch {
            XCTFail("Expected MoleCLIError.binaryNotFound, got \(error)")
        }

        let env = await cli.inspectEnvironment()
        XCTAssertFalse(env.isAvailable)
        XCTAssertNil(env.cliPath)
        XCTAssertEqual(env.engineSource, .unavailable)
    }

    func testNonExecutableBundledFileIsIgnoredAndUnavailable() throws {
        let sandbox = try makeTempDir(label: "non-executable")
        let nonExecBundled = sandbox.appendingPathComponent("Resources/mole/mole")
        try makeMockMoleBinary(at: nonExecBundled, version: "1.78.0", installMethod: "Manual", executable: false)

        let cli = MoleCLI(
            candidatePaths: [sandbox.appendingPathComponent("missing/mo").path],
            allowPATHFallback: false,
            bundledBinaryPath: nonExecBundled.path
        )

        XCTAssertEqual(cli.resolveEngine(), .unavailable)
        XCTAssertNil(cli.locateBinary())
    }
}
