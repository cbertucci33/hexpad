import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension BookmarkMarginTests {
    func testPerformCommandAppliesTextAndBookmarkStateChangesTogether() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        doc.replaceAllText(with: "alpha\nbeta")
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(controller.performCommand(identifier: "bookmark-toggle"))
        XCTAssertEqual(doc.bookmarkState.lines, [1])

        // A text-only command still runs through the same DocumentState path;
        // the bookmark must survive the edit and the text must change.
        textView.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(controller.performCommand(identifier: "uppercase"))
        XCTAssertEqual(doc.text, "ALPHA\nbeta")
        XCTAssertEqual(doc.bookmarkState.lines, [1])
    }

    // MARK: - Live remapping

    func testRemapIsSkippedWhileThereAreNoBookmarks() {
        let (editor, document) = makeEditor("one\ntwo\nthree")
        XCTAssertEqual(editor.bookmarkRemapCount, 0)

        document.replaceCharacters(in: NSRange(location: 0, length: 0),
                                   with: "zero\n")
        XCTAssertEqual(editor.bookmarkRemapCount, 0,
                       "an edit with no bookmarks must not run the line-math remap")
        XCTAssertTrue(editor.bookmarkLines.isEmpty)

        // The skip defers syncing the model's text, not correctness: a bookmark
        // added afterwards still validates against the edited document.
        XCTAssertTrue(editor.toggleBookmark(atLine: 4))
        XCTAssertEqual(editor.bookmarkLines, [4])

        document.replaceCharacters(in: NSRange(location: 0, length: 0),
                                   with: "first\n")
        XCTAssertEqual(editor.bookmarkRemapCount, 1,
                       "once a bookmark exists, edits remap it again")
        XCTAssertEqual(editor.bookmarkLines, [5])
        XCTAssertEqual(document.bookmarkState.lines, [5])
    }

    func testInsertingTextAboveABookmarkedLineRemapsIt() {
        let (editor, document) = makeEditor("one\ntwo\nthree")
        XCTAssertTrue(editor.toggleBookmark(atLine: 3))
        XCTAssertEqual(editor.bookmarkLines, [3])

        // Edit the shared buffer, not the editor's model: the container's
        // NSTextStorage observer must remap the live bookmark.
        document.replaceCharacters(in: NSRange(location: 0, length: 0),
                                   with: "zero\n")

        XCTAssertEqual(document.text, "zero\none\ntwo\nthree")
        XCTAssertEqual(editor.bookmarkLines, [4],
                       "the bookmark follows 'three' down one line")
        XCTAssertEqual(document.bookmarkState.lines, [4],
                       "the remapped state is persisted back to the document")
        XCTAssertTrue(editor.ruler.isBookmarked(line: 4))
        XCTAssertFalse(editor.ruler.isBookmarked(line: 3))
    }

    func testMultiCaretEditPreservesABookmarkBetweenTheCarets() {
        let (editor, document) = makeEditor("one\ntwo\nthree")
        XCTAssertTrue(editor.toggleBookmark(atLine: 2))
        document.undoManager.removeAllActions()

        // Two distant carets: the start of line 1 and the start of line 3.
        editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.placeAdditionalCaret(atCharacterIndex: 8)
        XCTAssertEqual(editor.multiCaretState.count, 2)

        editor.applyMultiCaretInsertion("X")

        XCTAssertEqual(document.text, "Xone\ntwo\nXthree")
        XCTAssertEqual(editor.bookmarkLines, [2],
                       "the bookmark between the carets must keep its line")
        XCTAssertEqual(document.bookmarkState.lines, [2],
                       "the surviving bookmark is still persisted")

        // The whole multi-caret action is one undo step, and the bookmark
        // follows the restored text.
        document.undoManager.undo()
        XCTAssertEqual(document.text, "one\ntwo\nthree")
        XCTAssertEqual(editor.bookmarkLines, [2])
    }

    // MARK: - Text menu wiring

    func testTextMenuHasBookmarkItemsWithKeyEquivalents() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let textMenu = try XCTUnwrap(menu.item(withTitle: "Text")?.submenu)

        let bookmarkItems = textMenu.items.filter {
            $0.action == #selector(MainWindowController.performBookmarkCommand(withIdentifier:))
        }
        let expected = CommandRegistry.default.bookmarkCommands
        XCTAssertEqual(bookmarkItems.map(\.title), expected.map(\.title))
        XCTAssertEqual(bookmarkItems.map { $0.representedObject as? String },
                       expected.map(\.identifier))

        for item in bookmarkItems {
            XCTAssertNil(item.target, "bookmark commands resolve through the responder chain")
        }

        func item(_ identifier: String) -> NSMenuItem? {
            bookmarkItems.first { ($0.representedObject as? String) == identifier }
        }

        let toggle = try XCTUnwrap(item("bookmark-toggle"))
        XCTAssertEqual(toggle.keyEquivalent, EditorCommandBinding.f2Key)
        XCTAssertEqual(toggle.keyEquivalentModifierMask, [.command])

        let next = try XCTUnwrap(item("bookmark-next"))
        XCTAssertEqual(next.keyEquivalent, EditorCommandBinding.f2Key)
        XCTAssertEqual(next.keyEquivalentModifierMask, [])

        let previous = try XCTUnwrap(item("bookmark-prev"))
        XCTAssertEqual(previous.keyEquivalent, EditorCommandBinding.f2Key)
        XCTAssertEqual(previous.keyEquivalentModifierMask, [.shift])

        let clearAll = try XCTUnwrap(item("bookmark-clear-all"))
        XCTAssertEqual(clearAll.keyEquivalent, "",
                       "clear-all ships without a default chord")
    }

    // MARK: - Search > Bookmark wiring

    func testSearchMenuContainsTheWholeBookmarkGroup() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let searchMenu = try XCTUnwrap(menu.item(withTitle: "Search")?.submenu)
        let bookmarkItem = try XCTUnwrap(searchMenu.item(withTitle: "Bookmark"))
        let bookmarkMenu = try XCTUnwrap(bookmarkItem.submenu)

        let items = bookmarkMenu.items.filter { !$0.isSeparatorItem }
        let expected = CommandRegistry.default.bookmarkCommands
        XCTAssertEqual(items.map(\.title), expected.map(\.title))
        XCTAssertEqual(items.map { $0.representedObject as? String },
                       expected.map(\.identifier))

        for item in items {
            XCTAssertNil(item.target, "bookmark commands resolve through the responder chain")
            XCTAssertEqual(item.action,
                           #selector(MainWindowController.performBookmarkCommand(withIdentifier:)))
        }
    }

    func testBookmarkedLineCommandsValidateAgainstBookmarksAndDocument() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        func item(_ identifier: String) -> NSMenuItem {
            let item = NSMenuItem(title: identifier,
                                  action: #selector(MainWindowController.performBookmarkCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.representedObject = identifier
            return item
        }

        doc.replaceAllText(with: "one\ntwo\nthree")
        doc.bookmarkState = BookmarkState()

        // No bookmarks: only Inverse is available, because the document has
        // lines to bookmark.
        XCTAssertFalse(controller.validateMenuItem(item("bookmark-cut-lines")))
        XCTAssertFalse(controller.validateMenuItem(item("bookmark-copy-lines")))
        XCTAssertFalse(controller.validateMenuItem(item("bookmark-paste-replace-lines")))
        XCTAssertFalse(controller.validateMenuItem(item("bookmark-remove-lines")))
        XCTAssertTrue(controller.validateMenuItem(item("bookmark-inverse")))

        doc.bookmarkState = BookmarkState(bookmarks: [Bookmark(line: 2)])
        XCTAssertTrue(controller.validateMenuItem(item("bookmark-cut-lines")))
        XCTAssertTrue(controller.validateMenuItem(item("bookmark-copy-lines")))
        XCTAssertTrue(controller.validateMenuItem(item("bookmark-paste-replace-lines")))
        XCTAssertTrue(controller.validateMenuItem(item("bookmark-remove-lines")))
        XCTAssertTrue(controller.validateMenuItem(item("bookmark-inverse")))

        // Inverse needs a non-empty document; the bookmark commands still need
        // bookmarks (which an empty document cannot have).
        doc.replaceAllText(with: "")
        doc.bookmarkState = BookmarkState()
        XCTAssertFalse(controller.validateMenuItem(item("bookmark-inverse")))
    }
}
