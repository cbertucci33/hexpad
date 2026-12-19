import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension FindAllTests {
    func testNextResultWalksGroupsAndWraps() throws {
        let fixture = try makeResultsWithTwoFiles()
        let controller = fixture.controller
        let results = fixture.results
        let first = fixture.first
        let second = fixture.second
        XCTAssertEqual(results.navigableResultCount, 3)
        XCTAssertEqual(results.currentResultIndex, -1)

        // First F4: first match of the first file. The group header sits on
        // table row 0, so the selected row must be 1.
        results.nextResult()
        XCTAssertEqual(results.currentResultIndex, 0)
        XCTAssertEqual(results.selectedResultsRow, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === first)
        XCTAssertEqual(controller.editorTextView?.selectedRange,
                       (first.text as NSString).range(of: "one"))
        XCTAssertEqual(results.statusText, "Result 1 of 3")

        // Second match in the same file.
        let nsText = first.text as NSString
        let secondHit = nsText.range(of: "one",
                                     options: [],
                                     range: NSRange(location: 4,
                                                    length: nsText.length - 4))
        results.nextResult()
        XCTAssertEqual(results.currentResultIndex, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === first)
        XCTAssertEqual(controller.editorTextView?.selectedRange, secondHit)
        XCTAssertEqual(results.statusText, "Result 2 of 3")

        // Crosses into the second file's group.
        results.nextResult()
        XCTAssertEqual(results.currentResultIndex, 2)
        XCTAssertEqual(results.selectedResultsRow, 4)
        XCTAssertTrue(controller.tabStore.selectedDocument === second)
        XCTAssertEqual(controller.editorTextView?.selectedRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(results.statusText, "Result 3 of 3")

        // Wrap at the end back to the first result.
        results.nextResult()
        XCTAssertEqual(results.currentResultIndex, 0)
        XCTAssertEqual(results.selectedResultsRow, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === first)
        XCTAssertEqual(results.statusText, "Result 1 of 3")
    }

    func testPreviousResultWrapsBackwardsAcrossFiles() throws {
        let fixture = try makeResultsWithTwoFiles()
        let controller = fixture.controller
        let results = fixture.results
        let first = fixture.first
        let second = fixture.second

        // No cursor yet: previous starts at the last result, not the first.
        results.previousResult()
        XCTAssertEqual(results.currentResultIndex, 2)
        XCTAssertTrue(controller.tabStore.selectedDocument === second)
        XCTAssertEqual(results.statusText, "Result 3 of 3")

        results.previousResult()
        XCTAssertEqual(results.currentResultIndex, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === first)
        XCTAssertEqual(results.statusText, "Result 2 of 3")

        results.previousResult()
        XCTAssertEqual(results.currentResultIndex, 0)
        XCTAssertEqual(results.statusText, "Result 1 of 3")

        // Wrap at the start back to the last result.
        results.previousResult()
        XCTAssertEqual(results.currentResultIndex, 2)
        XCTAssertTrue(controller.tabStore.selectedDocument === second)
        XCTAssertEqual(results.selectedResultsRow, 4)
        XCTAssertEqual(results.statusText, "Result 3 of 3")
    }

    func testFindAllRebuildsNavigationCursor() throws {
        let fixture = try makeResultsWithTwoFiles()
        let results = fixture.results
        results.nextResult()
        XCTAssertEqual(results.currentResultIndex, 0)

        // A fresh search must not leave a stale index pointing into the old
        // row list.
        results.showDocumentResults(groups: results.documentGroups, searchDescription: "\"one\"")
        XCTAssertEqual(results.currentResultIndex, -1)
        XCTAssertEqual(results.selectedResultsRow, -1)
    }

    func testResultNavigationNoOpsWhenResultsWindowIsAbsent() throws {
        let (controller, _) = makeController()
        controller.nextSearchResult(nil)
        controller.previousSearchResult(nil)
        XCTAssertNil(controller.searchResultsController,
                     "navigation must not create the results window")
    }

    func testResultPassthroughForwardsWhileResultsWindowIsVisible() throws {
        let fixture = try makeResultsWithTwoFiles()
        let controller = fixture.controller
        let results = fixture.results
        let second = fixture.second
        XCTAssertTrue(results.window?.isVisible == true)

        controller.nextSearchResult(nil)
        XCTAssertEqual(results.currentResultIndex, 0)

        controller.nextSearchResult(nil)
        controller.nextSearchResult(nil)
        XCTAssertEqual(results.currentResultIndex, 2)
        XCTAssertTrue(controller.tabStore.selectedDocument === second)

        controller.previousSearchResult(nil)
        XCTAssertEqual(results.currentResultIndex, 1)
    }

    func testSearchMenuHasResultNavigationItems() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let searchMenu = try XCTUnwrap(menu.item(withTitle: "Search")?.submenu)

        let next = try XCTUnwrap(searchMenu.items.first {
            $0.action == #selector(MainWindowController.nextSearchResult(_:))
        })
        XCTAssertEqual(next.title, "Next Result")
        XCTAssertEqual(next.keyEquivalent, "\u{F707}", "F4, per the Run menu's function-key convention")
        XCTAssertEqual(next.keyEquivalentModifierMask, [])
        XCTAssertNil(next.target, "nil target routes to the focused window's controller")

        let previous = try XCTUnwrap(searchMenu.items.first {
            $0.action == #selector(MainWindowController.previousSearchResult(_:))
        })
        XCTAssertEqual(previous.title, "Previous Result")
        XCTAssertEqual(previous.keyEquivalent, "\u{F707}")
        XCTAssertEqual(previous.keyEquivalentModifierMask, [.shift])
        XCTAssertNil(previous.target)
    }

    func testResultNavigationValidationTracksResultsWindowVisibility() throws {
        let (controller, _) = makeController()
        let item = NSMenuItem(title: "Next Result",
                              action: #selector(MainWindowController.nextSearchResult(_:)),
                              keyEquivalent: "")
        XCTAssertFalse(controller.validateMenuItem(item))

        try XCTUnwrap(controller.tabStore.selectedDocument).text = "text"
        _ = try setQuery("text", on: controller)
        controller.findAllInCurrentDocument(nil)
        let results = try XCTUnwrap(controller.searchResultsController)
        results.showWindow(nil)
        XCTAssertTrue(controller.validateMenuItem(item))
    }
}

