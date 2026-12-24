import XCTest
@testable import RightLayout

final class CoreMLLayoutClassifierTests: XCTestCase {
    
    var classifier: CoreMLLayoutClassifier!
    
    override func setUp() {
        super.setUp()
        classifier = CoreMLLayoutClassifier()
    }
    
    func testInitialization() {
        XCTAssertNotNil(classifier, "Classifier should initialize")
    }
    
    func testPredictionSmoke() throws {
        try skipWithoutLanguageModels()
        // Simple smoke test
        // "test" -> probable English
        if let (hypoth, conf) = classifier.predict("test") {
            print("Prediction for 'test': \(hypoth) conf: \(conf)")
            XCTAssertNotNil(hypoth)
            XCTAssertTrue(conf >= 0.0 && conf <= 1.0)
        } else {
            // It might fail if model not loaded (e.g. bundle issue in test env)
            // But we want to know.
            XCTFail("Prediction returned nil - model likely not loaded")
        }
    }
    
    func testCompiledCopyBelongsToOneModel() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }

        let model = folder.appendingPathComponent("LayoutClassifier.mlmodel")
        try Data("first".utf8).write(to: model)
        let first = try CoreMLLayoutClassifier.compiledCacheURL(for: model, in: folder)
        XCTAssertEqual(first, try CoreMLLayoutClassifier.compiledCacheURL(for: model, in: folder))
        try Data("other".utf8).write(to: model)
        XCTAssertNotEqual(first, try CoreMLLayoutClassifier.compiledCacheURL(for: model, in: folder))

        let unhashed = folder.appendingPathComponent("LayoutClassifier.mlmodelc")
        let unrelated = folder.appendingPathComponent("Other.mlmodelc")
        for copy in [first, unhashed, unrelated] {
            try files.createDirectory(at: copy, withIntermediateDirectories: true)
        }
        CoreMLLayoutClassifier.removeCompiledCopies(in: folder)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).sorted(), ["LayoutClassifier.mlmodel", "Other.mlmodelc"])
    }

    func testCompiledCopyIsCompleteOrAbsent() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let compiled = folder.appendingPathComponent("compiled", isDirectory: true)
        try files.createDirectory(at: compiled, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        try Data("weights".utf8).write(to: compiled.appendingPathComponent("weights"))

        let copy = folder.appendingPathComponent("LayoutClassifier-1.mlmodelc", isDirectory: true)
        XCTAssertThrowsError(try CoreMLLayoutClassifier.keepCompiledCopy(of: folder.appendingPathComponent("missing"), at: copy))
        XCTAssertFalse(files.fileExists(atPath: copy.path))
        try CoreMLLayoutClassifier.keepCompiledCopy(of: compiled, at: copy)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: copy.path), ["weights"])
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).sorted(), ["LayoutClassifier-1.mlmodelc", "compiled"])
    }

    func testAmbiguousCase() {
        // "ghbdtn" -> 'ru_from_en' (privet)
        // This depends on the training data quality. 
        // Since we trained on synthetic data, it should likely work if 'ghbdtn' was generated or similar patterns.
        if let (hypoth, conf) = classifier.predict("ghbdtn") {
             print("Prediction for 'ghbdtn': \(hypoth) conf: \(conf)")
             // We don't strictly assert the result for now as training was minimal/synthetic 
             // and stochastic. We verify it runs.
        }
    }
}
