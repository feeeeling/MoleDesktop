import XCTest
@testable import MoleDesktopCore

final class LocalizationStoreTests: XCTestCase {
    func testSystemLanguageResolution() {
        XCTAssertEqual(ResolvedLanguage.resolve(from: .system, preferredLanguages: ["zh-Hans-CN", "en-US"]), .zhHans)
        XCTAssertEqual(ResolvedLanguage.resolve(from: .system, preferredLanguages: ["zh-Hant-TW"]), .zhHans)
        XCTAssertEqual(ResolvedLanguage.resolve(from: .system, preferredLanguages: ["en-US", "zh-Hans"]), .en)
        XCTAssertEqual(ResolvedLanguage.resolve(from: .system, preferredLanguages: ["ja-JP"]), .en)
        XCTAssertEqual(ResolvedLanguage.resolve(from: .system, preferredLanguages: []), .en)
        XCTAssertEqual(ResolvedLanguage.resolve(from: .zhHans, preferredLanguages: ["en-US"]), .zhHans)
        XCTAssertEqual(ResolvedLanguage.resolve(from: .en, preferredLanguages: ["zh-Hans-CN"]), .en)
    }

    @MainActor
    func testPersistenceAndLiveSwitching() {
        let suiteName = "com.moledesktop.tests.l10n.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalizationStore(defaults: defaults, preferredLanguages: ["en-US"])
        XCTAssertEqual(store.preference, .system)
        XCTAssertEqual(store.resolved, .en)
        XCTAssertEqual(store.tr("总览", "Overview"), "Overview")

        store.preference = .zhHans
        XCTAssertEqual(store.resolved, .zhHans)
        XCTAssertTrue(store.isChinese)
        XCTAssertEqual(store.tr("总览", "Overview"), "总览")

        let reloaded = LocalizationStore(defaults: defaults, preferredLanguages: ["en-US"])
        XCTAssertEqual(reloaded.preference, .zhHans)
        XCTAssertEqual(reloaded.resolved, .zhHans)
    }

    func testCoreBilingualDictionariesAreCompleteAndDistinct() {
        // 1. Navigation & Settings sections
        let navPairs: [(String, String)] = [
            (L10n.navOverview(.zhHans), L10n.navOverview(.en)),
            (L10n.navClean(.zhHans), L10n.navClean(.en)),
            (L10n.navDisk(.zhHans), L10n.navDisk(.en)),
            (L10n.navApps(.zhHans), L10n.navApps(.en)),
            (L10n.navCare(.zhHans), L10n.navCare(.en)),
            (L10n.settingsGeneral(.zhHans), L10n.settingsGeneral(.en)),
            (L10n.settingsAppearance(.zhHans), L10n.settingsAppearance(.en)),
            (L10n.settingsMenuBar(.zhHans), L10n.settingsMenuBar(.en)),
            (L10n.settingsSafety(.zhHans), L10n.settingsSafety(.en)),
            (L10n.settingsHistory(.zhHans), L10n.settingsHistory(.en)),
            (L10n.settingsAbout(.zhHans), L10n.settingsAbout(.en)),
            (L10n.cleanScreenTitle(.zhHans), L10n.cleanScreenTitle(.en)),
            (L10n.cleanScreenExitButton(.zhHans), L10n.cleanScreenExitButton(.en))
        ]
        for (zh, en) in navPairs {
            XCTAssertFalse(zh.isEmpty)
            XCTAssertFalse(en.isEmpty)
            XCTAssertNotEqual(zh, en)
        }

        // 2. All 6 seeds, 4 styles, 3 appearance modes
        for seed in MeridianThemeSeed.allCases {
            XCTAssertNotEqual(L10n.seedName(seed, .zhHans), L10n.seedName(seed, .en))
        }
        for style in PrismColorStyle.allCases {
            XCTAssertNotEqual(L10n.styleName(style, .zhHans), L10n.styleName(style, .en))
            XCTAssertNotEqual(L10n.styleSubtitle(style, .zhHans), L10n.styleSubtitle(style, .en))
        }
        for mode in AppAppearanceMode.allCases {
            XCTAssertNotEqual(L10n.appearanceName(mode, .zhHans), L10n.appearanceName(mode, .en))
        }

        // 3. Engine sources & menu bar styles
        for source in [MoleEngineSource.system(path: "/opt/homebrew/bin/mo"), .bundled(path: "/App/mole"), .unavailable] {
            XCTAssertNotEqual(L10n.engineSourceLabel(source, .zhHans), L10n.engineSourceLabel(source, .en))
        }
        for style in MenuBarMetricStyle.allCases {
            XCTAssertNotEqual(L10n.menuBarStyleLabel(style, .zhHans), L10n.menuBarStyleLabel(style, .en))
        }

        // 4. All 11 leftover kinds & all 19 canonical optimize action IDs
        for kind in LeftoverKind.allCases {
            XCTAssertNotEqual(L10n.leftoverKindLabel(kind, .zhHans), L10n.leftoverKindLabel(kind, .en))
        }
        for spec in OptimizeTaskCatalog.specifications {
            let zh = L10n.optimizeTaskTitle(actionID: spec.actionID, fallback: spec.title, .zhHans)
            let en = L10n.optimizeTaskTitle(actionID: spec.actionID, fallback: spec.title, .en)
            XCTAssertFalse(zh.isEmpty)
            XCTAssertFalse(en.isEmpty)
            XCTAssertNotEqual(zh, en, "Expected localized ZH title for \(spec.actionID)")
        }
    }

