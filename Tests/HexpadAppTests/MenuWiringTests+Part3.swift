import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MenuWiringTests {
    func testExternallyOpeningCommandsValidateFalseWithoutAFile() {
        let delegate = HexpadAppDelegate()
        XCTAssertNil(delegate.selectedFileURL())

        let finder = NSMenuItem(title: "Finder",
                                action: #selector(HexpadAppDelegate.openContainingFolderInFinder(_:)),
                                keyEquivalent: "")
        let terminal = NSMenuItem(title: "Terminal",
                                  action: #selector(HexpadAppDelegate.openContainingFolderInTerminal(_:)),
                                  keyEquivalent: "")
        XCTAssertFalse(delegate.validateMenuItem(finder))
        XCTAssertFalse(delegate.validateMenuItem(terminal))
    }

    /// Open in Default Viewer follows Notepad++ and disables itself when Launch
    /// Services resolves the file back to Hexpad. The policy takes both apps as
    /// arguments, so no NSWorkspace call happens here.
    func testOpenInDefaultViewerPredicateSkipsUntitledAndSelfHandler() {
        let selfApp = URL(fileURLWithPath: "/Applications/Hexpad.app")
        let otherApp = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        let file = URL(fileURLWithPath: "/tmp/hexpad-notes.txt")

        XCTAssertFalse(HexpadAppDelegate.canOpenInDefaultViewer(fileURL: nil,
                                                               defaultApplication: otherApp,
                                                               selfApplication: selfApp),
                       "untitled buffers have no file to hand to Launch Services")
        XCTAssertFalse(HexpadAppDelegate.canOpenInDefaultViewer(fileURL: nil,
                                                               defaultApplication: selfApp,
                                                               selfApplication: selfApp))

        XCTAssertTrue(HexpadAppDelegate.canOpenInDefaultViewer(fileURL: file,
                                                              defaultApplication: otherApp,
                                                              selfApplication: selfApp))

        XCTAssertFalse(HexpadAppDelegate.canOpenInDefaultViewer(fileURL: file,
                                                               defaultApplication: selfApp,
                                                               selfApplication: selfApp),
                       "re-opening the focused file in Hexpad is a no-op")

        // Trailing-slash and symlinked spellings of the same bundle still count.
        XCTAssertFalse(HexpadAppDelegate.canOpenInDefaultViewer(
            fileURL: file,
            defaultApplication: URL(fileURLWithPath: "/Applications/Hexpad.app/"),
            selfApplication: selfApp))

        XCTAssertTrue(HexpadAppDelegate.canOpenInDefaultViewer(fileURL: file,
                                                               defaultApplication: nil,
                                                               selfApplication: selfApp),
                      "an unknown handler stays enabled so the system can report it")
    }
}

// MARK: - View > Tab

/// V19j: Notepad++'s View > Tab navigation. Window keeps Cmd+1..9 for its
/// Tab 1..9 items, so the View leaves are menu-only and the numbered items here
/// must not carry a second copy of those chords.
extension MenuWiringTests {

    func viewTabMenu() throws -> NSMenu {
        let menu = HexpadAppDelegate().buildMainMenu()
        let viewMenu = try XCTUnwrap(menu.item(withTitle: "View")?.submenu)
        let tabItem = try XCTUnwrap(viewMenu.item(withTitle: "Tab"))
        return try XCTUnwrap(tabItem.submenu)
    }

