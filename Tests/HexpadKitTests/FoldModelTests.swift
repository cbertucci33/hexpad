import XCTest
@testable import HexpadKit

final class FoldModelTests: XCTestCase {

    // MARK: - Fixtures

    /// A fixture with every metadata category the fold model consumes.
    var richDefinition: LexerDefinition {
        LexerDefinition(
            language: "Fixture",
            rules: [],
            comments: LexerDefinition.CommentSyntax(
                linePrefix: "//",
                blockStart: "/*",
                blockEnd: "*/"
            ),
            brackets: [
                LexerDefinition.BracketPair(open: "{", close: "}"),
                LexerDefinition.BracketPair(open: "(", close: ")"),
                LexerDefinition.BracketPair(open: "[", close: "]")
            ]
        )
    }

    func definition(
        comments: LexerDefinition.CommentSyntax? = nil,
        brackets: [LexerDefinition.BracketPair] = []
    ) -> LexerDefinition {
        LexerDefinition(language: "Fixture", rules: [], comments: comments, brackets: brackets)
    }

    var allBrackets: [LexerDefinition.BracketPair] {
        richDefinition.brackets
    }

    func offset(of needle: String, in text: String, from start: Int = 0) -> Int {
        let nsText = text as NSString
        let range = NSRange(location: start, length: nsText.length - start)
        let found = nsText.range(of: needle, options: [], range: range)
        XCTAssertNotEqual(found.location, NSNotFound, "missing \(needle) in fixture")
        return found.location
    }

    func lastOffset(of needle: String, in text: String) -> Int {
        let nsText = text as NSString
        let found = nsText.range(of: needle,
                                 options: .backwards,
                                 range: NSRange(location: 0, length: nsText.length))
        XCTAssertNotEqual(found.location, NSNotFound, "missing \(needle) in fixture")
        return found.location
    }

    func fold(open: String,
              close: String,
              in text: String,
              kind: FoldRange.Kind = .braces) -> FoldRange {
        let start = offset(of: open, in: text)
        let closeStart = offset(of: close, in: text, from: start + open.utf16.count)
        return FoldRange(location: start,
                         length: closeStart + close.utf16.count - start,
                         kind: kind)
    }

    func newlineOffset(in text: String, from start: Int) -> Int {
        offset(of: "\n", in: text, from: start)
    }

    // MARK: - Nesting

    func testBraceFoldsNestInsideOneAnother() {
        let text = """
        func outer() {
            if (inner) {
                work()
            }
        }
        """
        let model = FoldModel(text: text, definition: definition(brackets: allBrackets))

        let outerOpen = offset(of: "{", in: text)
        let outerClose = lastOffset(of: "}", in: text)
        let innerOpen = offset(of: "{", in: text, from: outerOpen + 1)
        let innerClose = offset(of: "}", in: text, from: innerOpen + 1)

        XCTAssertEqual(model.foldableRanges.count, 2)
        XCTAssertEqual(model.foldableRanges[0].range,
                       NSRange(location: outerOpen, length: outerClose + 1 - outerOpen))
        XCTAssertEqual(model.foldableRanges[1].range,
                       NSRange(location: innerOpen, length: innerClose + 1 - innerOpen))
        XCTAssertEqual(model.foldableRanges.map(\.kind), [.braces, .braces])
        XCTAssertTrue(NSLocationInRange(innerOpen, model.foldableRanges[0].range))
        XCTAssertTrue(NSLocationInRange(innerClose, model.foldableRanges[0].range))
    }

    func testNestedFoldsComputeVisibilityFromTheOutermostCollapsedRange() {
        let text = """
        func outer() {
            if (inner) {
                work()
            }
        }
        """
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let outer = model.foldableRanges[0]
        let inner = model.foldableRanges[1]

        XCTAssertTrue(model.fold(inner))
        var visibility = model.visibility()
        let innerNewline = newlineOffset(in: text, from: inner.location)
        XCTAssertEqual(visibility.hiddenRanges, [
            NSRange(location: innerNewline, length: inner.upperBound - innerNewline)
        ])
        XCTAssertTrue(visibility.isVisible(inner.location))

        XCTAssertTrue(model.fold(outer))
        visibility = model.visibility()
        let outerNewline = newlineOffset(in: text, from: outer.location)
        XCTAssertEqual(visibility.hiddenRanges, [
            NSRange(location: outerNewline, length: outer.upperBound - outerNewline)
        ])
        XCTAssertFalse(visibility.isVisible(inner.location))
    }

    // MARK: - Fold / unfold / toggle

