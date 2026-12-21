import XCTest
@testable import HexpadKit

/// Unit tests for `SmartHighlight` and `TagMatcher` (offsets are UTF-16).
final class SmartHighlightTests: XCTestCase {

    func testWordRangeFindsIdentifierAtCaret() {
        let text = "let foo = 1\n"
        let range = SmartHighlight.wordRange(in: text, caret: 5)
        XCTAssertNotNil(range)
        XCTAssertEqual((text as NSString).substring(with: range!), "foo")

        // Caret 8 sits on the space before '='; no word is adjacent there,
        // so the source returns nil (caret 3 is adjacent to 't', so it
        // would return "let").
        XCTAssertNil(SmartHighlight.wordRange(in: text, caret: 8))
    }

    func testRangesOfWordRespectsCaseAndWholeWord() {
        let text = "foo bar Foo fooBar foo\n"
        let exact = SmartHighlight.ranges(ofWord: "foo", in: text,
                                           caseSensitive: true, wholeWord: true)
        XCTAssertEqual(exact.count, 2)
        for range in exact {
            XCTAssertEqual((text as NSString).substring(with: range), "foo")
        }
        let insensitive = SmartHighlight.ranges(ofWord: "foo", in: text,
                                                 caseSensitive: false, wholeWord: true)
        XCTAssertEqual(insensitive.count, 3)
        let substrings = insensitive.map { (text as NSString).substring(with: $0) }
        XCTAssertTrue(substrings.contains("Foo"), "case-insensitive match includes 'Foo'")
        for substring in substrings where substring != "Foo" {
            XCTAssertEqual(substring, "foo")
        }
    }

    func testTagMatcherFindsMatchingTagRanges() {
        let text = "<div><span>x</span></div>"
        let spanLocation = (text as NSString).range(of: "span").location
        let caret = spanLocation + 1
        let ranges = TagMatcher.matchingTagRanges(in: text, caret: caret)
        XCTAssertNotNil(ranges)
        let matchedRanges = ranges!
        XCTAssertEqual(matchedRanges.count, 2)
        for range in matchedRanges {
            XCTAssertEqual((text as NSString).substring(with: range), "span")
        }
        XCTAssertNil(TagMatcher.matchingTagRanges(in: "plain text", caret: 3))
    }

    func testUnmatchedOpenTagName() {
        let text = "<div><span>x</span>"
        XCTAssertEqual(TagMatcher.unmatchedOpenTagName(in: text, before: (text as NSString).length),
                       "div")
        XCTAssertNil(TagMatcher.unmatchedOpenTagName(in: "<div><span>x</span></div>",
                                                      before: 25))
        // Self-closing tags and comments do not push onto the stack.
        XCTAssertNil(TagMatcher.unmatchedOpenTagName(in: "<img src=\"a\"/> <!-- <p> -->",
                                                      before: 27))
        XCTAssertEqual(TagMatcher.unmatchedOpenTagName(in: "<div><img src=\"a\"/>\n",
                                                       before: 20),
                       "div")
    }
}
