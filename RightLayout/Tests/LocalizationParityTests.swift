import XCTest
@testable import RightLayout

final class LocalizationParityTests: XCTestCase {
    private func keys(_ language: String) throws -> Set<String> {
        let path = try XCTUnwrap(Bundle.rightLayoutResources.path(forResource: language, ofType: "lproj"))
        let table = URL(fileURLWithPath: path).appendingPathComponent("Localizable.strings")
        let strings = try XCTUnwrap(NSDictionary(contentsOf: table) as? [String: String])
        return Set(strings.keys)
    }

    func testEveryLanguageHasTheSameKeys() throws {
        let english = try keys("en")
        for language in ["ru", "he"] {
            let other = try keys(language)
            XCTAssertEqual(english.subtracting(other).sorted(), [], "Missing in \(language)")
            XCTAssertEqual(other.subtracting(english).sorted(), [], "Only in \(language)")
        }
    }

    /// Between two Latin or Cyrillic words a line runs left to right even in a Hebrew
    /// sentence, so "←" there points from the result back to the typed text. A word filled
    /// in later can be of any alphabet: next to "←" it needs isolates.
    func testHebrewArrowsPointAtTheResult() throws {
        let path = try XCTUnwrap(Bundle.rightLayoutResources.path(forResource: "he", ofType: "lproj"))
        let table = URL(fileURLWithPath: path).appendingPathComponent("Localizable.strings")
        let strings = try XCTUnwrap(NSDictionary(contentsOf: table) as? [String: String])
        let letter = #"[\p{Latin}\p{Cyrillic}]"#
        let wrong = [
            #"^[^\p{L}]*"# + letter + ".*←",
            letter + #"[^\p{L}%]*←[^\p{L}%]*"# + letter,
            #"%@[^\p{L}\u2069]*←"#,
            #"←[^\p{L}\u2068]*%@"#
        ].joined(separator: "|")
        XCTAssertEqual(strings.values.filter { $0.range(of: wrong, options: .regularExpression) != nil }.sorted(), [])
    }
}
