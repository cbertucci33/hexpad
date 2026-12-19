import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

final class FoldGutterTests: XCTestCase {

    /// `{` on line 1, close on line 3, trailing line 4.
    let nestedText = "func f() {\n    let x = 1\n}\nlet y = 2\n"

    func makeEditor(_ text: String,
                    language: Language = .swift) -> (editor: EditorContainer,
                                                              document: DocumentModel) {
        let document = DocumentModel(text: text)
        document.setLanguage(language.rawValue)
        let editor = EditorContainer()
        editor.bind(to: document)
        return (editor, document)
    }

    func visibleLines(_ editor: EditorContainer) -> [Int] {
        let length = (editor.textView.string as NSString).length
        return LineNumberGutter
            .rows(in: editor.textView, characterRange: NSRange(location: 0, length: length))
            .map(\.line)
    }

    // MARK: - Markers

    func testFoldableLinesGetExpandedMarkers() {
        let (editor, _) = makeEditor(nestedText)

        XCTAssertEqual(editor.foldMarkers, [1: .expanded],
                       "only the multi-line brace fold on line 1 is foldable")
        XCTAssertEqual(editor.ruler.markerState(forLine: 1), .expanded)
        XCTAssertNil(editor.ruler.markerState(forLine: 2))
    }

    func testPlainTextHasNoMarkers() {
        let (editor, _) = makeEditor("{\n}", language: .plain)

        XCTAssertTrue(editor.foldMarkers.isEmpty)
        XCTAssertFalse(editor.toggleFold(atLine: 1), "plain text has no foldable ranges")
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)
    }

    func testToggleFoldUpdatesMarkerState() {
        let (editor, _) = makeEditor(nestedText)

        XCTAssertTrue(editor.toggleFold(atLine: 1))
        XCTAssertEqual(editor.foldMarkers[1], .collapsed)
        XCTAssertEqual(editor.ruler.markerState(forLine: 1), .collapsed)

        XCTAssertTrue(editor.toggleFold(atLine: 1))
        XCTAssertEqual(editor.foldMarkers[1], .expanded)
        XCTAssertEqual(editor.ruler.markerState(forLine: 1), .expanded)
    }

    func testTogglingALineWithoutAFoldIsANoOp() {
        let (editor, _) = makeEditor(nestedText)

        XCTAssertFalse(editor.toggleFold(atLine: 2))
        XCTAssertEqual(editor.foldMarkers, [1: .expanded])
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)
    }

    // MARK: - Collapsed content

    func testCollapsedFoldHidesContentRanges() {
        let (editor, _) = makeEditor(nestedText)
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)

        editor.toggleFold(atLine: 1)

        // Hidden from the newline that ends line 1 through the closing brace:
        // exactly the fold's interior plus its terminator, keeping line 1 visible.
        XCTAssertEqual(editor.foldHiddenRanges, [NSRange(location: 10, length: 16)])

        editor.toggleFold(atLine: 1)
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty, "expanding restores the full layout")
    }

    func testCollapsedFoldRemovesHiddenRowsFromLayout() {
        let (editor, _) = makeEditor(nestedText)
        XCTAssertEqual(visibleLines(editor), [1, 2, 3, 4])

        editor.toggleFold(atLine: 1)

        XCTAssertEqual(visibleLines(editor), [1, 4],
                       "folded lines disappear from layout; numbering keeps document lines")
        XCTAssertEqual(LineNumberGutter.rows(in: editor.textView,
                                             characterRange: NSRange(location: 0, length: 39)).map(\.line),
                       [1, 4])
    }

    func testNestedFoldInsideCollapsedOuterFoldIsHidden() {
        let text = "outer {\n    inner {\n        x\n    }\n}\ntail\n"
        let (editor, _) = makeEditor(text)
        XCTAssertEqual(Set(editor.foldMarkers.keys), [1, 2])

        editor.toggleFold(atLine: 1)

        XCTAssertEqual(editor.foldMarkers[1], .collapsed)
        XCTAssertEqual(editor.foldMarkers[2], .expanded,
                       "inner marker state is retained even while its line is hidden")
        XCTAssertEqual(visibleLines(editor), [1, 6])
    }

    // MARK: - Reveal

    func testRevealExpandsTheFoldContainingTheLocation() {
        let (editor, document) = makeEditor(nestedText)
        XCTAssertEqual(editor.foldAll(), 1)
        let target = (nestedText as NSString).range(of: "let x").location
        XCTAssertTrue(editor.foldHiddenRanges.contains { NSLocationInRange(target, $0) },
                      "the fixture starts with the target inside the collapsed fold")

        XCTAssertTrue(editor.reveal(location: target))

        XCTAssertEqual(editor.foldMarkers[1], .expanded)
        XCTAssertTrue(document.foldState.isEmpty,
                      "the expansion is written through to the document")
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)
        XCTAssertFalse(editor.foldHiddenRanges.contains { NSLocationInRange(target, $0) },
                       "the revealed location is visible")
    }

    func testRevealExpandsEveryNestedAncestorOutermostFirst() {
        let text = "outer {\n    inner {\n        x\n    }\n}\ntail\n"
        let (editor, document) = makeEditor(text)
        XCTAssertEqual(editor.foldAll(), 2)
        let target = (text as NSString).range(of: "x").location
        XCTAssertTrue(editor.foldHiddenRanges.contains { NSLocationInRange(target, $0) })

        XCTAssertTrue(editor.reveal(location: target))

        XCTAssertEqual(editor.foldMarkers[1], .expanded)
        XCTAssertEqual(editor.foldMarkers[2], .expanded,
                       "a nested fold containing the target opens too")
        XCTAssertTrue(document.foldState.isEmpty)
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)
    }

    func testRevealOutsideEveryFoldIsANoOp() {
        let (editor, document) = makeEditor(nestedText)
        XCTAssertEqual(editor.foldAll(), 1)
        let state = document.foldState
        let target = (nestedText as NSString).range(of: "let y").location

        XCTAssertFalse(editor.reveal(location: target))
        XCTAssertEqual(document.foldState, state, "no fold may change")
        XCTAssertEqual(editor.foldMarkers[1], .collapsed)
    }

    func testRevealWithoutADocumentIsANoOp() {
        let editor = EditorContainer()
        editor.bind(to: nil)

        XCTAssertFalse(editor.reveal(location: 0))
    }

    func testRevealLeavesExtraCaretsAlone() {
        // Keep `document` alive: the container only holds it weakly.
        let (editor, document) = makeEditor(nestedText)
        XCTAssertEqual(editor.foldAll(), 1)
        editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.placeAdditionalCaret(atCharacterIndex: (nestedText as NSString).length)
        XCTAssertEqual(editor.multiCaretState.count, 2)

        let target = (nestedText as NSString).range(of: "let x").location
        XCTAssertTrue(editor.reveal(location: target))

        XCTAssertEqual(editor.multiCaretState.count, 2,
                       "reveal changes folds, not the caret state")
        XCTAssertTrue(document.foldState.isEmpty,
                      "the fold still opens and writes through")
    }

    // MARK: - Line numbers

    func testLineNumbersStayCorrectAfterCollapse() {
        let (editor, _) = makeEditor(nestedText)

        editor.toggleFold(atLine: 1)

        let rows = LineNumberGutter.rows(in: editor.textView,
                                         characterRange: NSRange(location: 0, length: 39))
        XCTAssertEqual(rows.map(\.line), [1, 4])
        XCTAssertEqual(rows.count, 2)
    }

    func testLineNumberWidthLeavesRoomForTheMarkerColumn() {
        XCTAssertEqual(LineNumberGutter.markerColumnWidth, 16)
        XCTAssertEqual(LineNumberGutter.width,
                       LineNumberGutter.numberColumnWidth + LineNumberGutter.markerColumnWidth)
        XCTAssertGreaterThan(LineNumberGutter.width, LineNumberGutter.numberColumnWidth)
    }

    // MARK: - Per-document state

    func testFoldStateIsRememberedPerDocument() {
        let (editor, first) = makeEditor(nestedText)
        let second = DocumentModel(text: "other {\n    body\n}\n")
        second.setLanguage(Language.swift.rawValue)

        editor.toggleFold(atLine: 1)
        XCTAssertEqual(editor.foldMarkers[1], .collapsed)

        editor.bind(to: second)
        XCTAssertEqual(editor.foldMarkers[1], .expanded,
                       "a different document starts unfolded")
        XCTAssertTrue(editor.foldHiddenRanges.isEmpty)

        editor.bind(to: first)
        XCTAssertEqual(editor.foldMarkers[1], .collapsed,
                       "returning to a tab restores its collapsed folds")
        XCTAssertFalse(editor.foldHiddenRanges.isEmpty)
    }

    func testEditingWhileCollapsedRemapsHiddenRanges() {
        let (editor, document) = makeEditor(nestedText)
        editor.toggleFold(atLine: 1)
        XCTAssertEqual(editor.foldHiddenRanges, [NSRange(location: 10, length: 16)])

        document.replaceCharacters(in: NSRange(location: 0, length: 0), with: "// header\n")

        XCTAssertEqual(editor.foldHiddenRanges, [NSRange(location: 20, length: 16)],
                       "the fold shifts with text inserted before it")
        XCTAssertEqual(editor.foldMarkers[2], .collapsed)
    }

    func testFoldRebuildIsDeferredUntilMarkersOrVisibilityAreNeeded() {
        let (editor, document) = makeEditor(nestedText)
        XCTAssertTrue(editor.toggleFold(atLine: 1))
        let rebuilds = editor.foldModelRebuildCount

        document.replaceCharacters(in: NSRange(location: 0, length: 0),
                                   with: "// header\n")
        XCTAssertEqual(editor.foldModelRebuildCount, rebuilds,
                       "an edit remaps state but does not rediscover folds")

        // The next marker access is the lazy trigger; it refreshes the model
        // once and the gutter then sees the shifted fold.
        XCTAssertEqual(editor.foldMarkers[2], .collapsed)
        XCTAssertEqual(editor.foldModelRebuildCount, rebuilds + 1)
        XCTAssertEqual(editor.foldHiddenRanges, [NSRange(location: 20, length: 16)])
        XCTAssertEqual(editor.foldModelRebuildCount, rebuilds + 1,
                       "a second access reuses the refreshed model")
        XCTAssertTrue(document.foldState.isCollapsed(NSRange(location: 19, length: 17)),
                      "the remapped state was persisted during the deferred edit")
    }
}
