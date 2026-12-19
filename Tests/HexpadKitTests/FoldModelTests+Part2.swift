import XCTest
@testable import HexpadKit

extension FoldModelTests {
    func testRemapReplacementInsideFoldAdjustsLength() {
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: FoldTextEdit(location: 12,
                                                      replacedLength: 3,
                                                      insertedLength: 7)),
            NSRange(location: 10, length: 14)
        )
        XCTAssertEqual(
            FoldState.remappedRange(NSRange(location: 10, length: 10),
                                    for: FoldTextEdit(location: 12,
                                                      replacedLength: 3,
                                                      insertedLength: 1)),
            NSRange(location: 10, length: 8)
        )
    }

    // MARK: - Brace languages

    func testBraceLanguageFixtureMakesSquareBracketsOptIn() {
        let text = """
        {
          "items": [
            1,
            2
          ]
        }
        """
        let braceDefinition = definition(brackets: [
            LexerDefinition.BracketPair(open: "{", close: "}"),
            LexerDefinition.BracketPair(open: "[", close: "]")
        ])

        let withoutSquare = FoldModel(text: text, definition: braceDefinition)
        XCTAssertEqual(withoutSquare.foldableRanges.count, 1)
        XCTAssertEqual(withoutSquare.foldableRanges[0].kind, .braces)

        let withSquare = FoldModel(
            text: text,
            definition: braceDefinition,
            configuration: FoldConfiguration(foldsSquareBrackets: true)
        )
        XCTAssertEqual(withSquare.foldableRanges.count, 2)
        XCTAssertEqual(withSquare.foldableRanges.map(\.kind), [.braces, .brackets])
        XCTAssertTrue(NSLocationInRange(withSquare.foldableRanges[1].location,
                                        withSquare.foldableRanges[0].range))
    }

    func testParenthesesAreFoldableWhenDeclared() {
        let text = """
        call(
            one,
            two
        )
        """
        let parenDefinition = definition(brackets: [
            LexerDefinition.BracketPair(open: "(", close: ")")
        ])
        let model = FoldModel(text: text, definition: parenDefinition)

        XCTAssertEqual(model.foldableRanges.count, 1)
        XCTAssertEqual(model.foldableRanges[0].kind, .parentheses)
        XCTAssertEqual(model.foldableRanges[0], fold(open: "(",
                                                     close: ")",
                                                     in: text,
                                                     kind: .parentheses))
    }

    func testSingleLineRangesAreNotFoldableByDefault() {
        let text = "call(a, b)"
        let model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        XCTAssertTrue(model.foldableRanges.isEmpty)
    }

    // MARK: - Block comments

    func testBlockCommentFixtureFoldsAndExcludesDelimitersInsideComments() {
        let text = """
        before
        /* block {
           inner [ text
           close } */
        // line { comment
        after
        """
        let comments = LexerDefinition.CommentSyntax(
            linePrefix: "//",
            blockStart: "/*",
            blockEnd: "*/"
        )
        let model = FoldModel(text: text,
                              definition: definition(comments: comments, brackets: allBrackets))

        let blockStart = offset(of: "/*", in: text)
        let blockEnd = offset(of: "*/", in: text)
        XCTAssertEqual(model.foldableRanges.count, 1)
        XCTAssertEqual(model.foldableRanges[0].kind, .blockComment)
        XCTAssertEqual(model.foldableRanges[0].range,
                       NSRange(location: blockStart, length: blockEnd + 2 - blockStart))
    }

    func testCollapsedBlockCommentHidesItsInterior() {
        let text = """
        before
        /* block {
           inner [ text
           close } */
        after
        """
        let comments = LexerDefinition.CommentSyntax(
            linePrefix: "//",
            blockStart: "/*",
            blockEnd: "*/"
        )
        var model = FoldModel(text: text,
                              definition: definition(comments: comments, brackets: allBrackets))
        let commentFold = model.foldableRanges[0]
        XCTAssertTrue(model.fold(commentFold))

        let visibility = model.visibility()
        let interior = offset(of: "inner", in: text)
        XCTAssertFalse(visibility.isVisible(interior))
        XCTAssertTrue(visibility.isVisible(commentFold.location))
        XCTAssertEqual(visibility.visibleLength,
                       text.utf16.count - (commentFold.upperBound - newlineOffset(in: text,
                                                                                  from: commentFold.location)))
    }

    func testUnterminatedBlockCommentIsNotFoldable() {
        let text = "/* unterminated\n{\n"
        let comments = LexerDefinition.CommentSyntax(
            linePrefix: "//",
            blockStart: "/*",
            blockEnd: "*/"
        )
        let model = FoldModel(text: text,
                              definition: definition(comments: comments, brackets: allBrackets))
        XCTAssertTrue(model.foldableRanges.isEmpty)
    }

    // MARK: - Region markers

    func testRegionMarkersNest() {
        let text = """
        before
        // region outer
          one
          // region inner
          two
          // endregion
        // endregion
        after
        """
        let regionDefinition = definition(
            comments: LexerDefinition.CommentSyntax(linePrefix: "//")
        )
        let configuration = FoldConfiguration(regionMarkers: [
            FoldRegionMarker(start: "// region", end: "// endregion")
        ])
        let model = FoldModel(text: text,
                              definition: regionDefinition,
                              configuration: configuration)

        XCTAssertEqual(model.foldableRanges.count, 2)
        XCTAssertEqual(model.foldableRanges.map(\.kind), [.region, .region])

        let outerStart = offset(of: "// region outer", in: text)
        let innerStart = offset(of: "  // region inner", in: text)
        let innerEnd = offset(of: "// endregion", in: text)
            + "// endregion".utf16.count
        let outerEnd = lastOffset(of: "// endregion", in: text)
            + "// endregion".utf16.count

        let outer = model.foldableRanges[0]
        let inner = model.foldableRanges[1]
        XCTAssertEqual(outer.range, NSRange(location: outerStart,
                                            length: outerEnd - outerStart))
        XCTAssertEqual(inner.range, NSRange(location: innerStart,
                                            length: innerEnd - innerStart))
        XCTAssertTrue(NSLocationInRange(inner.location, outer.range))

        var mutable = model
        XCTAssertTrue(mutable.toggleFold(atLine: 2))
        XCTAssertTrue(mutable.isCollapsed(outer))
        XCTAssertFalse(mutable.isCollapsed(inner))
    }

    func testUnmatchedRegionMarkersProduceNoFolds() {
        let text = "// endregion\n// region open\nbody\n"
        let configuration = FoldConfiguration(regionMarkers: [
            FoldRegionMarker(start: "// region", end: "// endregion")
        ])
        let model = FoldModel(text: text,
                              definition: definition(comments: LexerDefinition.CommentSyntax(linePrefix: "//")),
                              configuration: configuration)
        XCTAssertTrue(model.foldableRanges.isEmpty)
    }

    // MARK: - Re-tokenization and metadata gaps

    func testRecomputationPreservesFoldState() {
        let text = "head {\n  body\n}\ntail"
        var model = FoldModel(text: text, definition: richDefinition)
        let braceFold = model.foldableRanges[0]
        XCTAssertTrue(model.fold(braceFold))

        let recomputed = model.recomputed()
        XCTAssertEqual(recomputed.foldableRanges, model.foldableRanges)
        XCTAssertEqual(recomputed.foldState, model.foldState)
        XCTAssertTrue(recomputed.isCollapsed(braceFold))

        let rebuilt = FoldModel(text: text,
                                definition: richDefinition,
                                foldState: model.foldState)
        XCTAssertTrue(rebuilt.isCollapsed(braceFold))
    }

    func testDefinitionWithoutMetadataProducesNoFolds() {
        let text = """
        /* not a comment in this grammar */
        func f() {
            body()
        }
        """
        let model = FoldModel(text: text, definition: definition())
        XCTAssertTrue(model.foldableRanges.isEmpty)
        XCTAssertTrue(model.visibility().hiddenRanges.isEmpty)
    }

    func testFoldRangesUseUTF16Offsets() {
        let text = "😀 {\n  body\n}"
        let model = FoldModel(text: text, definition: definition(brackets: allBrackets))

        // The emoji is two UTF-16 code units, so "{" is at offset 3.
        XCTAssertEqual(model.foldableRanges.count, 1)
        XCTAssertEqual(model.foldableRanges[0].range, NSRange(location: 3, length: 10))
        XCTAssertEqual(model.foldableRanges[0].upperBound, text.utf16.count)
    }

    // MARK: - Precomputed reverse/end line maps

    /// `foldableRange(startingAtLine:)` now reads a reverse map built with the
    /// start lines. It must return exactly what the old scan did: the first
    /// fold in model order (outermost at a shared offset) starting on the line.
    func testFoldableRangeByLineMatchesDirectLineMathForEveryLine() {
        // Both the outer brace and the `if (` open on line 1, and the region
        // markers add a second kind of start, exercising shared-line folds.
        let text = """
        function outer() { if (flag) {
            work();
        } }
        // region one
        a
        // endregion
        """
        let configuration = FoldConfiguration(regionMarkers: [
            FoldRegionMarker(start: "// region", end: "// endregion")
        ])
        let model = FoldModel(text: text,
                              definition: definition(
                                  comments: LexerDefinition.CommentSyntax(linePrefix: "//"),
                                  brackets: allBrackets),
                              configuration: configuration)

        XCTAssertGreaterThan(model.foldableRanges.count, 2)
        for line in -1...(GutterGeometry.lineCount(in: text) + 2) {
            let expected = model.foldableRanges.first {
                GutterGeometry.logicalLine(of: $0.location, in: text) == line
            }
            XCTAssertEqual(model.foldableRange(startingAtLine: line), expected,
                           "line \(line)")
        }
    }

    /// `innermostFoldableRange` uses precomputed start/end lines. Pin it against
    /// the original per-fold `GutterGeometry` math at every caret offset.
}