// MARK: - S18c-1: Select and Find / Find (Volatile)

extension FindAllTests {

    func button(named title: String, in bar: FindBar) throws -> NSButton {
        try XCTUnwrap(bar.subviews.compactMap { $0 as? NSButton }
            .first { $0.title == title })
    }

    func select(_ range: NSRange, on controller: MainWindowController) throws -> NSTextView {
        let textView = try XCTUnwrap(controller.editorTextView)
        textView.setSelectedRange(range)
        return textView
    }

    // MARK: Menu wiring

    func testSearchMenuHasSelectAndFindAndVolatileItemsInNotepadOrder() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let searchMenu = try XCTUnwrap(menu.item(withTitle: "Search")?.submenu)
        let titles = searchMenu.items.map(\.title)

        let previousFind = try XCTUnwrap(titles.firstIndex(of: "Find Previous"))
        XCTAssertEqual(Array(titles[(previousFind + 1)...(previousFind + 4)]),
                       ["Select and Find Next",
                        "Select and Find Previous",
                        "Find (Volatile) Next",
                        "Find (Volatile) Previous"],
                       "N++ order, right after the field-driven Find Next/Previous")

        let expected: [(String, Selector)] = [
            ("Select and Find Next", #selector(MainWindowController.selectAndFindNext(_:))),
            ("Select and Find Previous", #selector(MainWindowController.selectAndFindPrevious(_:))),
            ("Find (Volatile) Next", #selector(MainWindowController.findVolatileNext(_:))),
            ("Find (Volatile) Previous", #selector(MainWindowController.findVolatilePrevious(_:)))
        ]
        for (title, action) in expected {
            let item = try XCTUnwrap(searchMenu.items.first { $0.title == title })
            XCTAssertEqual(item.action, action)
            XCTAssertNil(item.target, "nil target routes to the focused window's controller")
            XCTAssertEqual(item.keyEquivalent, "", "N++ assigns no chord to these four")
        }
    }

    // MARK: Select and Find (stateful)

    func testSelectAndFindNextSeedsFindStateAndJumpsToFollowingMatch() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "foo bar foo baz foo"
        let textView = try select(NSRange(location: 0, length: 3), on: controller)

        controller.selectAndFindNext(nil)

        let bar = try XCTUnwrap(controller.findBar)
        XCTAssertEqual(bar.searchField.stringValue, "foo", "the selection becomes the query")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 8, length: 3),
                       "next must skip the occurrence it was invoked from")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "2 of 3")
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "HexpadFindSearchHistory")?.first,
                       "foo", "Select and Find commits the query to history")
    }

    func testSelectAndFindPreviousJumpsBackwards() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "foo bar foo baz foo"
        let textView = try select(NSRange(location: 8, length: 3), on: controller)

        controller.selectAndFindPrevious(nil)

        XCTAssertEqual(textView.selectedRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(controller.findBar?.matchCountLabel.stringValue, "1 of 3")
    }

    func testSelectAndFindUsesWordAtCaretWhenSelectionIsEmpty() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "alpha beta alpha"
        let textView = try select(NSRange(location: 2, length: 0), on: controller)

        controller.selectAndFindNext(nil)

        XCTAssertEqual(controller.findBar?.searchField.stringValue, "alpha")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 11, length: 5))
    }

    func testSelectAndFindWrapsWhenTheBarWraps() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "foo bar foo"
        let textView = try select(NSRange(location: 8, length: 3), on: controller)

        controller.selectAndFindNext(nil)

        XCTAssertEqual(textView.selectedRange, NSRange(location: 0, length: 3),
                       "Wrap is on by default in the bar")
    }

    func testSelectAndFindNoOpsWhenCaretIsOffAWord() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "alpha  beta"
        // Caret on the second of two spaces: not directly after a word.
        let textView = try select(NSRange(location: 6, length: 0), on: controller)
        let bar = try XCTUnwrap(controller.findBar)

        controller.selectAndFindNext(nil)
        controller.selectAndFindPrevious(nil)

        XCTAssertEqual(textView.selectedRange, NSRange(location: 6, length: 0))
        XCTAssertEqual(bar.searchField.stringValue, "", "nothing was seeded")
        XCTAssertNil(UserDefaults.standard.stringArray(forKey: "HexpadFindSearchHistory"))
    }
}
