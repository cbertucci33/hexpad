import XCTest
@testable import HexpadKit

final class BookmarkModelTests: XCTestCase {

    // MARK: - Fixtures

    /// Five logical lines, all non-empty, so every line has a distinct start.
    let fixture = "one\ntwo\nthree\nfour\nfive"

    /// Nine logical lines, for navigation tests that need bookmarks past the
    /// five-line fixture.
    let longFixture = (1...9).map { "line\($0)" }.joined(separator: "\n")

    func makeModel(_ text: String? = nil, bookmarked lines: [Int] = []) -> BookmarkModel {
        var state = BookmarkState()
        for line in lines {
            state.add(line: line)
        }
        return BookmarkModel(text: text ?? fixture, bookmarkState: state)
    }

    /// UTF-16 span of `line`, including its terminator.
    func lineSpan(_ line: Int, in text: String) -> NSRange {
        let start = GutterGeometry.firstCharIndex(of: line, in: text)
        let end = line < GutterGeometry.lineCount(in: text)
            ? GutterGeometry.firstCharIndex(of: line + 1, in: text)
            : text.utf16.count
        return NSRange(location: start, length: end - start)
    }

    // MARK: - Add / remove / toggle / clear

    func testAddBookmarksLineAndRejectsDuplicates() {
        var model = makeModel()

        XCTAssertTrue(model.add(line: 3))
        XCTAssertTrue(model.isBookmarked(line: 3))
        XCTAssertEqual(model.bookmarks, [Bookmark(line: 3)])
        XCTAssertFalse(model.add(line: 3), "line is already bookmarked")
        XCTAssertEqual(model.count, 1)
    }

    func testAddRejectsLinesOutsideTheDocument() {
        var model = makeModel()

        XCTAssertFalse(model.add(line: 0))
        XCTAssertFalse(model.add(line: -4))
        XCTAssertFalse(model.add(line: 6))
        XCTAssertFalse(model.add(line: 99))
        XCTAssertTrue(model.isEmpty)
    }

    func testRemoveReportsWhetherLineWasBookmarked() {
        var model = makeModel(bookmarked: [2, 4])

        XCTAssertTrue(model.remove(line: 2))
        XCTAssertFalse(model.remove(line: 2), "already removed")
        XCTAssertEqual(model.bookmarks.map(\.line), [4])
    }

    func testToggleAddsThenRemoves() {
        var model = makeModel()

        XCTAssertTrue(model.toggle(line: 2))
        XCTAssertTrue(model.isBookmarked(line: 2))
        XCTAssertFalse(model.toggle(line: 2))
        XCTAssertFalse(model.isBookmarked(line: 2))
        XCTAssertTrue(model.isEmpty)
    }

    func testToggleRejectsLinesOutsideTheDocument() {
        var model = makeModel()

        XCTAssertFalse(model.toggle(line: 0))
        XCTAssertFalse(model.toggle(line: 6))
        XCTAssertTrue(model.isEmpty)
    }

    func testClearRemovesEveryBookmark() {
        var model = makeModel(bookmarked: [1, 3, 5])

        model.clear()

        XCTAssertTrue(model.isEmpty)
        XCTAssertEqual(model.count, 0)
        XCTAssertEqual(model.bookmarks, [])
    }

    func testNotesMoveWithTheirBookmark() {
        var model = makeModel()
        XCTAssertTrue(model.add(line: 3, note: "review this"))
        XCTAssertEqual(model.note(forLine: 3), "review this")

        XCTAssertTrue(model.setNote("done", forLine: 3))
        XCTAssertEqual(model.note(forLine: 3), "done")

        XCTAssertFalse(model.setNote("missing", forLine: 4))
        XCTAssertEqual(model.bookmarks, [Bookmark(line: 3, note: "done")])
    }

    // MARK: - Ordering

    func testBookmarksAreAlwaysSortedByLine() {
        var model = makeModel()

        model.add(line: 5)
        model.add(line: 1)
        model.add(line: 3)
        model.add(line: 2)

        XCTAssertEqual(model.bookmarks.map(\.line), [1, 2, 3, 5])
        XCTAssertEqual(model.bookmarkState.lines, [1, 2, 3, 5])
    }

    // MARK: - Next / previous navigation

    func testNextWrapsFromMiddleAndEnd() {
        let model = makeModel(longFixture, bookmarked: [2, 5, 9])

        XCTAssertEqual(model.next(afterLine: 1)?.line, 2)
        XCTAssertEqual(model.next(afterLine: 2)?.line, 5, "strictly after the caret line")
        XCTAssertEqual(model.next(afterLine: 6)?.line, 9)
        XCTAssertEqual(model.next(afterLine: 9)?.line, 2, "wraps to the first bookmark")
        XCTAssertEqual(model.next(afterLine: 100)?.line, 2, "past the end wraps")
    }

