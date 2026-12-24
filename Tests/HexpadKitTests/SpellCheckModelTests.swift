import XCTest
@testable import HexpadKit

/// Unit tests for `SpellCheckModel`.
final class SpellCheckModelTests: XCTestCase {

    func testCommentRangesSorted() {
        // Only comment tokens are returned, ordered by their location.
        let tokens = [
            Token(type: .comment, range: NSRange(location: 10, length: 3), text: "//x"),
            Token(type: .keyword, range: NSRange(location: 0, length: 1), text: "a"),
            Token(type: .comment, range: NSRange(location: 2, length: 1), text: "#")
        ]
        let result = SpellCheckModel.commentRanges(in: tokens)
        XCTAssertEqual(result, [NSRange(location: 2, length: 1), NSRange(location: 10, length: 3)])
    }

    func testMisspellingsOffsets() {
        // Relative offsets from the checker are mapped to absolute positions.
        let result = SpellCheckModel.misspellings(
            in: "hello world",
            ranges: [NSRange(location: 6, length: 5)],
            checker: { _ in [NSRange(location: 1, length: 3)] }
        )
        XCTAssertEqual(result, [NSRange(location: 7, length: 3)])
    }

    func testSkipsOutOfBoundsRelative() {
        // A checker range reaching past the substring is skipped.
        let result = SpellCheckModel.misspellings(
            in: "hello",
            ranges: [NSRange(location: 0, length: 5)],
            checker: { _ in [NSRange(location: 10, length: 5)] }
        )
        XCTAssertEqual(result, [])
    }

    func testNavigation() {
        // Misses are at locations 2 and 10; navigation picks the next/previous one.
        let misses = [NSRange(location: 2, length: 1), NSRange(location: 10, length: 3)]
        XCTAssertEqual(SpellCheckModel.nextMisspelling(after: 0, in: misses), NSRange(location: 2, length: 1))
        XCTAssertEqual(SpellCheckModel.nextMisspelling(after: 2, in: misses), NSRange(location: 2, length: 1))
        XCTAssertEqual(SpellCheckModel.nextMisspelling(after: 3, in: misses), NSRange(location: 10, length: 3))
        XCTAssertNil(SpellCheckModel.nextMisspelling(after: 11, in: misses))
        XCTAssertEqual(SpellCheckModel.previousMisspelling(before: 10, in: misses), NSRange(location: 2, length: 1))
        XCTAssertNil(SpellCheckModel.previousMisspelling(before: 2, in: misses))
        XCTAssertEqual(SpellCheckModel.previousMisspelling(before: 11, in: misses), NSRange(location: 10, length: 3))
    }

    func testTooLargeText() {
        // Text over maxCheckedBytes (1_000_000) is rejected without checking.
        let text = String(repeating: "a", count: 1_000_001)
        let result = SpellCheckModel.misspellings(
            in: text,
            ranges: [NSRange(location: 0, length: 5)],
            checker: { _ in [NSRange(location: 0, length: 1)] }
        )
        XCTAssertEqual(result, [])
    }
}
