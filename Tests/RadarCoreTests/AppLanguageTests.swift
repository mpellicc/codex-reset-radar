import XCTest

@testable import RadarCore

final class AppLanguageTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "AppLanguageTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testNothingStoredLoadsAsSystemEvenWhenGlobalDomainHasLanguages() {
        let store = UserDefaultsAppLanguageStore(defaults: defaults, domainName: suiteName)
        XCTAssertEqual(store.load(), .system)
    }

    func testEveryBundledLanguageRoundTrips() {
        let store = UserDefaultsAppLanguageStore(defaults: defaults, domainName: suiteName)
        for language in AppLanguage.bundled {
            store.save(language)
            XCTAssertEqual(
                defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String],
                [language.rawValue]
            )
            XCTAssertEqual(store.load(), language)
            XCTAssertNotNil(language.nativeName)
        }
    }

    func testSavingSystemClearsOverride() {
        let store = UserDefaultsAppLanguageStore(defaults: defaults, domainName: suiteName)
        store.save(.italian)
        XCTAssertEqual(store.load(), .italian)

        store.save(.system)
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"])
        XCTAssertEqual(store.load(), .system)
        XCTAssertNil(AppLanguage.system.nativeName)
    }

    func testRegionalSystemSettingsTagsMatchBundledLanguages() {
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["en-GB"]), .english)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["it-IT"]), .italian)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["es-419"]), .spanish)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["fr-CA"]), .french)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["de-AT"]), .german)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["zh-Hans-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["zh_CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["zh-SG"]), .simplifiedChinese)
    }

    func testUnsupportedTagsFallBackToSystem() {
        XCTAssertEqual(AppLanguage.matching(appleLanguages: nil), .system)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: []), .system)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: [""]), .system)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["zh-Hant-TW"]), .system)
        XCTAssertEqual(AppLanguage.matching(appleLanguages: ["ja-JP"]), .system)
    }

    func testMissingDomainNameReadsAsSystem() {
        let store = UserDefaultsAppLanguageStore(defaults: defaults, domainName: nil)
        XCTAssertEqual(store.load(), .system)
    }
}
