import XCTest
@testable import RightLayout

final class HebrewQwertyCollisionTests: XCTestCase {

    // These cases type in Hebrew, so Hebrew must be a working language whatever
    // keyboard layouts the Mac running the tests has enabled.
    nonisolated(unsafe) private static var savedLanguages: Set<Language>?

    override class func setUp() {
        super.setUp()
        MainActor.assumeIsolated {
            savedLanguages = SettingsManager.shared.customEnabledLanguages
            SettingsManager.shared.customEnabledLanguages = Set(Language.allCases)
        }
    }

    override class func tearDown() {
        MainActor.assumeIsolated { SettingsManager.shared.customEnabledLanguages = savedLanguages }
        super.tearDown()
    }
    @MainActor
    override func setUp() async throws {
        let settings = SettingsManager.shared
        settings.isEnabled = true
        settings.activeLayouts = ["en": "us", "ru": "russianwin", "he": "hebrew_qwerty"]
    }

    func testHebrewQwertyCollisionPrefersEnglishForNahInAutomaticMode() async throws {
        let settings = await MainActor.run { SettingsManager.shared }
        let router = ConfidenceRouter(settings: settings)

        let token = "נאה" // "nah" typed on Hebrew-QWERTY
        let decision = await router.route(token: token, context: DetectorContext(lastLanguage: nil), mode: .automatic)

        XCTAssertEqual(decision.layoutHypothesis, .enFromHeLayout)
        XCTAssertEqual(decision.language, .english)
        XCTAssertGreaterThanOrEqual(decision.confidence, 0.70)
    }

    func testHebrewQwertyCollisionPrefersEnglishForGGInManualMode() async throws {
        let settings = await MainActor.run { SettingsManager.shared }
        let router = ConfidenceRouter(settings: settings)

        let token = "גג" // "gg" typed on Hebrew-QWERTY (also valid Hebrew word)
        let decision = await router.route(token: token, context: DetectorContext(lastLanguage: nil), mode: .manual)

        XCTAssertEqual(decision.layoutHypothesis, .enFromHeLayout)
        XCTAssertEqual(decision.language, .english)
        XCTAssertGreaterThanOrEqual(decision.confidence, 0.70)
    }

    func testCyrillicGibberishPrefersEnglishOverHebrew() async throws {
        let settings = await MainActor.run { SettingsManager.shared }
        let router = ConfidenceRouter(settings: settings)

        let token = "руддщ" // "hello" typed on RU layout
        let decision = await router.route(token: token, context: DetectorContext(lastLanguage: nil), mode: .automatic)

        XCTAssertEqual(decision.layoutHypothesis, .enFromRuLayout)
        XCTAssertEqual(decision.language, .english)
    }

    func testPureCyrillicValidRussianWordIsNotCorrectedToEnglish() async throws {
        let settings = await MainActor.run { SettingsManager.shared }
        let router = ConfidenceRouter(settings: settings)

        let token = "люблю"
        let decision = await router.route(token: token, context: DetectorContext(lastLanguage: nil), mode: .automatic)

        XCTAssertEqual(decision.layoutHypothesis, .ru)
        XCTAssertEqual(decision.language, .russian)
        XCTAssertGreaterThanOrEqual(decision.confidence, 0.70)
    }

    func testDarlingTypedInRussianLayoutPrefersEnglishOverHebrew() async throws {
        let settings = await MainActor.run { SettingsManager.shared }
        let router = ConfidenceRouter(settings: settings)

        let token = "вфкдштп" // "darling" typed on RU layout
        let decision = await router.route(token: token, context: DetectorContext(lastLanguage: .russian), mode: .automatic)

        XCTAssertEqual(decision.layoutHypothesis, .enFromRuLayout)
        XCTAssertEqual(decision.language, .english)
        XCTAssertGreaterThanOrEqual(decision.confidence, 0.70)
    }
}
