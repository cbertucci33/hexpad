import XCTest
@testable import HexpadKit

extension FoldModelTests {
    func testFoldDepthsHandleBraceRegionPartialOverlap() {
        // A brace fold and a region fold can partially overlap: the brace opens
        // before the region and closes inside it. Neither strictly contains the
        // other, so both stay depth 1 (matching the old pairwise semantics).
        let text = "{\n// region start\nx\n}\n// endregion\n"
        let configuration = FoldConfiguration(regionMarkers: [
            FoldRegionMarker(start: "// region", end: "// endregion")
        ])
        let model = FoldModel(text: text,
                              definition: definition(
                                  comments: LexerDefinition.CommentSyntax(linePrefix: "//"),
                                  brackets: allBrackets),
                              configuration: configuration)

        XCTAssertEqual(model.foldableRanges.count, 2)
        XCTAssertEqual(model.foldableRanges.map(\.kind), [.braces, .region])
        XCTAssertEqual(model.foldableRanges.map { model.depth(of: $0) }, [1, 1])
    }

    func testFoldCurrentLevelTargetsTheInnermostRangeContainingTheCaretLine() {
        let text = nestedText
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let outer = model.foldableRanges[0]
        let inner = model.foldableRanges[1]
        let ifBody = model.foldableRanges[2]

        // Caret on the "function inner():" line is inside both the outer and inner
        // blocks; the innermost (depth 2) wins.
        let innerLine = offset(of: "function inner", in: text)
        XCTAssertEqual(model.innermostFoldableRange(containing: NSRange(location: innerLine, length: 0)),
                       inner)
        XCTAssertTrue(model.foldCurrentLevel(selection: NSRange(location: innerLine, length: 0)))
        XCTAssertEqual(model.collapsedRanges, [inner])

        // Unfold is the exact inverse and leaves the other levels alone.
        XCTAssertTrue(model.unfoldCurrentLevel(selection: NSRange(location: innerLine, length: 0)))
        XCTAssertTrue(model.collapsedRanges.isEmpty)
        XCTAssertFalse(model.unfoldCurrentLevel(selection: NSRange(location: innerLine, length: 0)),
                       "already expanded")

        // Caret on the "if (flag):" line reaches depth 3.
        let flagLine = offset(of: "if (flag)", in: text)
        XCTAssertTrue(model.foldCurrentLevel(selection: NSRange(location: flagLine, length: 0)))
        XCTAssertEqual(model.collapsedRanges, [ifBody])

        // Caret on the outer header line reaches only depth 1.
        let outerLine = offset(of: "function outer", in: text)
        XCTAssertTrue(model.foldCurrentLevel(selection: NSRange(location: outerLine, length: 0)))
        XCTAssertEqual(model.collapsedRanges, [ifBody, outer])
    }

    func testFoldCurrentLevelWithoutAFoldableRangeIsANoOp() {
        var model = FoldModel(text: "plain\ntext", definition: definition(brackets: allBrackets))
        XCTAssertNil(model.innermostFoldableRange(containing: NSRange(location: 0, length: 0)))
        XCTAssertFalse(model.foldCurrentLevel(selection: NSRange(location: 0, length: 0)))
        XCTAssertFalse(model.unfoldCurrentLevel(selection: NSRange(location: 0, length: 0)))
        XCTAssertTrue(model.collapsedRanges.isEmpty)
    }

    func testFoldAndUnfoldLevelOnlyTouchTheirDepth() {
        var model = FoldModel(text: nestedText, definition: definition(brackets: allBrackets))
        let outer = model.foldableRanges[0]
        let inner = model.foldableRanges[1]
        let ifBody = model.foldableRanges[2]

        XCTAssertEqual(model.foldLevel(2), 1)
        XCTAssertEqual(model.collapsedRanges, [inner])
        XCTAssertEqual(model.foldLevel(2), 0, "already collapsed")

        XCTAssertEqual(model.foldLevel(1), 1)
        XCTAssertEqual(model.foldLevel(3), 1)
        XCTAssertEqual(model.collapsedRanges, [outer, inner, ifBody])

        XCTAssertEqual(model.unfoldLevel(2), 1)
        XCTAssertEqual(model.collapsedRanges, [outer, ifBody])
        XCTAssertEqual(model.unfoldLevel(2), 0)
        XCTAssertEqual(model.unfoldLevel(1), 1)
        XCTAssertEqual(model.unfoldLevel(3), 1)
        XCTAssertTrue(model.collapsedRanges.isEmpty)

        // Out-of-range depths are no-ops rather than traps.
        XCTAssertEqual(model.foldLevel(0), 0)
        XCTAssertEqual(model.foldLevel(9), 0)
        XCTAssertEqual(model.unfoldLevel(0), 0)
        XCTAssertEqual(model.unfoldLevel(9), 0)
    }

    // MARK: - Visibility

