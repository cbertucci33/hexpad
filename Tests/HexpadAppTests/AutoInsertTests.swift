import XCTest
import AppKit
@testable import Hexpad

/// Coverage for the static Auto-insert helpers on MainWindowController.
class AutoInsertTests: XCTestCase {

    func testPredefinedAndCustomPairs() {
        let quote = MainWindowController.autoClosePair(for: "\"")
        XCTAssertNotNil(quote)
        XCTAssertEqual(quote?.opener, "\"")
        XCTAssertEqual(quote?.closer, "\"")
        let bracket = MainWindowController.autoClosePair(for: "[")
        XCTAssertNotNil(bracket)
        XCTAssertEqual(bracket?.opener, "[")
        XCTAssertEqual(bracket?.closer, "]")
        let angle = MainWindowController.autoClosePair(for: "<", customPairs: ["<>"])
        XCTAssertNotNil(angle)
        XCTAssertEqual(angle?.opener, "<")
        XCTAssertEqual(angle?.closer, ">")
    }

    func testContextRules() {
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "(",
                                                            closer: ")",
                                                            previous: "(",
                                                            next: ")"))
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "(",
                                                           closer: ")",
                                                           previous: " ",
                                                           next: " "))
        // A closer already sitting next to the caret is not doubled.
        XCTAssertFalse(MainWindowController.shouldAutoClose(opener: "(",
                                                             closer: ")",
                                                             previous: " ",
                                                             next: ")"))
        // Brackets pair after a word character, e.g. print( and foo[ in real code.
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "(",
                                                            closer: ")",
                                                            previous: "n",
                                                            next: " "))
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "{",
                                                           closer: "}",
                                                           previous: "t",
                                                           next: nil))
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "[",
                                                           closer: "]",
                                                           previous: "=",
                                                           next: " "))
    }

    func testQuoteContextRules() {
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "\"",
                                                           closer: "\"",
                                                           previous: "(",
                                                           next: nil))
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "\"",
                                                           closer: "\"",
                                                           previous: "=",
                                                           next: nil))
        // Apostrophe inside a word stays literal so don't does not become don''t.
        XCTAssertFalse(MainWindowController.shouldAutoClose(opener: "'",
                                                             closer: "'",
                                                             previous: "n",
                                                             next: "t"))
        // Double quotes pair even after a word character, e.g. adding a value
        // inside an existing JSON line.
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "\"",
                                                           closer: "\"",
                                                           previous: "n",
                                                           next: nil))
    }

    func testAutoCloseBoundaries() {
        // Empty pair: a second opener nests a new pair inside the first.
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "(", closer: ")",
                                                           previous: "(", next: ")"))
        // Existing closer next: do not add another partner before it.
        XCTAssertFalse(MainWindowController.shouldAutoClose(opener: "[", closer: "]",
                                                            previous: "x", next: "]"))
        XCTAssertFalse(MainWindowController.shouldAutoClose(opener: "{", closer: "}",
                                                            previous: nil, next: "}"))
        // Document edges still pair.
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "(", closer: ")",
                                                           previous: nil, next: nil))
        // Custom quote-like pair uses the same apostrophe rule.
        XCTAssertFalse(MainWindowController.shouldAutoClose(opener: "'", closer: "'",
                                                             previous: "t", next: "s"))
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "'", closer: "'",
                                                           previous: " ", next: "t"))
    }

    func testHTMLTagSuffix() {
        XCTAssertEqual(MainWindowController.autoCloseTagSuffix(beforeCaret: "<div"),
                         "</div>")
        XCTAssertEqual(MainWindowController.autoCloseTagSuffix(beforeCaret: "<div class=\"x\""),
                         "</div>")
        XCTAssertEqual(MainWindowController.autoCloseTagSuffix(beforeCaret: "<Section"),
                         "</Section>")
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "<hr/"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "</div"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "<!DOCTYPE"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "<1div"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "< div"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "<div/>"))
    }
}
