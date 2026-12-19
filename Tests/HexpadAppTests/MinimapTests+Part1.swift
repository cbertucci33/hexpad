import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MinimapTests {
    func testSingleLineEditRecomputesOnlyThatRow() throws {
        let text = "let a = 1\nlet b = 2\nlet c = 3\nlet d = 4\nlet e = 5"
        let document = DocumentModel(text: text)
        document.setLanguage(Language.swift.rawValue)
        let editor = EditorContainer()
        editor.bind(to: document)

        let before = try XCTUnwrap(editor.minimap.lineModel)
        // Grow the number literal on the third line: its width changes, while
        // rows outside the edited band (plus one line of context) are untouched.
        document.replaceCharacters(in: NSRange(location: 28, length: 1),
                                   with: "3333")
        editor.minimap.rebuildModelNow()

        let after = try XCTUnwrap(editor.minimap.lineModel)
        XCTAssertEqual(after.lines.count, before.lines.count)
        XCTAssertEqual(after.lines[0], before.lines[0])
        XCTAssertNotEqual(after.lines[2], before.lines[2],
                          "the edited row was recomputed")
        XCTAssertEqual(after.lines[3], before.lines[3])
        XCTAssertEqual(after.lines[4], before.lines[4],
                       "rows outside the edited band keep their cached model")
        XCTAssertEqual(after.lineRanges[0], before.lineRanges[0])
        XCTAssertEqual(after.lineRanges[4].length, before.lineRanges[4].length,
                       "only the character offsets of later rows shift with the edit")
        XCTAssertEqual(after.lineRanges[4].location, before.lineRanges[4].location + 3)
    }

    func testInsertingALineRenumbersPreservedRowsFromTheCache() throws {
        let document = DocumentModel(text: "let a = 1\nlet b = 2\nlet c = 3")
        document.setLanguage(Language.swift.rawValue)
        let editor = EditorContainer()
        editor.bind(to: document)

        let before = try XCTUnwrap(editor.minimap.lineModel)
        // Split the second line with a newline: line 3 keeps its content but
        // moves down one row.
        document.replaceCharacters(in: NSRange(location: 18, length: 0), with: "\n")
        editor.minimap.rebuildModelNow()

        let after = try XCTUnwrap(editor.minimap.lineModel)
        XCTAssertEqual(after.lines.count, before.lines.count + 1)
        XCTAssertEqual(after.lines[after.lines.count - 1].line,
                       before.lines[before.lines.count - 1].line + 1)
        XCTAssertEqual(after.lines[after.lines.count - 1].type,
                       before.lines[before.lines.count - 1].type,
                       "the trailing row was shifted, not re-tokenized away")
    }

    func testRebindUsesTheNewlySelectedLanguage() {
        let document = DocumentModel(text: "// note")
        document.setLanguage(Language.plain.rawValue)
        let editor = EditorContainer()
        editor.bind(to: document)

        XCTAssertEqual(editor.minimap.lineModel?.lines.first?.type, .plain)

        document.setLanguage(Language.swift.rawValue)
        editor.bind(to: document)

        XCTAssertEqual(editor.minimap.lineModel?.lines.first?.type, .comment,
                       "rebinding after a language change re-tokenizes the minimap")
    }

    // MARK: - Overlay geometry is scan-free

    /// The cached line ranges are the only source of overlay line numbers, so
    /// they must agree with `GutterGeometry` at every offset (including LF
    /// positions, CRs, astral characters and out-of-range probes).
    func testCachedLineRangesMatchGutterGeometryAtEveryOffset() {
        let cases = [
            "",
            "a",
            "a\n",
            "\n\n\n",
            "one\ntwo\nthree",
            "a😀b\ncafé\r\n𝄞x",
            "// note\n\nlet a = 1\n"
        ]

        for text in cases {
            let model = MinimapLineModel.compute(text: text, language: .plain)
            let length = (text as NSString).length
            for offset in -2...(length + 2) {
                XCTAssertEqual(
                    MinimapGeometry.logicalLine(of: offset,
                                                lineRanges: model.lineRanges,
                                                textLength: model.textLength),
                    GutterGeometry.logicalLine(of: offset, in: text),
                    "text=\(String(reflecting: text)) offset=\(offset)"
                )
            }
        }
    }

    /// A visible map resolves the viewport and caret overlays from its cached
    /// line ranges. Scroll, resize and caret frames must not fall back to a
    /// whole-buffer line scan (`overlayFullTextScanCount` is the seam).
    func testVisibleMapOverlayFramesDoNotRescanTheDocument() {
        let text = (1...400).map { "let value\($0) = \($0)" }.joined(separator: "\n")
        let document = DocumentModel(text: text)
        document.setLanguage(Language.swift.rawValue)

        let editor = EditorContainer()
        editor.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        editor.bind(to: document)
        editor.setMinimapVisible(true)
        editor.layout()

        let minimap = editor.minimap
        XCTAssertFalse(minimap.isHidden)

        // One overlay frame to let any lazy model build happen, then sample.
        minimap.setFrameSize(NSSize(width: MinimapView.width, height: 400))
        let scans = minimap.overlayFullTextScanCount
        XCTAssertEqual(scans, 0, "a bound model must answer overlay line math without a scan")

        let length = (text as NSString).length
        for step in 0..<20 {
            let caret = (step * 97) % max(1, length)
            editor.textView.setSelectedRange(NSRange(location: caret, length: 0))
            minimap.setFrameSize(NSSize(width: MinimapView.width,
                                        height: 400 + CGFloat(step % 5)))
        }

        XCTAssertEqual(minimap.overlayFullTextScanCount, scans,
                       "scroll/resize/caret frames must stay binary-search only")
    }
}