    func testLocalizedTechnicalTermsAndPathAbbreviation() {
        // P2-1: Technical status and hardware terms localize cleanly into Chinese
        XCTAssertEqual(L10n.smartStatus("Verified", .zhHans), "校验正常")
        XCTAssertEqual(L10n.smartStatus("Verified", .en), "Verified")
        XCTAssertEqual(L10n.sipStatus("Enabled", .zhHans), "已启用")
        XCTAssertEqual(L10n.sipStatus("Disabled", .zhHans), "未启用")
        XCTAssertEqual(L10n.sipStatus("Enabled", .en), "Enabled")
        XCTAssertEqual(
            L10n.cpuModel("Apple M4 Pro (12-core CPU · 16-core GPU)", .zhHans),
            "Apple M4 Pro (12 核 CPU · 16 核 GPU)"
        )
        XCTAssertEqual(
            L10n.cpuModel("Apple M4 Pro (12-core CPU · 16-core GPU)", .en),
            "Apple M4 Pro (12-core CPU · 16-core GPU)"
        )

        let mail = RunningAppDescriptor(bundleID: "com.apple.mail", displayName: "Mail", processIdentifier: 1)
        let safari = RunningAppDescriptor(bundleID: "com.apple.Safari", displayName: "Safari", processIdentifier: 2)
        let messages = RunningAppDescriptor(bundleID: "com.apple.MobileSMS", displayName: "Messages", processIdentifier: 3)
        XCTAssertEqual(L10n.databaseAppName(mail, .zhHans), "邮件")
        XCTAssertEqual(L10n.databaseAppName(safari, .zhHans), "Safari")
        XCTAssertEqual(L10n.databaseAppName(messages, .zhHans), "信息")
        XCTAssertEqual(L10n.databaseAppName(mail, .en), "Mail")
        XCTAssertEqual(L10n.databaseAppName(messages, .en), "Messages")
        XCTAssertTrue(L10n.optimizeTaskTitle(actionID: "sqlite_vacuum", fallback: "", .zhHans).contains("邮件 / Safari / 信息"))

        // P1-3: Home path abbreviation with boundary safety
        let home = "/Users/feeling"
        XCTAssertEqual(PathFormatting.abbreviatingHome("/Users/feeling", homeDirectory: home), "~")
        XCTAssertEqual(
            PathFormatting.abbreviatingHome("/Users/feeling/Library/Application Support/zoom.us", homeDirectory: home),
            "~/Library/Application Support/zoom.us"
        )
        XCTAssertEqual(
            PathFormatting.abbreviatingHome("/Users/feeling2/Documents", homeDirectory: home),
            "/Users/feeling2/Documents"
        )
        XCTAssertEqual(
            PathFormatting.abbreviatedParentDirectory(
                "/Users/feeling/Library/Developer/Xcode/DerivedData/MoleDesktop-ewq9r8a1",
                homeDirectory: home
            ),
            "~/Library/Developer/Xcode/DerivedData"
        )
    }
}
