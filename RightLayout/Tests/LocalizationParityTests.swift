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
}
