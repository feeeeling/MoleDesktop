import Foundation
import XCTest
@testable import MoleDesktopCore

final class UninstallPermissionEscalationTests: XCTestCase {
    private final class MockRunningInspector: RunningApplicationInspecting, @unchecked Sendable {
        var apps: [RunningAppDescriptor] = []
        func runningApplications() -> [RunningAppDescriptor] { apps }
    }

    private func makeSandbox(label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("moledesktop-perm-test-\(label)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    private final class CounterBox: @unchecked Sendable {
        var value = 0
    }

    func testResilientTrashExecutorFallsBackOnlyOnPermissionErrors() throws {
        let sandbox = try makeSandbox(label: "resilient-fallback")
        let trashDir = sandbox.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)

        // 1. Direct success must never call fallback
        let file1 = sandbox.appendingPathComponent("direct.app")
        try Data("ok".utf8).write(to: file1)
        let fallbackCalls = CounterBox()
        let directSuccessExecutor = PathSafetyGuard.resilientTrashExecutor(
            directExecutor: { url in
                let dest = trashDir.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: dest)
                return dest
            },
            fallbackExecutor: { _ in
                fallbackCalls.value += 1
                return nil
            }
        )
        let outcome1 = PathSafetyGuard.safeTrashItemDetailed(
            at: file1.path,
            homeDirectory: sandbox.path,
            trashExecutor: directSuccessExecutor
        )
        XCTAssertTrue(outcome1.didMoveToTrash)
        XCTAssertEqual(fallbackCalls.value, 0)

        // 2. Non-permission error (read-only volume) must NOT trigger fallback
        let file2 = sandbox.appendingPathComponent("readonly.app")
        try Data("ro".utf8).write(to: file2)
        let nonPermExecutor = PathSafetyGuard.resilientTrashExecutor(
            directExecutor: { _ in
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileWriteVolumeReadOnlyError,
                    userInfo: [NSLocalizedDescriptionKey: "Read-only volume"]
                )
            },
            fallbackExecutor: { _ in
                fallbackCalls.value += 1
                return nil
            }
        )
        let outcome2 = PathSafetyGuard.safeTrashItemDetailed(
            at: file2.path,
            homeDirectory: sandbox.path,
            trashExecutor: nonPermExecutor
        )
        XCTAssertFalse(outcome2.didMoveToTrash)
        XCTAssertEqual(fallbackCalls.value, 0)

        // 3. Permission denied (EPERM / NSFileWriteNoPermissionError) MUST trigger fallback and succeed
        let file3 = sandbox.appendingPathComponent("tcc-blocked.app")
        try Data("blocked".utf8).write(to: file3)
        let fallbackExecutor = PathSafetyGuard.resilientTrashExecutor(
            directExecutor: { _ in
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileWriteNoPermissionError,
                    userInfo: [
                        NSLocalizedDescriptionKey: "Operation not permitted",
                        NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
                    ]
                )
            },
            fallbackExecutor: { url in
                fallbackCalls.value += 1
                let dest = trashDir.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: dest)
                return dest
            }
        )
        let outcome3 = PathSafetyGuard.safeTrashItemDetailed(
            at: file3.path,
            homeDirectory: sandbox.path,
            trashExecutor: fallbackExecutor
        )
        XCTAssertTrue(outcome3.didMoveToTrash)
        XCTAssertEqual(fallbackCalls.value, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file3.path))
    }

    func testCommitUninstallPlanWithAdministratorPrivilegesRespectsPreflightAndComputesFreedBytes() throws {
        let sandbox = try makeSandbox(label: "admin-batch")
        let fakeHome = sandbox.appendingPathComponent("home")
        let appsDir = sandbox.appendingPathComponent("Applications")
        let configDir = fakeHome.appendingPathComponent(".config/mole")
        let trashDir = fakeHome.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)

        let appBundle = appsDir.appendingPathComponent("ProtectedUtility.app")
        try FileManager.default.createDirectory(at: appBundle, withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: 4096).write(to: appBundle.appendingPathComponent("Payload.bin"))

        let inspector = MockRunningInspector()
        let whitelistSvc = WhitelistService(configDirectory: configDir.path, homeDirectory: fakeHome.path)
        let service = SoftwareService(
            whitelistService: whitelistSvc,
            runningAppInspector: inspector,
            homeDirectory: fakeHome.path
        )

        let app = InstalledApp(
            name: "ProtectedUtility",
            bundleID: "com.example.protectedutility",
            path: appBundle.path,
            version: "1.0",
            source: "App",
            uninstallName: "ProtectedUtility",
            bundleSizeBytes: 4096,
            lastUsedDate: nil
        )
        let snapshot = try XCTUnwrap(FileIdentitySnapshot.capture(at: appBundle.path, homeDirectory: fakeHome.path))
        let leftover = AppLeftover(
            path: appBundle.path,
            kind: .appBundle,
            sizeBytes: 4096,
            isFromMoleDryRun: false,
            confidence: .exact,
            matchReason: "Primary application bundle",
            identitySnapshot: snapshot,
            isSelected: true
        )
        let plan = service.prepareUninstallPlan(for: app, leftovers: [leftover], homeDirectory: fakeHome.path)
        XCTAssertTrue(plan.canCommit)

        // 1. Running app must block elevated batch before executor is called
        inspector.apps = [
            RunningAppDescriptor(
                bundleID: app.bundleID,
                displayName: app.name,
                processIdentifier: 9999,
                bundleURL: appBundle,
                executableURL: nil
            )
        ]
        var elevatedCalls = 0
        let blockedReceipt = service.commitUninstallPlanWithAdministratorPrivileges(
            plan,
            homeDirectory: fakeHome.path
        ) { _, _, _, _ in
            elevatedCalls += 1
            return []
        }
        XCTAssertTrue(blockedReceipt.didAbortBeforeTrash)
        XCTAssertEqual(elevatedCalls, 0)

        // 2. Once app quits, elevated batch runs with frozen identity and reports freed bytes
        inspector.apps = []
        let okReceipt = service.commitUninstallPlanWithAdministratorPrivileges(
            plan,
            homeDirectory: fakeHome.path
        ) { items, _, _, _ in
            elevatedCalls += 1
            XCTAssertEqual(items.count, 1)
            XCTAssertEqual(items[0].expectedIdentity, snapshot)
            let dest = trashDir.appendingPathComponent("ProtectedUtility.app")
            try? FileManager.default.moveItem(at: appBundle, to: dest)
            return [.trashed(originalPath: items[0].path, trashURL: dest)]
        }
        XCTAssertFalse(okReceipt.didAbortBeforeTrash)
        XCTAssertEqual(elevatedCalls, 1)
        XCTAssertEqual(okReceipt.batchReport.trashedCount, 1)
        XCTAssertEqual(okReceipt.batchReport.freedBytes, 4096)
    }
}
