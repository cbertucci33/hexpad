import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension FindBarCoverageTests {
    func testInSelectionCapturesScopeWithoutShrinkingToTheBarSelection() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "alpha x alpha x alpha")
        try setQuery("alpha", on: bar)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3")
        let textView = try XCTUnwrap(controller.editorTextView)

        // The user (not the bar) broadens the selection to the first two hits.
        textView.setSelectedRange(NSRange(location: 0, length: 13))
        try button("Selection", in: bar).performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2",
                       "Selection restricts the search to the captured range")

        bar.findNext()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 of 2")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 8, length: 5))
        bar.findNext()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2", "navigation wraps inside the scope")

        bar.performFind()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2",
                       "the bar's own selection must not become the new scope")

        try button("Selection", in: bar).performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3",
                       "turning Selection off searches the whole buffer again")
    }

    func testWrapToggleStopsAtTheEndAndResumesAfterReenabling() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "hit hit hit")
        try setQuery("hit", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)
        bar.findNext()
        bar.findNext()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "3 of 3")
        let lastMatch = textView.selectedRange

        let wrap = try button("Wrap", in: bar)
        XCTAssertEqual(wrap.state, .on, "wrap starts on")
        wrap.performClick(nil)
        XCTAssertEqual(wrap.state, .off)
        bar.findNext()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "3 of 3",
                       "with wrap off the last match is the end of the road")
        XCTAssertEqual(textView.selectedRange, lastMatch)

        bar.findPrevious()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 of 3")
        wrap.performClick(nil)
        bar.findNext()
        bar.findNext()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3",
                       "wrap on: navigation returns to the first match")
    }

    // MARK: - 4. Replace paths

    /// fix1-era defect: single Replace used to use matches[currentMatchIndex]
    /// even when the user had clicked a different matching occurrence.
    func testSingleReplaceTargetsTheUsersMatchingSelection() throws {
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let bar = try openBar(controller, text: "one two one two")
        try setQuery("one", replacement: "X", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")

        textView.setSelectedRange(NSRange(location: 8, length: 3)) // the second "one"
        try button("Replace", in: bar).performClick(nil)

        XCTAssertEqual(doc.text, "one two X two", "the selected matching occurrence is replaced")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 1",
                       "the match list refreshes after the edit")
    }

    func testSingleReplaceFallsBackToCurrentMatchAtACaret() throws {
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let bar = try openBar(controller, text: "one two one two")
        try setQuery("one", replacement: "X", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)

        // A caret is not a match: the current match (index 0 after performFind)
        // is the fallback target.
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        try button("Replace", in: bar).performClick(nil)

        XCTAssertEqual(doc.text, "X two one two")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 1")
    }

    func testReplaceAllReplacesEveryMatchAndReportsTheCount() throws {
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let bar = try openBar(controller, text: "one two one two")
        try setQuery("one", replacement: "X", on: bar)
        let layoutManager = try XCTUnwrap(controller.editorTextView?.layoutManager)

        try button("Replace All", in: bar).performClick(nil)

        XCTAssertEqual(doc.text, "X two X two")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 replaced")
        XCTAssertNil(layoutManager.temporaryAttribute(.backgroundColor,
                                                      atCharacterIndex: 0,
                                                      effectiveRange: nil),
                     "no stale highlight survives a replace-all")
    }

    func testRegexReplaceAllHonoursCaptureGroupTemplates() throws {
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let bar = try openBar(controller, text: "a1 b22")
        try setQuery("([a-z])(\\d+)", replacement: "$2$1", on: bar)
        try button("Regex", in: bar).performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")

        try button("Replace All", in: bar).performClick(nil)

        XCTAssertEqual(doc.text, "1a 22b", "single and replace-all share the template path")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 replaced")
    }

    // MARK: - 5. Match navigation

    func testNextAndPrevButtonsWalkMatchesAndUpdateTheCounter() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "hit x hit x hit")
        try setQuery("hit", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)
        XCTAssertEqual(textView.selectedRange, NSRange(location: 0, length: 3))

        let next = try button("Next", in: bar)
        let previous = try button("Prev", in: bar)
        next.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 of 3")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 6, length: 3))
        next.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "3 of 3")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 12, length: 3))
        next.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3", "Next wraps")
        previous.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "3 of 3", "Prev wraps the other way")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 12, length: 3))
        previous.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 of 3")
    }

    // MARK: - 6. Delegate seam + document observer

    /// The field editor consumes Enter before keyDown reaches the bar, so the
    /// NSSearchFieldDelegate is the reliable hook for the typed-into case.
    func testSearchFieldDelegateEnterAdvancesAndCommitsHistory() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "hit hit")
        try setQuery("hit", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")

        let consumed = bar.control(bar.searchField, textView: textView,
                                   doCommandBy: #selector(NSResponder.insertNewline(_:)))

        XCTAssertTrue(consumed, "Enter belongs to the find bar, not the field editor")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 of 2")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 4, length: 3))
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: historyKey), ["hit"],
                       "the delegate commits the query before navigating")
    }

    func testEscapeThroughCancelOperationHidesAndClearsHighlights() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "hit hit")
        try setQuery("hit", on: bar)
        let layoutManager = try XCTUnwrap(controller.editorTextView?.layoutManager)
        XCTAssertNotNil(layoutManager.temporaryAttribute(.backgroundColor,
                                                         atCharacterIndex: 0,
                                                         effectiveRange: nil))

        bar.cancelOperation(nil)

        XCTAssertFalse(bar.isVisible)
        XCTAssertTrue(bar.isHidden)
        XCTAssertNil(layoutManager.temporaryAttribute(.backgroundColor,
                                                      atCharacterIndex: 0,
                                                      effectiveRange: nil))
    }

    /// The observer is synchronous on the main queue: a programmatic edit
    /// recomputes the count but must not yank the caret to a match (find uses
    /// select: false). Its `isFinding` guard keeps successive notices from
    /// re-entering the search while one is already running.
    func testDocumentChangeRefreshesCountWithoutMovingTheCaret() throws {
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let bar = try openBar(controller, text: "hit hit")
        try setQuery("hit", on: bar)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")
        let textView = try XCTUnwrap(controller.editorTextView)
        textView.setSelectedRange(NSRange(location: 4, length: 0))

        // Insert after the caret so the edit itself does not move it.
        doc.replaceCharacters(in: NSRange(location: 7, length: 0), with: " hit")

        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3",
                       "the observer recomputes live counts")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 4, length: 0),
                       "live recount must not steal the caret")
    }

    func testHiddenBarSkipsDocumentChangeWorkUntilShownAgain() throws {
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let bar = try openBar(controller, text: "hit hit")
        try setQuery("hit", on: bar)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")
        let textView = try XCTUnwrap(controller.editorTextView)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        bar.hide()

        doc.replaceCharacters(in: NSRange(location: 7, length: 0), with: " hit")

        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2",
                       "a hidden bar ignores document change notifications")
        XCTAssertEqual(textView.selectedRange.location, 0)

        bar.show()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3",
                       "reopening re-searches the current buffer")
    }

    /// The bar listens to two named notifications only. Observing forName: nil
    /// used to catch its own selection notices and recurse into performFind.
    /// With an off-match caret, any unwanted re-find would immediately select
    /// a match, so a burst of unrelated notices is observable here.
    func testUnrelatedNotificationsDoNotTriggerAReentrantFind() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "hit hit")
        try setQuery("hit", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)
        textView.setSelectedRange(NSRange(location: 3, length: 0)) // the space between hits

        for index in 0..<50 {
            NotificationCenter.default.post(name: NSNotification.Name("hexpad.unrelated.\(index)"),
                                            object: nil)
        }

        XCTAssertEqual(textView.selectedRange, NSRange(location: 3, length: 0),
                       "only the two named notifications may re-run find")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")
    }

    /// Find and Incremental Search must share one live-search threshold, and it
    /// must be 256 KB rather than the old 1 MB (a 300–900 KB buffer still spent
    /// ~10–50 ms scanning per typed character).
}
