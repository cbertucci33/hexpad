import XCTest
@testable import HexpadKit

final class SnippetSessionTests: XCTestCase {

    func testPlaceholders() {
        let session = SnippetSession(body: "hello $1 world $2")
        XCTAssertEqual(session.insertedText, "hello  world ")
        XCTAssertEqual(session.placeholderRanges.count, 2)
        XCTAssertEqual(session.placeholderRanges[0], NSRange(location: 6, length: 0))
        XCTAssertEqual(session.placeholderRanges[1], NSRange(location: 13, length: 0))
        XCTAssertNil(session.finalCaret)
    }

    func testFinalCaret() {
        let session = SnippetSession(body: "x$0y")
        XCTAssertEqual(session.insertedText, "xy")
        XCTAssertEqual(session.finalCaret, 1)
        XCTAssertTrue(session.placeholderRanges.isEmpty)
    }

    func testEscapedDollar() {
        let session = SnippetSession(body: "price \\$5")
        XCTAssertEqual(session.insertedText, "price $5")
        XCTAssertTrue(session.placeholderRanges.isEmpty)
        XCTAssertNil(session.finalCaret)
    }

    func testDuplicatePlaceholders() {
        let session = SnippetSession(body: "$1 $1")
        XCTAssertEqual(session.insertedText, " ")
        XCTAssertEqual(session.placeholderRanges, [NSRange(location: 0, length: 0), NSRange(location: 1, length: 0)])
    }

    func testNoPlaceholders() {
        let session = SnippetSession(body: "plain")
        XCTAssertEqual(session.insertedText, "plain")
        XCTAssertTrue(session.placeholderRanges.isEmpty)
        XCTAssertNil(session.finalCaret)
    }

    func testNavigation() {
        let session = SnippetSession(body: "$1 $1")
        XCTAssertEqual(session.nextPlaceholder(after: 1), NSRange(location: 1, length: 0))
        XCTAssertEqual(session.previousPlaceholder(before: 2), NSRange(location: 1, length: 0))
        XCTAssertNil(session.nextPlaceholder(after: 2))
        XCTAssertNil(session.previousPlaceholder(before: 0))
    }
}
