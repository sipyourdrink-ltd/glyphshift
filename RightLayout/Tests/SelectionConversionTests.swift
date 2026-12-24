// Includes changes from SergeyZh/RightLayout (f9bbdb4), Apache-2.0. Modified for GlyphShift, 2026.
import XCTest
@testable import RightLayout

/// Converting a selection, re-selecting the result and converting again must give back
/// the original text, not a word-by-word guess.
final class SelectionConversionTests: XCTestCase {
    private let conversion = SelectionConversion(
        original: "карандаш и обложка ",
        replacement: "rfhfylfi b j,kj;rf "
    )

    func testReselectedResultTogglesBack() {
        XCTAssertEqual(conversion.reverting("rfhfylfi b j,kj;rf "), "карандаш и обложка ")
    }

    func testReselectedWithoutTrailingSpaceKeepsSelectionWhitespace() {
        XCTAssertEqual(conversion.reverting("rfhfylfi b j,kj;rf"), "карандаш и обложка")
        XCTAssertEqual(conversion.reverting(" rfhfylfi b j,kj;rf\n"), " карандаш и обложка\n")
    }

    func testOtherSelectionIsNotReverted() {
        XCTAssertNil(conversion.reverting("rfhfylfi b"))
        XCTAssertNil(conversion.reverting("   "))
    }

    func testDominantLanguage() {
        XCTAssertEqual(SelectionConversion.dominantLanguage(of: "карандаш и обложка"), .russian)
        XCTAssertEqual(SelectionConversion.dominantLanguage(of: "rfhfylfi b j,kj;rf"), .english)
        XCTAssertNil(SelectionConversion.dominantLanguage(of: "123 ,."))
    }
}
