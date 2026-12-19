import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// U2: AppKit-level coverage for the main FindBar (not IncrementalSearchBar).
///
/// Existing suites pin layout, match-case/extended mode, Find All, Select and
/// Find and the volatile search commands. This file fills the gaps in the
/// bar's own state machine: visibility, query history, option flags, replace
/// paths, match navigation, the search-field delegate and the document-change
/// observer. Every assertion reads observable state (flags, labels, the
/// editor's selection, temporary attributes or posted notifications) rather
/// than reaching into the bar's private storage.
final class FindBarCoverageTests: XCTestCase {

    let historyKey = "HexpadFindSearchHistory"
    let matchCaseKey = FindBar.matchCaseDefaultsKey
    var keybindingDirectory: URL!
    var savedHistory: Any?
    var savedMatchCase: Any?

    override func setUpWithError() throws {
        try super.setUpWithError()
        let defaults = UserDefaults.standard
        // A developer's real history or match-case preference would change the
        // seeded query / counts below. Save and restore the values verbatim.
        savedHistory = defaults.object(forKey: historyKey)
        savedMatchCase = defaults.object(forKey: matchCaseKey)
        defaults.removeObject(forKey: historyKey)
        defaults.removeObject(forKey: matchCaseKey)

        keybindingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-findbar-coverage-\(UUID().uuidString)")
        KeybindingStore.overrideDirectory = keybindingDirectory
    }

    override func tearDownWithError() throws {
        let defaults = UserDefaults.standard
        if let savedHistory {
            defaults.set(savedHistory, forKey: historyKey)
        } else {
            defaults.removeObject(forKey: historyKey)
        }
        if let savedMatchCase {
            defaults.set(savedMatchCase, forKey: matchCaseKey)
        } else {
            defaults.removeObject(forKey: matchCaseKey)
        }
        KeybindingStore.overrideDirectory = nil
        if let keybindingDirectory {
            try? FileManager.default.removeItem(at: keybindingDirectory)
        }
        try super.tearDownWithError()
    }

    @discardableResult
    func makeController() -> MainWindowController {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view // loadView + viewDidLoad creates the first tab and find bar
        return controller
    }

