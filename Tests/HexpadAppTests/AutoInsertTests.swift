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
        XCTAssertTrue(MainWindowController.shouldAutoClose(opener: "(",
                                                           closer: ")",
                                                           previous: " ",
                                                           next: ")"))
        XCTAssertFalse(MainWindowController.shouldAutoClose(opener: "(",
                                                             closer: ")",
                                                             previous: "n",
                                                             next: " "))
    }

    func testHTMLTagSuffix() {
        XCTAssertEqual(MainWindowController.autoCloseTagSuffix(beforeCaret: "<div"),
                         "</div>")
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "<hr/"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "</div"))
        XCTAssertNil(MainWindowController.autoCloseTagSuffix(beforeCaret: "<!DOCTYPE"))
    }
}