    func testViewMenuTabSubmenuContainsNavigationAndReorderItems() throws {
        let tabMenu = try viewTabMenu()
        let titles = tabMenu.items.filter { !$0.isSeparatorItem }.map(\.title)

        XCTAssertEqual(titles, [
            "1st Tab", "2nd Tab", "3rd Tab", "4th Tab", "5th Tab",
            "6th Tab", "7th Tab", "8th Tab", "9th Tab",
            "First Tab", "Last Tab",
            "Move Tab to Start", "Move Tab to End",
            "Apply Color 1", "Apply Color 2", "Apply Color 3",
            "Apply Color 4", "Apply Color 5", "Remove Color"
        ])

        for (offset, number) in (1...9).enumerated() {
            let item = tabMenu.items[offset]
            XCTAssertEqual(item.tag, number)
            XCTAssertNil(item.target)
            XCTAssertEqual(item.action, #selector(MainWindowController.selectNthTabFromMenu(_:)))
            XCTAssertEqual(item.keyEquivalent, "",
                           "Cmd+\(number) already belongs to Window > Tab \(number)")
        }

        let numbered = tabMenu.items.prefix(9).map(\.tag)
        XCTAssertEqual(numbered, Array(1...9))

        let first = try XCTUnwrap(tabMenu.item(withTitle: "First Tab"))
        XCTAssertEqual(first.action, #selector(MainWindowController.selectFirstTab(_:)))
        XCTAssertNil(first.target)
        let last = try XCTUnwrap(tabMenu.item(withTitle: "Last Tab"))
        XCTAssertEqual(last.action, #selector(MainWindowController.selectLastTab(_:)))
        XCTAssertNil(last.target)

        let moveToStart = try XCTUnwrap(tabMenu.item(withTitle: "Move Tab to Start"))
        XCTAssertEqual(moveToStart.action, #selector(MainWindowController.moveTabToStart(_:)))
        XCTAssertNil(moveToStart.target)
        let moveToEnd = try XCTUnwrap(tabMenu.item(withTitle: "Move Tab to End"))
        XCTAssertEqual(moveToEnd.action, #selector(MainWindowController.moveTabToEnd(_:)))
        XCTAssertNil(moveToEnd.target)
    }

    func testSelectNthTabSelectsTheRightTab() throws {
        let (controller, _) = makeController()
        controller.addNewTab()
        controller.addNewTab()
        XCTAssertEqual(controller.tabStore.count, 3)
        let docs = controller.tabStore.documents

        controller.selectNthTab(0)
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[0])

        controller.selectNthTab(2)
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[2])

        controller.selectNthTab(1)
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[1])

        // Out of range is a no-op, not a crash or a clamp.
        controller.selectNthTab(9)
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[1])

        // The action path reads the 1-based tag, like Window > Tab 1..9.
        let item = NSMenuItem(title: "3rd Tab",
                              action: #selector(MainWindowController.selectNthTabFromMenu(_:)),
                              keyEquivalent: "")
        item.tag = 3
        controller.selectNthTabFromMenu(item)
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[2])
    }

    func testMoveTabToStartAndEndReorderTheFocusedStore() throws {
        let (controller, _) = makeController()
        controller.addNewTab()
        controller.addNewTab()
        let docs = controller.tabStore.documents

        controller.selectNthTab(2)
        controller.moveTabToStart(nil)
        XCTAssertEqual(controller.tabStore.documents.map(ObjectIdentifier.init),
                       [docs[2], docs[0], docs[1]].map(ObjectIdentifier.init))
        XCTAssertEqual(controller.tabStore.selectedIndex, 0,
                       "the moved tab stays selected at its new slot")
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[2])

        // Already first: enabled in the menu, but a no-op here.
        controller.moveTabToStart(nil)
        XCTAssertEqual(controller.tabStore.documents.map(ObjectIdentifier.init),
                       [docs[2], docs[0], docs[1]].map(ObjectIdentifier.init))

        controller.moveTabToEnd(nil)
        XCTAssertEqual(controller.tabStore.documents.map(ObjectIdentifier.init),
                       [docs[0], docs[1], docs[2]].map(ObjectIdentifier.init))
        XCTAssertEqual(controller.tabStore.selectedIndex, 2)
        XCTAssertTrue(controller.tabStore.selectedDocument === docs[2])