    func testVisibilityMappingForOneFold() {
        let text = "a {\n    b\n}\nc"
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let braceFold = fold(open: "{", close: "}", in: text)
        XCTAssertTrue(model.fold(braceFold))

        let visibility = model.visibility()
        XCTAssertEqual(visibility.documentLength, text.utf16.count)
        XCTAssertEqual(visibility.visibleRanges, [
            NSRange(location: 0, length: 3),
            NSRange(location: 11, length: 2)
        ])
        XCTAssertEqual(visibility.hiddenRanges, [NSRange(location: 3, length: 8)])
        XCTAssertEqual(visibility.visibleLength, 5)
        XCTAssertEqual(model.visibleRanges, visibility.visibleRanges)

        // Opening line remains visible; the newline and body are hidden.
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 0), 0)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 2), 2)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 3), 3)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 8), 3)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 10), 3)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 11), 3)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 12), 4)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 13), 5)
        XCTAssertEqual(model.visiblePosition(of: 12), 4)

        XCTAssertTrue(visibility.isVisible(2))
        XCTAssertFalse(visibility.isVisible(3))
        XCTAssertFalse(visibility.isVisible(8))
        XCTAssertTrue(visibility.isVisible(11))
        XCTAssertTrue(visibility.isVisible(12))

        XCTAssertEqual(visibility.documentPosition(ofVisiblePosition: 3), 3)
        XCTAssertEqual(visibility.documentPosition(ofVisiblePosition: 4), 12)
        XCTAssertEqual(visibility.documentPosition(ofVisiblePosition: 5), 13)
    }

    func testVisibilityMappingAccountsForEarlierFolds() {
        let text = "a {\n  b\n}\nc {\n  d\n}\n"
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        XCTAssertEqual(model.foldableRanges.count, 2)
        XCTAssertEqual(model.foldAll(), 2)

        let visibility = model.visibility()
        XCTAssertEqual(visibility.visibleRanges, [
            NSRange(location: 0, length: 3),
            NSRange(location: 9, length: 4),
            NSRange(location: 19, length: 1)
        ])
        XCTAssertEqual(visibility.hiddenRanges, [
            NSRange(location: 3, length: 6),
            NSRange(location: 13, length: 6)
        ])
        XCTAssertEqual(visibility.visibleLength, 8)

        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 9), 3)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 12), 6)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 13), 7)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 19), 7)
        XCTAssertEqual(visibility.visiblePosition(ofDocumentPosition: 20), 8)
    }

    func testFoldsContainingOnlyOneLineHideWholeConstruct() {
        let text = "call(a, b)"
        let model = FoldModel(
            text: text,
            definition: definition(brackets: allBrackets),
            configuration: FoldConfiguration(foldsSingleLineRanges: true)
        )
        var mutable = model
        let parenFold = fold(open: "(", close: ")", in: text, kind: .parentheses)
        XCTAssertEqual(model.foldableRanges, [parenFold])
        XCTAssertTrue(mutable.fold(parenFold))

        let visibility = mutable.visibility()
        XCTAssertEqual(visibility.visibleRanges, [NSRange(location: 0, length: 4)])
        XCTAssertEqual(visibility.hiddenRanges, [NSRange(location: 4, length: 6)])
        XCTAssertEqual(visibility.visibleLength, 4)
    }

    // MARK: - Edit remapping

    func testRemapInsertionBeforeFoldShiftsIt() {
        let original = FoldState(collapsedRanges: [
            FoldRange(location: 10, length: 10, kind: .braces)
        ])
        let remapped = original.remapped(for: .insertion(at: 5, length: 3))

        XCTAssertEqual(remapped.collapsedRanges, [
            FoldRange(location: 13, length: 10, kind: .braces)
        ])
        XCTAssertEqual(original.collapsedRanges, [
            FoldRange(location: 10, length: 10, kind: .braces)
        ], "remapping must be pure")
    }

    func testRemapInsertionAtFoldStartShiftsIt() {
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .insertion(at: 10, length: 2)),
            NSRange(location: 12, length: 10)
        )
    }

    func testRemapInsertionInsideFoldExpandsIt() {
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .insertion(at: 12, length: 4)),
            NSRange(location: 10, length: 14)
        )
    }

    func testRemapInsertionAtEndOrAfterFoldLeavesItUnchanged() {
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .insertion(at: 20, length: 5)),
            NSRange(location: 10, length: 10)
        )
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .insertion(at: 25, length: 5)),
            NSRange(location: 10, length: 10)
        )
    }

    func testRemapDeletionBeforeAndAfterFold() {
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .deletion(NSRange(location: 2, length: 4))),
            NSRange(location: 6, length: 10)
        )
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .deletion(NSRange(location: 22, length: 2))),
            NSRange(location: 10, length: 10)
        )
    }

    func testRemapDeletionInsideFoldShrinksIt() {
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: .deletion(NSRange(location: 12, length: 3))),
            NSRange(location: 10, length: 7)
        )
    }

    func testRemapDeletionSpanningFoldDropsItAndShiftsLaterFolds() {
        let first = FoldRange(location: 10, length: 10, kind: .braces)
        let second = FoldRange(location: 30, length: 10, kind: .brackets)
        let state = FoldState(collapsedRanges: [first, second])

        let remapped = state.remapped(for: .deletion(NSRange(location: 5, length: 10)))

        XCTAssertEqual(remapped.collapsedRanges, [
            FoldRange(location: 20, length: 10, kind: .brackets)
        ])
        XCTAssertEqual(state.collapsedRanges.count, 2)
    }

    func testRemapDeletionCoveringWholeFoldDropsIt() {
        let state = FoldState(collapsedRanges: [
            FoldRange(location: 10, length: 10, kind: .braces)
        ])
        XCTAssertTrue(state.remapped(for: .deletion(NSRange(location: 10, length: 10))).isEmpty)
        XCTAssertTrue(state.remapped(for: .deletion(NSRange(location: 8, length: 14))).isEmpty)
        XCTAssertTrue(state.remapped(for: .deletion(NSRange(location: 10, length: 1))).isEmpty)
        XCTAssertTrue(state.remapped(for: .deletion(NSRange(location: 19, length: 1))).isEmpty)
    }
}