    func openBar(_ controller: MainWindowController, text: String) throws -> FindBar {
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: text)
        let bar = try XCTUnwrap(controller.findBar)
        if !bar.isVisible {
            controller.toggleFindBar()
        }
        return bar
    }

    func button(_ title: String, in bar: FindBar,
                file: StaticString = #filePath, line: UInt = #line) throws -> NSButton {
        try XCTUnwrap(bar.subviews.compactMap { $0 as? NSButton }.first { $0.title == title },
                      file: file, line: line)
    }

    func replaceField(in bar: FindBar) throws -> NSSearchField {
        try XCTUnwrap(bar.subviews.compactMap { $0 as? NSSearchField }
            .first { $0.placeholderString == "Replace..." })
    }

    func setQuery(_ query: String, replacement: String? = nil, on bar: FindBar) throws {
        bar.searchField.stringValue = query
        if let replacement {
            let field = try replaceField(in: bar)
            field.stringValue = replacement
        }
        bar.performFind()
    }

    // MARK: - 1. Show / hide state machine

    func testShowUnhidesBarAndSeedsTheLastQuery() throws {
        UserDefaults.standard.set(["needle", "older"], forKey: historyKey)
        let controller = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: "needle here")
        let bar = try XCTUnwrap(controller.findBar)
        XCTAssertFalse(bar.isVisible)
        XCTAssertTrue(bar.isHidden)

        controller.toggleFindBar()

        XCTAssertTrue(bar.isVisible)
        XCTAssertFalse(bar.isHidden)
        XCTAssertEqual(bar.searchField.stringValue, "needle", "reopening seeds the newest query")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 1",
                       "the seeded query is searched immediately")
    }

    func testHideCommitsHistoryClearsHighlightsAndPostsFindBarClosed() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "needle needle")
        try setQuery("needle", on: bar)
        let textView = try XCTUnwrap(controller.editorTextView)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        XCTAssertNotNil(layoutManager.temporaryAttribute(.backgroundColor,
                                                         atCharacterIndex: 0,
                                                         effectiveRange: nil),
                        "an open bar paints the matches")

        var closes = 0
        let token = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("FindBarClosed"), object: nil, queue: nil
        ) { _ in closes += 1 }
        defer { NotificationCenter.default.removeObserver(token) }

        bar.hide()

        XCTAssertFalse(bar.isVisible)
        XCTAssertTrue(bar.isHidden)
        XCTAssertEqual(closes, 1, "closing posts exactly one FindBarClosed")
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: historyKey), ["needle"])
        XCTAssertNil(layoutManager.temporaryAttribute(.backgroundColor,
                                                      atCharacterIndex: 0,
                                                      effectiveRange: nil),
                     "closing drops the temporary match highlights")
    }

    /// The historical Cmd+F defect: the custom flag and AppKit's isHidden
    /// diverged after the first close because the view was removed and never
    /// re-added. The bar now stays in the hierarchy and only flips two flags.
    func testVisibilityFlagNeverDivergesAcrossRepeatedToggles() throws {
        let controller = makeController()
        let bar = try XCTUnwrap(controller.findBar)
        for _ in 0..<6 {
            controller.toggleFindBar()
            XCTAssertEqual(bar.isVisible, !bar.isHidden,
                           "the custom flag and AppKit state must never disagree")
            XCTAssertNotNil(bar.superview, "the bar is never removed from the hierarchy")
        }
        XCTAssertFalse(bar.isVisible, "an even number of toggles closes the bar")
    }

    // MARK: - 2. Query history

    func testHistoryIsNewestFirstDeduplicatedAndCapped() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "x")

        for index in 0..<12 {
            bar.searchField.stringValue = "q\(index)"
            bar.hide()
        }
        let history = try XCTUnwrap(UserDefaults.standard.stringArray(forKey: historyKey))
        XCTAssertEqual(history, (2...11).reversed().map { "q\($0)" },
                       "newest first, oldest dropped at the 10-entry cap")

        // Reopening with "q11" in the field and closing again must not duplicate it.
        bar.show()
        XCTAssertEqual(bar.searchField.stringValue, "q11")
        bar.hide()
        let after = try XCTUnwrap(UserDefaults.standard.stringArray(forKey: historyKey))
        XCTAssertEqual(after.count, 10, "the cap survives a repeat commit")
        XCTAssertEqual(after.filter { $0 == "q11" }.count, 1, "a repeat query dedupes")
    }

    func testHistoryUpDownNavigationInTheSearchField() throws {
        UserDefaults.standard.set(["newest", "middle", "oldest"], forKey: historyKey)
        let controller = makeController()
        let bar = try openBar(controller, text: "nothing")
        let textView = try XCTUnwrap(controller.editorTextView)
        XCTAssertEqual(bar.searchField.stringValue, "newest", "show seeds the newest entry")

        // Deleting the seeded text leaves the field empty: the delegate's
        // Up/Down hook then walks the recent queries.
        bar.searchField.stringValue = ""
        let moveUpSelector = #selector(NSResponder.moveUp(_:))
        let down = #selector(NSResponder.moveDown(_:))
        func arrow(_ selector: Selector) {
            _ = bar.control(bar.searchField, textView: textView, doCommandBy: selector)
        }

        arrow(moveUpSelector)
        XCTAssertEqual(bar.searchField.stringValue, "newest")
        arrow(moveUpSelector)
        XCTAssertEqual(bar.searchField.stringValue, "middle")
        arrow(moveUpSelector)
        XCTAssertEqual(bar.searchField.stringValue, "oldest")
        arrow(moveUpSelector)
        XCTAssertEqual(bar.searchField.stringValue, "oldest", "Up stops at the oldest entry")
        arrow(down)
        XCTAssertEqual(bar.searchField.stringValue, "middle")
        arrow(down)
        XCTAssertEqual(bar.searchField.stringValue, "newest")
        arrow(down)
        XCTAssertEqual(bar.searchField.stringValue, "", "Down past the newest clears the field")
    }

    // MARK: - 3. Option flags reaching performFind

    func testRegexModeToggleSwitchesMatchesThenRestoresLiteral() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "cat cot cut")
        try setQuery("c.t", on: bar)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "No matches",
                       "literal mode treats the dot as a dot")

        let regex = try button("Regex", in: bar)
        let literal = try button("Literal", in: bar)
        regex.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3",
                       "regex mode reaches SearchEngine through performFind")
        XCTAssertEqual(regex.state, .on)
        XCTAssertEqual(literal.state, .off, "the mode buttons are a radio group")

        literal.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "No matches",
                       "returning to literal clears the regex option")
        XCTAssertEqual(regex.state, .off)
    }

    func testWholeWordToggleNarrowsAndRestoresMatches() throws {
        let controller = makeController()
        let bar = try openBar(controller, text: "cat catalog cat")
        try setQuery("cat", on: bar)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3")

        let wholeWord = try button("Whole Word", in: bar)
        wholeWord.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2",
                       "whole word skips the occurrence inside catalog")
        wholeWord.performClick(nil)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3",
                       "turning it off releases the option")
    }

    /// The captured scope must survive the bar selecting matches inside it;
    /// otherwise the second find would search only the first match's range.
}
