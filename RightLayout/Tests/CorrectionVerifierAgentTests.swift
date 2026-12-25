import XCTest
@testable import RightLayout

/// The verifier is on in the app. It refuses a conversion that gives no word of the target
/// language, and it has to know the same words as the router that proposed the conversion.
final class CorrectionVerifierAgentTests: XCTestCase {
    private var originalPipeline = DecisionPipelineSettings.default

    @MainActor
    override func setUp() async throws {
        originalPipeline = SettingsManager.shared.decisionPipeline
        SettingsManager.shared.decisionPipeline = .default
    }

    @MainActor
    override func tearDown() async throws {
        SettingsManager.shared.decisionPipeline = originalPipeline
    }

    private func verify(_ original: String, _ proposed: String) async -> CorrectionVerifierAgent.VerifiedDecision {
        await CorrectionVerifierAgent().verify(
            original: original,
            proposed: proposed,
            hypothesis: .ruFromEnLayout,
            baseConfidence: 0.95,
            context: .init(sentenceDominantLanguage: nil, sentenceWordCount: 0),
            activeLayouts: ["en": "us", "ru": "russianwin"]
        )
    }

    private func skipWithoutRussianDictionary() throws {
        try XCTSkipIf(SystemWordValidator().confidence(for: "нажали", language: .russian) < 1, "macOS has no Russian dictionary here")
    }

    func testWordThatOnlyTheSystemDictionaryHasIsAccepted() async throws {
        try skipWithoutRussianDictionary()
        let decision = await verify("yf;fkb", "нажали")
        XCTAssertTrue(decision.shouldApply, decision.reason)
        XCTAssertEqual(decision.adjustedConfidence, 0.95, accuracy: 0.001)
    }

    func testLettersThatAreNoWordAreRefused() async {
        let decision = await verify("]s]ofqm", "ъыъщйь")
        XCTAssertFalse(decision.shouldApply)
    }

    /// In capitals the system dictionary takes any letters for a word.
    func testCapitalsThatAreNoWordAreRefused() async throws {
        try skipWithoutRussianDictionary()
        for (original, proposed) in [("U{PI", "ГХЗШ"), ("}S}O", "ЪЫЪЩ"), ("YF:FKB }S}O", "НАЖАЛИ ЪЫЪЩ")] {
            let decision = await verify(original, proposed)
            XCTAssertFalse(decision.shouldApply, "\(proposed): \(decision.reason)")
        }
    }

    func testAWordInCapitalsIsAcceptedLikeInSmallLetters() async throws {
        try skipWithoutRussianDictionary()
        for (original, proposed) in [("YF:FKB", "НАЖАЛИ"), ("Yf;fkb", "Нажали")] {
            let decision = await verify(original, proposed)
            XCTAssertTrue(decision.shouldApply, "\(proposed): \(decision.reason)")
        }
    }

    func testOneKnownWordDoesNotCarryAnUnknownOne() async throws {
        try skipWithoutRussianDictionary()
        let decision = await verify("yf;fkb ]s]o", "нажали ъыъщ")
        XCTAssertFalse(decision.shouldApply, decision.reason)
    }

    func testTheSystemDictionaryIsNotAskedWhenItsStepIsOff() async throws {
        try skipWithoutRussianDictionary()
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.systemSpellChecker, enabled: false) }
        let decision = await verify("yf;fkb", "нажали")
        XCTAssertFalse(decision.shouldApply)
    }
}
