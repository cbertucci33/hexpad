import XCTest
@testable import HexpadKit

extension BookmarkCommandTests {
    func testNextWithASingleBookmarkWrapsOntoItself() {
        let input = makeState("a\nb\nc", caret: 2, bookmarks: [2])
        let result = registry.execute("bookmark-next", on: input)

        XCTAssertEqual(result?.selection, NSRange(location: 2, length: 0))
    }

    func testNextWithoutBookmarksIsANoOp() {
        let input = makeState("a\nb\nc", caret: 4, bookmarks: [])
        let result = registry.execute("bookmark-next", on: input)

        XCTAssertEqual(result, input)
    }

    // MARK: - Previous

    func testPreviousMovesToThePreviousBookmarkedLineStart() {
        let input = makeState("a\nb\nc\nd\ne", caret: 6, bookmarks: [2, 4])
        let result = registry.execute("bookmark-prev", on: input)

        XCTAssertEqual(result?.selection, NSRange(location: 2, length: 0))
        XCTAssertEqual(result?.text, input.text)
        XCTAssertEqual(result?.bookmarkState, input.bookmarkState)
    }

    func testPreviousFromABookmarkedLineMovesBeforeIt() {
        let input = makeState("a\nb\nc\nd\ne", caret: 6, bookmarks: [2, 4])
        let result = registry.execute("bookmark-prev", on: input)

        XCTAssertEqual(result?.selection, NSRange(location: 2, length: 0))
    }

    func testPreviousWrapsFromTheFirstLineToTheLastBookmark() {
        let input = makeState("a\nb\nc\nd\ne", caret: 0, bookmarks: [2, 4])
        let result = registry.execute("bookmark-prev", on: input)

        XCTAssertEqual(result?.selection, NSRange(location: 6, length: 0))
    }

    func testPreviousWithASingleBookmarkWrapsOntoItself() {
        let input = makeState("a\nb\nc", caret: 0, bookmarks: [2])
        let result = registry.execute("bookmark-prev", on: input)

        XCTAssertEqual(result?.selection, NSRange(location: 2, length: 0))
    }

    func testPreviousWithoutBookmarksIsANoOp() {
        let input = makeState("a\nb\nc", caret: 4, bookmarks: [])
        let result = registry.execute("bookmark-prev", on: input)

        XCTAssertEqual(result, input)
    }

    // MARK: - Clear all

    func testClearAllEmptiesBookmarkStateAndLeavesTextAlone() {
        let input = makeState("a\nb\nc", caret: 2, bookmarks: [1, 3])
        let result = registry.execute("bookmark-clear-all", on: input)

        XCTAssertEqual(result?.bookmarkState.count, 0)
        XCTAssertEqual(result?.text, input.text)
        XCTAssertEqual(result?.selection, input.selection)
    }

    func testClearAllOnAnEmptyStateIsANoOp() {
        let input = makeState("a\nb", caret: 0, bookmarks: [])
        XCTAssertEqual(registry.execute("bookmark-clear-all", on: input), input)
    }

    // MARK: - Token style preservation

    func testBookmarkLineOperationsPreserveTokenStyles() {
        // Cut, remove, inverse and paste rebuild the document state from a
        // BookmarkLineOps.Result, which has no style field; each op must carry
        // the existing tokenStyleState forward so line edits never wipe styles.
        let styles = TokenStyleState(styles: [
            1: [NSRange(location: 0, length: 1)],
            2: [NSRange(location: 2, length: 1)],
            3: [NSRange(location: 4, length: 1)],
            4: [NSRange(location: 6, length: 1)],
            5: [NSRange(location: 8, length: 1)]
        ])
        let input = DocumentState(text: "a\nb\nc\nd\ne",
                                  selection: NSRange(location: 2, length: 0),
                                  bookmarkState: BookmarkState(bookmarks: [Bookmark(line: 2),
                                                                           Bookmark(line: 4)]),
                                  tokenStyleState: styles)

        XCTAssertEqual(registry.execute("bookmark-cut-lines", on: input)?.tokenStyleState, styles)
        XCTAssertEqual(registry.execute("bookmark-remove-lines", on: input)?.tokenStyleState, styles)
        XCTAssertEqual(registry.execute("bookmark-inverse", on: input)?.tokenStyleState, styles)

        let paste = registry.execute("bookmark-paste-replace-lines",
                                     on: input,
                                     clipboard: "x\ny")
        XCTAssertEqual(paste?.state.tokenStyleState, styles)
    }

    // MARK: - Backward compatibility

    func testLegacyTextSelectionPathStillRunsLineCommands() {
        // The original entry point must be untouched: no DocumentState, no
        // bookmarks, same LineOps result as before.
        let result = registry.execute("duplicate-line",
                                      text: "a\nb",
                                      selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(result?.text, "a\na\nb")
        XCTAssertEqual(result?.selection, NSRange(location: 2, length: 0))
    }

    func testLegacyPathBookmarkCommandsAreIdentityNoOps() {
        // Bookmarks cannot be inspected or changed without a bookmark state,
        // so the old path returns its input untouched.
        for identifier in registry.bookmarkCommands.map(\.identifier) {
            let result = registry.execute(identifier,
                                          text: "a\nb",
                                          selection: NSRange(location: 2, length: 0))
            XCTAssertEqual(result?.text, "a\nb", identifier)
            XCTAssertEqual(result?.selection, NSRange(location: 2, length: 0), identifier)
        }
    }

    func testDocumentPathRunsTextOnlyCommandsAndPreservesBookmarks() {
        let bookmarks = BookmarkState(bookmarks: [Bookmark(line: 2)])
        let input = DocumentState(text: "abc",
                                  selection: NSRange(location: 0, length: 3),
                                  bookmarkState: bookmarks)

        let result = registry.execute("uppercase", on: input)

        XCTAssertEqual(result?.text, "ABC")
        XCTAssertEqual(result?.selection, NSRange(location: 0, length: 3))
        XCTAssertEqual(result?.bookmarkState, bookmarks)
    }

    func testDocumentPathUnknownIdentifierReturnsNil() {
        let input = makeState("abc", caret: 0)
        XCTAssertNil(registry.execute("not-a-command", on: input))
    }

    func testCustomRegistryWithoutBookmarkCommandsStaysBookmarkFree() {
        let registry = CommandRegistry(commands: [
            EditorCommand(identifier: "noop", title: "No-op") { text, selection in
                (text, selection)
            }
        ])

        XCTAssertTrue(registry.bookmarkCommands.isEmpty)
        XCTAssertNil(registry.command(for: "bookmark-toggle"))
        let input = makeState("abc", caret: 0)
        XCTAssertEqual(registry.execute("noop", on: input), input)
    }
}
