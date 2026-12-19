import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension FoldGutterTests {
    func testMultiCaretEditPreservesAFoldBetweenTheCarets() throws {
        let (editor, document) = makeEditor(nestedText)
        XCTAssertTrue(editor.toggleFold(atLine: 1))
        let foldRange = try XCTUnwrap(document.foldState.collapsedRanges.first?.range)
        XCTAssertEqual(foldRange, NSRange(location: 9, length: 17))
        XCTAssertEqual(editor.foldHiddenRanges, [NSRange(location: 10, length: 16)])
        document.undoManager.removeAllActions()

        // Carets at the start of line 1 and the end of the document: the
        // collapsed fold sits entirely between them.
        editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.placeAdditionalCaret(atCharacterIndex: (document.text as NSString).length)
        XCTAssertEqual(editor.multiCaretState.count, 2)

        editor.applyMultiCaretInsertion("X")

        XCTAssertEqual(document.text,
                       "Xfunc f() {\n    let x = 1\n}\nlet y = 2\nX")
        let shifted = NSRange(location: foldRange.location + 1,
                              length: foldRange.length)
        XCTAssertEqual(editor.foldMarkers[1], .collapsed,
                       "the fold between the carets must stay collapsed")
        XCTAssertTrue(document.foldState.isCollapsed(shifted),
                      "the fold shifts with the edit above it and survives")
        XCTAssertEqual(editor.foldHiddenRanges, [NSRange(location: 11, length: 16)])

        document.undoManager.undo()
        XCTAssertEqual(document.text, nestedText)
        XCTAssertTrue(document.foldState.isCollapsed(foldRange),
                      "undo restores the fold at its original span")
    }

    // MARK: - Marker clicks

    func markerPoint(forLine line: Int, xPosition: CGFloat,
                     in editor: EditorContainer) -> NSPoint? {
        let length = (editor.textView.string as NSString).length
        guard let row = LineNumberGutter
            .rows(in: editor.textView, characterRange: NSRange(location: 0, length: length))
            .first(where: { $0.line == line }) else { return nil }
        return NSPoint(x: xPosition,
                       y: editor.ruler.bounds.height - row.topY - row.height / 2)
    }

    func testMarkerClickTogglesFoldAndIsConsumed() {
        let (editor, _) = makeEditor(nestedText)
        guard let point = markerPoint(forLine: 1,
                                      xPosition: LineNumberGutter.markerColumnWidth / 2,
                                      in: editor) else {
            return XCTFail("no laid-out row for line 1")
        }

        XCTAssertTrue(editor.ruler.handleFoldMarkerClick(at: point))
        XCTAssertEqual(editor.foldMarkers[1], .collapsed,
                       "the marker press toggled the fold through the model")
        XCTAssertEqual(editor.ruler.markerState(forLine: 1), .collapsed)
    }

    func testNumberColumnPressIsLeftForLineSelection() {
        let (editor, _) = makeEditor(nestedText)
        guard let point = markerPoint(forLine: 1,
                                      xPosition: LineNumberGutter.markerColumnWidth + 8,
                                      in: editor) else {
            return XCTFail("no laid-out row for line 1")
        }

        XCTAssertFalse(editor.ruler.handleFoldMarkerClick(at: point),
                       "the number column keeps its pre-existing line-click behavior")
        XCTAssertEqual(editor.foldMarkers[1], .expanded)
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)
    }

    func testMarkerColumnPressOnANonFoldableLineFallsThrough() {
        let (editor, _) = makeEditor(nestedText)
        guard let point = markerPoint(forLine: 2,
                                      xPosition: LineNumberGutter.markerColumnWidth / 2,
                                      in: editor) else {
            return XCTFail("no laid-out row for line 2")
        }

        XCTAssertFalse(editor.ruler.handleFoldMarkerClick(at: point),
                       "no marker means the press still selects the line")
        XCTAssertEqual(editor.foldMarkers, [1: .expanded])
    }

    // MARK: - Glyph hider

    func testGlyphHiderSuppressesHiddenLineFragments() {
        let storage = NSTextStorage(string: "aaa\nbbb\nccc\n")
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 100, height: 10_000))
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)

        func fragmentCount() -> Int {
            layoutManager.ensureLayout(for: container)
            var count = 0
            layoutManager.enumerateLineFragments(
                forGlyphRange: NSRange(location: 0, length: layoutManager.numberOfGlyphs)
            ) { _, _, _, _, _ in count += 1 }
            return count
        }

        XCTAssertEqual(fragmentCount(), 3)

        let hider = FoldGlyphHider()
        layoutManager.delegate = hider
        XCTAssertTrue(hider.setHiddenRanges([NSRange(location: 3, length: 4)]),
                      "hiding the newline after line 1 and line 2's content")
        layoutManager.invalidateGlyphs(forCharacterRange: NSRange(location: 0, length: storage.length),
                                       changeInLength: 0,
                                       actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length),
                                       actualCharacterRange: nil)

        XCTAssertEqual(fragmentCount(), 2)
        XCTAssertTrue(hider.isHidden(characterIndex: 3))
        XCTAssertFalse(hider.isHidden(characterIndex: 0))
        XCTAssertFalse(hider.setHiddenRanges([NSRange(location: 3, length: 4)]),
                       "unchanged ranges report no change")
    }

    /// The glyph delegate calls `isHidden` once per generated glyph. With Fold
    /// All the hidden set is large, so the lookup must binary-search the sorted
    /// ranges instead of scanning them all.
    func testGlyphHiderFindsBoundariesAcrossManyRanges() {
        let hider = FoldGlyphHider()
        let ranges = (0..<2_000).map { NSRange(location: $0 * 8, length: 4) }
        hider.setHiddenRanges(ranges)
        XCTAssertEqual(hider.hiddenRanges.count, ranges.count)

        for (index, range) in hider.hiddenRanges.enumerated() where index % 97 == 0 {
            XCTAssertTrue(hider.isHidden(characterIndex: range.location))
            XCTAssertTrue(hider.isHidden(characterIndex: NSMaxRange(range) - 1))
            XCTAssertFalse(hider.isHidden(characterIndex: NSMaxRange(range)),
                           "first visible index after range \(index)")
            if range.location > 0 {
                XCTAssertFalse(hider.isHidden(characterIndex: range.location - 1),
                               "last visible index before range \(index)")
            }
        }
    }

    /// Hiding many separate lines (the Fold All-shaped worst case for the
    /// gutter) must still renumber the visible rows consecutively.
    func testGutterNumbersCorrectlyWithManyHiddenRanges() {
        let lineCount = 400
        let text = (1...lineCount).map { "line \($0)" }.joined(separator: "\n")
        let document = DocumentModel(text: text)
        document.editorState.hiddenLinesState = HideLinesState(
            lineRanges: stride(from: 2, through: lineCount, by: 2).map { $0...$0 }
        )
        let editor = EditorContainer()
        editor.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        editor.layout()
        editor.bind(to: document)

        XCTAssertEqual(editor.hiddenLineCharacterSpans.count, lineCount / 2)

        let rows = LineNumberGutter.rows(
            in: editor.textView,
            characterRange: NSRange(location: 0, length: (text as NSString).length)
        )
        XCTAssertEqual(rows.count, lineCount / 2, "only visible lines produce rows")
        XCTAssertEqual(Array(rows.prefix(5).map(\.line)), [1, 3, 5, 7, 9])

        let state = document.editorState.hiddenLinesState
        XCTAssertEqual(rows.first.flatMap {
            state.displayNumber(forLine: $0.line, lineCount: lineCount)
        }, 1, "first visible row keeps number 1")
        XCTAssertEqual(rows.last.flatMap {
            state.displayNumber(forLine: $0.line, lineCount: lineCount)
        }, lineCount / 2, "last visible row closes the gap")
    }
}

// MARK: - Fold persistence

/// Persistence wiring for collapsed folds. `FoldGutterTests` covers the live
/// in-memory state; these tests cover the round trip through
/// `DocumentModel.foldState` and the real session file, which is what decides
/// whether collapsed folds survive an app restart.