    func testPreviousWrapsFromMiddleAndStart() {
        let model = makeModel(longFixture, bookmarked: [2, 5, 9])

        XCTAssertEqual(model.previous(beforeLine: 10)?.line, 9)
        XCTAssertEqual(model.previous(beforeLine: 5)?.line, 2, "strictly before the caret line")
        XCTAssertEqual(model.previous(beforeLine: 3)?.line, 2)
        XCTAssertEqual(model.previous(beforeLine: 2)?.line, 9, "wraps to the last bookmark")
        XCTAssertEqual(model.previous(beforeLine: 0)?.line, 9, "before the start wraps")
    }

    func testNavigationWithNoBookmarksReturnsNil() {
        let model = makeModel()

        XCTAssertNil(model.next(afterLine: 1))
        XCTAssertNil(model.previous(beforeLine: 1))
    }

    func testNavigationWithOneBookmarkReturnsIt() {
        let model = makeModel(bookmarked: [4])

        XCTAssertEqual(model.next(afterLine: 4)?.line, 4)
        XCTAssertEqual(model.next(afterLine: 1)?.line, 4)
        XCTAssertEqual(model.previous(beforeLine: 4)?.line, 4)
        XCTAssertEqual(model.previous(beforeLine: 9)?.line, 4)
    }

    // MARK: - Remapping: insertions

    func testRemapInsertionBeforeBookmarkShiftsLineDown() {
        var model = makeModel(bookmarked: [3])
        let edit = FoldTextEdit.insertion(at: 0, length: ("zero\n" as NSString).length)
        let newText = "zero\n" + fixture

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.text, newText)
        XCTAssertEqual(model.bookmarks.map(\.line), [4])
    }

    func testRemapInsertionAtLineStartShiftsLineDown() {
        var model = makeModel(bookmarked: [3])
        let start = GutterGeometry.firstCharIndex(of: 3, in: fixture)
        let edit = FoldTextEdit.insertion(at: start, length: 1)
        let newText = (fixture as NSString).replacingCharacters(
            in: NSRange(location: start, length: 0),
            with: "\n"
        )

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [4])
    }

    func testRemapInsertionAtLineStartWithoutNewlineKeepsLine() {
        var model = makeModel(bookmarked: [2])
        let start = GutterGeometry.firstCharIndex(of: 2, in: fixture)
        let edit = FoldTextEdit.insertion(at: start, length: 2)
        let newText = (fixture as NSString).replacingCharacters(
            in: NSRange(location: start, length: 0),
            with: "XY"
        )

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [2])
    }

    func testRemapTracksABookmarkOnTheTrailingEmptyLine() {
        // The final LF opens an empty line, which must be counted by the
        // line index exactly like GutterGeometry does.
        let text = "a\nb\n"
        var model = makeModel(text, bookmarked: [3])
        let edit = FoldTextEdit.insertion(at: 0, length: 3)
        let newText = "zz\n" + text

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [4])
        XCTAssertEqual(model.lineCount, 4)
    }

    func testRemapInsertionInsideBookmarkedLineKeepsLine() {
        var model = makeModel(bookmarked: [3])
        let inside = GutterGeometry.firstCharIndex(of: 3, in: fixture) + 2
        let edit = FoldTextEdit.insertion(at: inside, length: 3)
        let newText = (fixture as NSString).replacingCharacters(
            in: NSRange(location: inside, length: 0),
            with: "abc"
        )

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [3])
    }

    func testRemapInsertionAfterBookmarkKeepsLine() {
        var model = makeModel(bookmarked: [2])
        let afterLine = GutterGeometry.firstCharIndex(of: 4, in: fixture)
        let edit = FoldTextEdit.insertion(at: afterLine, length: 5)
        let newText = (fixture as NSString).replacingCharacters(
            in: NSRange(location: afterLine, length: 0),
            with: "added"
        )

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [2])
    }

    // MARK: - Remapping: deletions

    func testRemapDeletionOfNonBookmarkedLineAboveShiftsLineUp() {
        var model = makeModel(bookmarked: [3])
        let span = lineSpan(1, in: fixture)
        let edit = FoldTextEdit.deletion(span)
        let newText = (fixture as NSString).replacingCharacters(in: span, with: "")

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [2])
    }

    func testRemapDeletionOfNonBookmarkedLineBelowKeepsLine() {
        var model = makeModel(bookmarked: [2])
        let span = lineSpan(4, in: fixture)
        let edit = FoldTextEdit.deletion(span)
        let newText = (fixture as NSString).replacingCharacters(in: span, with: "")

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [2])
    }
}
