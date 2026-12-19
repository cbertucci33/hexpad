import XCTest
@testable import HexpadKit

extension FoldModelTests {
    func testInnermostFoldableRangeMatchesDirectLineMathAtEveryCaret() {
        let text = nestedText
        let model = FoldModel(text: text, definition: definition(brackets: allBrackets))
        let length = (text as NSString).length

        for caret in -2...(length + 2) {
            let caretLine = GutterGeometry.logicalLine(of: max(0, caret), in: text)
            let expected = model.foldableRanges
                .filter { fold in
                    let firstLine = GutterGeometry.logicalLine(of: fold.location, in: text)
                    let lastLine = GutterGeometry.logicalLine(
                        of: max(fold.location, fold.upperBound - 1),
                        in: text
                    )
                    return firstLine <= caretLine && caretLine <= lastLine
                }
                .max { lhs, rhs in
                    let lhsDepth = model.depth(of: lhs) ?? 0
                    let rhsDepth = model.depth(of: rhs) ?? 0
                    if lhsDepth != rhsDepth { return lhsDepth < rhsDepth }
                    return lhs.length > rhs.length
                }

            XCTAssertEqual(model.innermostFoldableRange(containing: NSRange(location: max(0, caret),
                                                                          length: 0)),
                           expected,
                           "caret \(caret)")
        }
    }
}
