import XCTest
@testable import RightLayout

/// With learning off nothing is learned or written, and nothing learned earlier is used.
final class LearningOffTests: XCTestCase {
    private let app = "com.example.editor"
    private let key = ContextKey(global: 0, app: 1, appIntent: 2, appTime: 3)
    private var directory = URL(fileURLWithPath: NSTemporaryDirectory())
    private var wasLearning = true

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        wasLearning = await MainActor.run { SettingsManager.shared.isLearningEnabled }
        await setLearning(true)
    }

    override func tearDown() async throws {
        await setLearning(wasLearning)
        try? FileManager.default.removeItem(at: directory)
    }

    private func setLearning(_ on: Bool) async {
        await MainActor.run { SettingsManager.shared.isLearningEnabled = on }
    }

    private func subdirectory(_ name: String) -> URL {
        directory.appendingPathComponent(name, isDirectory: true)
    }

    private func writtenFiles() -> [String] {
        let all = FileManager.default.enumerator(atPath: directory.path)?.compactMap { $0 as? String } ?? []
        return all.filter { $0.contains(".") }.sorted()
    }

    func testNothingIsWrittenWithLearningOff() async throws {
        await setLearning(false)
        let store = PersonalizationStore(customDirectory: subdirectory("priors"))
        let risk = RiskController(customDirectory: subdirectory("risk"))
        let patterns = SentencePatternTracker(customDirectory: subdirectory("patterns"))
        await patterns.enableTestOverride()
        let collector = FeedbackCollector(store: store, riskController: risk)
        let features = await FeatureExtractor(saltOverride: Data(repeating: 1, count: 32))
            .extract(text: "word", phraseBuffer: "", appBundleId: app, intent: "prose")

        let id = await collector.register(targetLayout: "ru", features: features)
        await collector.reportOutcome(trackingId: id, outcome: .accepted)
        await patterns.record(appBundleId: app, sequence: [.russian], next: nil)
        // The stores write two seconds after a change.
        try await Task.sleep(nanoseconds: 2_600_000_000)

        XCTAssertEqual(writtenFiles(), [])
        let priors = await store.allPriors()
        let states = await risk.allStates()
        let seen = await patterns.allPatterns()
        XCTAssertTrue(priors.isEmpty)
        XCTAssertTrue(states.isEmpty)
        XCTAssertTrue(seen.isEmpty)
    }

    func testNothingLearnedIsUsedWithLearningOff() async throws {
        let store = PersonalizationStore(customDirectory: subdirectory("priors"))
        let risk = RiskController(customDirectory: subdirectory("risk"))
        let patterns = SentencePatternTracker(customDirectory: subdirectory("patterns"))
        await patterns.enableTestOverride()
        let extractor = FeatureExtractor(saltOverride: Data(repeating: 1, count: 32))
        let features = await extractor.extract(text: "", phraseBuffer: "", appBundleId: app, intent: "prose")
        let hints = LayoutHintService(riskController: risk, personalizationStore: store, featureExtractor: extractor)

        await store.updatePriors(for: features.appBundleIdHash, layout: "ru", delta: 5)
        for _ in 0..<5 {
            await risk.recordFeedback(contextKey: key, isSuccess: false)
            await patterns.record(appBundleId: app, sequence: [.russian], next: .english)
        }
        var hint = await hints.suggestLayout(for: app)
        XCTAssertEqual(hint, .russian)

        await setLearning(false)

        let priors = await store.getPriors(for: features.appBundleIdHash)
        let policy = await risk.demote(policy: .autoApply, contextKey: key)
        let boost = await patterns.confidenceBoost(appBundleId: app, sequence: [.russian], candidate: .english)
        hint = await hints.suggestLayout(for: app)
        XCTAssertEqual(priors, [:])
        XCTAssertEqual(policy, .autoApply)
        XCTAssertEqual(boost, 0)
        XCTAssertNil(hint)

        // What was learned earlier is kept, and used again once learning is back on.
        let kept = await store.allPriors()
        XCTAssertEqual(kept[features.appBundleIdHash], ["ru": 5])
        await setLearning(true)
        let demoted = await risk.demote(policy: .autoApply, contextKey: key)
        let boostedAgain = await patterns.confidenceBoost(appBundleId: app, sequence: [.russian], candidate: .english)
        XCTAssertEqual(demoted, .suggestHint)
        XCTAssertGreaterThan(boostedAgain, 0)
    }

    func testOldPriorsDoNotDecayWithLearningOff() async throws {
        let file = subdirectory("priors").appendingPathComponent("store.json")
        try FileManager.default.createDirectory(at: subdirectory("priors"), withIntermediateDirectories: true)
        let saved = Data(#"{"version":3,"contextPriors":{"1":{"ru":4}},"lastDecayDate":0,"totalLearningEvents":1}"#.utf8)
        try saved.write(to: file)
        await setLearning(false)

        await PersonalizationStore(customDirectory: subdirectory("priors")).applyDecay()
        try await Task.sleep(nanoseconds: 2_600_000_000)

        XCTAssertEqual(try Data(contentsOf: file), saved)
    }

    func testNoAdapterWeightsAreWrittenAfterACorrection() async throws {
        // Where the removed model wrote under tests.
        let oldTestFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("rightlayout_adapter_tests/adapter_weights_v4.json")
        try? FileManager.default.removeItem(at: oldTestFile)
        let store = PersonalizationStore(customDirectory: subdirectory("priors"))
        let collector = FeedbackCollector(store: store, riskController: RiskController(customDirectory: subdirectory("risk")))
        let features = await FeatureExtractor(saltOverride: Data(repeating: 1, count: 32))
            .extract(text: "word", phraseBuffer: "", appBundleId: app, intent: "prose")

        let id = await collector.register(targetLayout: "ru", features: features)
        await collector.reportOutcome(trackingId: id, outcome: .accepted)
        try await Task.sleep(nanoseconds: 2_600_000_000)

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldTestFile.path))
        XCTAssertEqual(writtenFiles().filter { $0.contains("adapter") }, [])
    }

    func testAdapterWeightsFromAnEarlierBuildAreDeleted() throws {
        let personalization = subdirectory("Personalization")
        try FileManager.default.createDirectory(at: personalization, withIntermediateDirectories: true)
        for name in ["adapter_weights_v4.json", "store.json"] {
            try Data("{}".utf8).write(to: personalization.appendingPathComponent(name))
        }

        GlyphShiftStorage.removeRetiredFiles(in: directory)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: personalization.path), ["store.json"])
    }
}