        controller.moveTabToEnd(nil)
        XCTAssertEqual(controller.tabStore.documents.map(ObjectIdentifier.init),
                       [docs[0], docs[1], docs[2]].map(ObjectIdentifier.init))
    }

    /// P-05: the menu reorder delegates to the bar's drag-reorder path, so it
    /// posts exactly one selection notice (the same contract the drag test
    /// pins) instead of running a parallel move/select/refresh sequence.
    func testMoveTabCommandPostsOneSelectionNoticeAndKeepsDocumentSelected() throws {
        let (controller, _) = makeController()
        controller.addNewTab()
        controller.addNewTab()
        controller.selectNthTab(2)
        let moved = try XCTUnwrap(controller.tabStore.selectedDocument)

        var notifications = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil, queue: nil
        ) { _ in notifications += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        controller.moveTabToStart(nil)

        XCTAssertEqual(notifications, 1, "one selection notice for the whole reorder")
        XCTAssertEqual(controller.tabStore.selectedIndex, 0)
        XCTAssertTrue(controller.tabStore.selectedDocument === moved)
    }

    func testViewTabMenuValidationTracksTabCount() throws {
        let (controller, _) = makeController()

        func item(_ action: Selector, tag: Int = 0) -> NSMenuItem {
            let created = NSMenuItem(title: "", action: action, keyEquivalent: "")
            created.tag = tag
            return created
        }
        let nth = { (tag: Int) in item(#selector(MainWindowController.selectNthTabFromMenu(_:)), tag: tag) }
        let first = item(#selector(MainWindowController.selectFirstTab(_:)))
        let last = item(#selector(MainWindowController.selectLastTab(_:)))
        let moveToStart = item(#selector(MainWindowController.moveTabToStart(_:)))
        let moveToEnd = item(#selector(MainWindowController.moveTabToEnd(_:)))

        XCTAssertTrue(controller.validateMenuItem(nth(1)))
        XCTAssertFalse(controller.validateMenuItem(nth(2)), "one tab has no second tab")
        XCTAssertFalse(controller.validateMenuItem(nth(9)))
        XCTAssertFalse(controller.validateMenuItem(first))
        XCTAssertFalse(controller.validateMenuItem(last))
        XCTAssertFalse(controller.validateMenuItem(moveToStart))
        XCTAssertFalse(controller.validateMenuItem(moveToEnd))

        controller.addNewTab()
        XCTAssertTrue(controller.validateMenuItem(nth(2)))
        XCTAssertFalse(controller.validateMenuItem(nth(3)))
        XCTAssertTrue(controller.validateMenuItem(first))
        XCTAssertTrue(controller.validateMenuItem(last))
        // Enabled even though the focused tab may already sit at either edge:
        // the items are applicable, the action is just a no-op.
        XCTAssertTrue(controller.validateMenuItem(moveToStart))
        XCTAssertTrue(controller.validateMenuItem(moveToEnd))
    }

    // MARK: - View > Hide Lines

    func testViewMenuHasHideAndUnhideLinesItems() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let viewMenu = try XCTUnwrap(menu.item(withTitle: "View")?.submenu)

        let hide = try XCTUnwrap(viewMenu.item(withTitle: "Hide Lines"))
        XCTAssertEqual(hide.action, #selector(MainWindowController.hideLines(_:)))
        XCTAssertNil(hide.target, "validation reaches the controller through the responder chain")

        let unhide = try XCTUnwrap(viewMenu.item(withTitle: "Unhide Lines"))
        XCTAssertEqual(unhide.action, #selector(MainWindowController.unhideLines(_:)))
        XCTAssertNil(unhide.target)

        // Both sit with the folding commands, after the fold-level group and
        // before the zoom block.
        let titles = viewMenu.items.map(\.title)
        let fold = try XCTUnwrap(titles.firstIndex(of: "Unfold Level"))
        XCTAssertEqual(Array(titles[(fold + 1)...(fold + 2)]), ["Hide Lines", "Unhide Lines"])
    }

    func testHideAndUnhideLinesThroughTheController() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        doc.replaceAllText(with: "a\nb\nc\nd\n")
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        func item(_ action: Selector, tag: Int = 0) -> NSMenuItem {
            let created = NSMenuItem(title: "", action: action, keyEquivalent: "")
            created.tag = tag
            return created
        }
        let hideItem = item(#selector(MainWindowController.hideLines(_:)))
        let unhideItem = item(#selector(MainWindowController.unhideLines(_:)))

        XCTAssertTrue(controller.validateMenuItem(hideItem))
        XCTAssertFalse(controller.validateMenuItem(unhideItem), "nothing is hidden yet")

        // Hide lines 2-3 (the selection covers "b\nc\n").
        textView.setSelectedRange(NSRange(location: 2, length: 4))
        controller.hideLines(nil)

        XCTAssertEqual(doc.editorState.hiddenLinesState.lineRanges, [2...3],
                       "hidden lines persist on the document for the session")
        XCTAssertTrue(controller.validateMenuItem(unhideItem))

        // The rows are excluded from layout: the gutter would render 1, 2, 3.
        // (The empty line after the trailing newline has no fragment of its own,
        // so it never appears in this list.)
        let rows = LineNumberGutter.rows(in: textView,
                                         characterRange: NSRange(location: 0, length: 8))
        XCTAssertEqual(rows.map(\.line), [1, 4],
                       "hidden lines disappear from layout; logical lines keep their identity")
        XCTAssertEqual(doc.editorState.hiddenLinesState.displayNumber(forLine: 4, lineCount: 5), 2,
                       "gutter numbering renumbers the rows after a hidden block")

        // A caret cannot rest inside hidden text: it clamps to the visible
        // line before the block.
        textView.setSelectedRange(NSRange(location: 3, length: 0))
        XCTAssertEqual(textView.selectedRange.location, 1)

        // Unhide is targeted at the hidden block next to the caret.
        controller.unhideLines(nil)
        XCTAssertTrue(doc.editorState.hiddenLinesState.isEmpty)
        XCTAssertFalse(controller.validateMenuItem(unhideItem))
        XCTAssertEqual(LineNumberGutter.rows(in: textView,
                                             characterRange: NSRange(location: 0, length: 8)).map(\.line),
                       [1, 2, 3, 4])
    }
}