    func testFoldUnfoldAndToggle() {
        let text = "head {\n  body\n}\ntail"
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let braceFold = fold(open: "{", close: "}", in: text)

        XCTAssertEqual(model.foldableRanges, [braceFold])
        XCTAssertFalse(model.isCollapsed(braceFold))

        XCTAssertTrue(model.fold(braceFold))
        XCTAssertTrue(model.isCollapsed(braceFold))
        XCTAssertEqual(model.collapsedRanges, [braceFold])
        XCTAssertFalse(model.fold(braceFold), "already collapsed")

        XCTAssertTrue(model.unfold(braceFold))
        XCTAssertTrue(model.collapsedRanges.isEmpty)
        XCTAssertFalse(model.unfold(braceFold), "already expanded")

        XCTAssertTrue(model.toggle(braceFold))
        XCTAssertTrue(model.isCollapsed(braceFold))
        XCTAssertTrue(model.toggle(braceFold))
        XCTAssertFalse(model.isCollapsed(braceFold))
    }

    func testFoldRejectsRangesThatAreNotFoldable() {
        let text = "head {\n  body\n}\ntail"
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let bogus = FoldRange(location: 0, length: 1, kind: .braces)

        XCTAssertFalse(model.fold(bogus))
        XCTAssertFalse(model.toggle(bogus))
        XCTAssertTrue(model.collapsedRanges.isEmpty)
    }

    func testToggleFoldAtLine() {
        let text = "head {\n  body\n}\ntail"
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let braceFold = fold(open: "{", close: "}", in: text)

        XCTAssertEqual(model.foldableRange(startingAtLine: 1), braceFold)
        XCTAssertNil(model.foldableRange(startingAtLine: 2))
        XCTAssertNil(model.foldableRange(startingAtLine: 3))

        XCTAssertTrue(model.toggleFold(atLine: 1))
        XCTAssertTrue(model.isCollapsed(braceFold))
        XCTAssertTrue(model.toggleFold(atLine: 1))
        XCTAssertFalse(model.isCollapsed(braceFold))
        XCTAssertFalse(model.toggleFold(atLine: 2), "no fold starts on the body line")
    }

    func testFoldAllAndUnfoldAll() {
        let text = """
        if a {
            x
        }
        if b {
            y
        }
        """
        var model = FoldModel(text: text, definition: definition(brackets: allBrackets))

        XCTAssertEqual(model.foldableRanges.count, 2)
        XCTAssertEqual(model.foldAll(), 2)
        XCTAssertEqual(model.collapsedRanges.count, 2)
        XCTAssertTrue(model.foldableRanges.allSatisfy { model.isCollapsed($0) })

        XCTAssertEqual(model.foldAll(), 0, "nothing new to fold")
        XCTAssertEqual(model.unfoldAll(), 2)
        XCTAssertTrue(model.collapsedRanges.isEmpty)
        XCTAssertEqual(model.unfoldAll(), 0)
    }

    // MARK: - Fold levels

    /// A Python-style fixture: three brace-delimited blocks nested one inside
    /// the next, so their depths are exactly 1, 2 and 3.
    var nestedText: String {
        """
        function outer() {
            function inner() {
                if (flag) {
                    work();
                }
                return 1;
            }
            return 2;
        }
        """
    }

    func testFoldDepthsFollowContainment() {
        let model = FoldModel(text: nestedText, definition: definition(brackets: allBrackets))

        XCTAssertEqual(model.foldableRanges.count, 3)
        XCTAssertEqual(model.foldableRanges.map { model.depth(of: $0) }, [1, 2, 3])
        XCTAssertEqual(model.foldableRanges(atDepth: 1), [model.foldableRanges[0]])
        XCTAssertEqual(model.foldableRanges(atDepth: 2), [model.foldableRanges[1]])
        XCTAssertEqual(model.foldableRanges(atDepth: 3), [model.foldableRanges[2]])
        XCTAssertTrue(model.foldableRanges(atDepth: 4).isEmpty)
        XCTAssertTrue(model.foldableRanges(atDepth: 0).isEmpty)
    }

    func testDeeplyNestedFoldsComputeDepthInOnePass() {
        // A thousand nested braces: the depth pass must produce 1...N in model
        // order. The old O(folds²) pairwise containment count did ~1M
        // comparisons here; correctness is the point, but a non-linear
        // implementation would also make this visibly slow.
        let depth = 1_000
        let text = String(repeating: "{\n", count: depth)
            + String(repeating: "}\n", count: depth)
        let model = FoldModel(text: text, definition: definition(brackets: allBrackets))

        XCTAssertEqual(model.foldableRanges.count, depth)
        XCTAssertEqual(model.foldableRanges.map { model.depth(of: $0) },
                       Array(1...depth))
    }

    func testFoldStartLinesAreComputedInOnePass() {
        let text = "a {\n    b {\n        c\n    }\n}\nd {\n}\n"
        let model = FoldModel(text: text, definition: definition(brackets: allBrackets))

        XCTAssertEqual(model.foldableRanges.count, 3)
        // Fold starts land on lines 1 (outer), 2 (inner), 6 (sibling).
        XCTAssertEqual(model.foldableRanges.map { model.startingLine(of: $0) },
                       [1, 2, 6])
        // The precomputed mapping must agree with the direct line math it
        // replaces, for every fold.
        for fold in model.foldableRanges {
            XCTAssertEqual(model.startingLine(of: fold),
                           GutterGeometry.logicalLine(of: fold.location, in: text))
        }
    }
}
