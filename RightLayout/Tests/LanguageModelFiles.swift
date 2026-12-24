import XCTest
@testable import RightLayout

/// Skips a test whose result depends on the language model files, which are not in this
/// repository (see README.md, "Language models"). Where the files are present it runs.
func skipWithoutLanguageModels() throws {
    let bundle = Bundle.rightLayoutResources
    func has(_ name: String, _ extensions: [String]) -> Bool {
        extensions.contains {
            bundle.url(forResource: name, withExtension: $0) != nil
                || bundle.url(forResource: name, withExtension: $0, subdirectory: "LanguageModels") != nil
        }
    }

    var missing: [String] = []
    for language in ["ru", "en", "he"] {
        if !has("\(language)_trigrams", ["json"]) { missing.append("\(language)_trigrams.json") }
        if !has("\(language)_unigrams", ["tsv"]) { missing.append("\(language)_unigrams.tsv") }
    }
    if !has("LayoutClassifier", ["mlmodelc", "mlmodel"]) { missing.append("LayoutClassifier.mlmodel") }
    try XCTSkipUnless(missing.isEmpty, "Needs language model files that are not in the repository: \(missing.joined(separator: ", "))")
}
