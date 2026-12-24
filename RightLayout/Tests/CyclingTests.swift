import XCTest
@testable import RightLayout

final class CyclingTests: XCTestCase {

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
    var engine: CorrectionEngine!
    
    @MainActor
    override func setUp() async throws {
        let settings = SettingsManager.shared
        settings.isEnabled = true
        settings.activeLayouts = ["en": "us", "ru": "russianwin", "he": "hebrew"]
        engine = CorrectionEngine(settings: settings)
    }
    
    @MainActor
    func testFirstRoundTwoStates() async throws {
        let initial = await engine.correctLastWord("ghbdtn")
        XCTAssertEqual(initial, "привет")
        
        let cycle1 = await engine.cycleCorrection()
        XCTAssertEqual(cycle1, "ghbdtn") // Undo
        
        let cycle2 = await engine.cycleCorrection()
        XCTAssertEqual(cycle2, "привет") // Redo
    }
    
    @MainActor
    func testSecondRoundThreeStates() async throws {
        // Setup: same as above
        _ = await engine.correctLastWord("ghbdtn") // -> привет
        _ = await engine.cycleCorrection() // -> ghbdtn (Undo)
        _ = await engine.cycleCorrection() // -> привет (Redo)
        
        // Next press should expand to Round 2 and show a 3rd option
        let cycle3 = await engine.cycleCorrection()
        XCTAssertNotEqual(cycle3, "ghbdtn")
        XCTAssertNotEqual(cycle3, "привет")
    }
    
    @MainActor
    func testTypingResetsCyclingRound() async throws {
        _ = await engine.correctLastWord("ghbdtn")
        await engine.resetCycling()
        
        let state = await engine.hasCyclingState()
        XCTAssertFalse(state)
    }
}
