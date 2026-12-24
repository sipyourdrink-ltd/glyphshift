import XCTest
@testable import RightLayout

final class TraceRedactionTests: XCTestCase {
    func testTraceLineDescribesTypedTextWithoutRepeatingIt() {
        let word = "ghbdtn"
        let keys = [
            "token", "typed_token", "last_committed", "verified_text", "replacement", "text",
            "expected_text", "corrected", "pending", "phrase", "word_before_caret"
        ]

        for key in keys {
            let line = RuntimeTraceLogger.payload([key: word, "reason": "tab_not_in_field"])

            XCTAssertFalse(line.contains(word), "\(key): \(line)")
            XCTAssertTrue(line.contains("\(key)=[len=6 latin=6 "), line)
            XCTAssertTrue(line.contains("reason=tab_not_in_field"), line)
        }
    }
}
