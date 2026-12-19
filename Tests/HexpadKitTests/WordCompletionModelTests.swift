import XCTest
@testable import HexpadKit

/// Unit tests for `WordCompletionModel.suggestions(prefix:in:minimumLength:limit:)`.
final class WordCompletionModelTests: XCTestCase {

    func testSuggestionsMatchDistinctDocumentWords() {
        // Words below minimumLength (x, 1) are filtered out; matches are
        // returned in alphabetical (case-insensitive) order.
        let result = WordCompletionModel.suggestions(
            prefix: "pri",
            in: "print printer printf\nlet x = 1",
            minimumLength: 2
        )
        XCTAssertEqual(result, ["print", "printer", "printf"])
    }

    func testExactPrefixIsExcludedCaseInsensitively() {
        // The word "hello" equals the prefix (case-insensitively) and is
        // excluded; "hellos" is the only suggestion.
        let result = WordCompletionModel.suggestions(
            prefix: "hello",
            in: "hello hellos",
            minimumLength: 2
        )
        XCTAssertEqual(result, ["hellos"])
    }

    func testMinimumLengthAndLimit() {
        // A prefix shorter than minimumLength yields no suggestions.
        XCTAssertEqual(
            WordCompletionModel.suggestions(prefix: "a", in: "abc abd abe", minimumLength: 2),
            []
        )
        // limit caps the result at 1 item.
        let result = WordCompletionModel.suggestions(
            prefix: "ab",
            in: "abc abd abe",
            minimumLength: 1,
            limit: 1
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first ?? "", "abc")
    }
}
