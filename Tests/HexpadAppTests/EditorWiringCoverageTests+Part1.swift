import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension EditorWiringCoverageTests {
    func testMinimapToggleShowsAndHides() {
        let (editor, document) = makeEditor("a\nb\nc")
        _ = document
        editor.setMinimapVisible(false)
        editor.layout()
        XCTAssertTrue(editor.minimap.isHidden)
        XCTAssertEqual(editor.minimap.frame.width, 0, accuracy: 0.5)

        editor.setMinimapVisible(true)
        editor.layout()
        XCTAssertFalse(editor.minimap.isHidden)
        XCTAssertGreaterThan(editor.minimap.frame.width, 0)
        XCTAssertTrue(editor.minimap.isDocumentMapVisible)

        editor.setMinimapVisible(false)
        editor.layout()
        XCTAssertTrue(editor.minimap.isHidden)
    }

    func testMinimapViewportTracksScroll() {
        let (editor, document) = makeEditor((1...200).map(String.init).joined(separator: "\n"))
        _ = document
        editor.setMinimapVisible(true)
        editor.layout()

        editor.minimap.scroll(toMinimapY: editor.minimap.bounds.height)
        let after = editor.scrollView.contentView.bounds.origin.y
        XCTAssertGreaterThan(after, 0, "scrolling minimap moves the editor")
    }

    func testMinimapDrawSmallDirtyRectDoesNotRepaintWholeMap() throws {
        let editor = EditorContainer()
        editor.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        editor.setMinimapVisible(true)
        let document = DocumentModel(text: (1...40).map { "let x\($0) = \($0)" }.joined(separator: "\n"))
        editor.bind(to: document)
        editor.layout()

        let minimap = editor.minimap
        XCTAssertFalse(minimap.isHidden)

        let width = Int(editor.bounds.width)
        let height = Int(editor.bounds.height)
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil,
                                                 pixelsWide: width,
                                                 pixelsHigh: height,
                                                 bitsPerSample: 8,
                                                 samplesPerPixel: 4,
                                                 hasAlpha: true,
                                                 isPlanar: false,
                                                 colorSpaceName: .deviceRGB,
                                                 bytesPerRow: width * 4,
                                                 bitsPerPixel: 32))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context

        NSColor.magenta.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let dirtyHeight: CGFloat = 20
        context.cgContext.saveGState()
        context.cgContext.translateBy(x: minimap.frame.minX, y: minimap.frame.minY)
        minimap.draw(NSRect(x: 0, y: 0, width: minimap.frame.width, height: dirtyHeight))
        context.cgContext.restoreGState()

        NSGraphicsContext.restoreGraphicsState()

        let checkY = Int(dirtyHeight) + 50
        guard checkY < height else { return }
        let sampleX = Int(minimap.frame.minX) + 5
        if let color = rep.colorAt(x: sampleX, y: checkY)?.usingColorSpace(.deviceRGB) {
            let isSentinel = color.redComponent > 0.9 && color.greenComponent < 0.2 && color.blueComponent > 0.9
            XCTAssertTrue(isSentinel, "a small dirty rect must not repaint the whole minimap")
        }
    }

    func testMinimapClickToNavigate() {
        let (editor, document) = makeEditor((1...20).map(String.init).joined(separator: "\n"))
        _ = document
        editor.setMinimapVisible(true)
        editor.layout()

        editor.minimap.scroll(toMinimapY: editor.minimap.bounds.midY)
        let originAfter = editor.scrollView.contentView.bounds.origin.y
        XCTAssertGreaterThanOrEqual(originAfter, 0)
        XCTAssertTrue(originAfter.isFinite)
    }

    func testTokenStyleStyledRangesRemapOnEdit() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: "alpha beta alpha")
        let textView = controller.allPanes[0].editor.textView
        textView.setSelectedRange(NSRange(location: 0, length: 5))

        XCTAssertTrue(controller.performCommand(identifier: "style-all-occurrences-1"))
        XCTAssertEqual(doc.editorState.tokenStyleState.ranges(for: 1).map(\.location), [0, 11])

        doc.replaceCharacters(in: NSRange(location: 0, length: 0), with: "xx ")
        XCTAssertEqual(doc.editorState.tokenStyleState.ranges(for: 1).map(\.location), [3, 14],
                       "styled ranges remap on edit")
        XCTAssertEqual(textView.tokenStyleState.ranges(for: 1).map(\.location), [3, 14],
                       "text view re-applies remapped styles")
    }

    func testTokenStyleClearAndClearAll() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: "alpha beta alpha")
        let textView = controller.allPanes[0].editor.textView
        textView.setSelectedRange(NSRange(location: 0, length: 5))

        XCTAssertTrue(controller.performCommand(identifier: "style-all-occurrences-2"))
        XCTAssertFalse(doc.editorState.tokenStyleState.isEmpty)

        XCTAssertTrue(controller.performCommand(identifier: "clear-style-2"))
        XCTAssertTrue(doc.editorState.tokenStyleState.ranges(for: 2).isEmpty)

        textView.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(controller.performCommand(identifier: "style-all-occurrences-3"))
        XCTAssertTrue(controller.performCommand(identifier: "clear-style-all"))
        XCTAssertTrue(doc.editorState.tokenStyleState.isEmpty)
        XCTAssertTrue(textView.tokenStyleState.isEmpty)
    }

    // MARK: - Incremental line index

    /// The container's cached line index is spliced from the storage edit
    /// notification, not rebuilt with a full-buffer scan. `LineIndex.updating`
    /// reports how many line starts it rescanned, so a positive, small count is
    /// the seam proving the fast path ran (a full `LineIndex(_:)` leaves it 0).
    func testLineIndexSplicesEditsInsteadOfRescanningTheDocument() {
        let text = (1...2_000).map { "line \($0)" }.joined(separator: "\n")
        let document = DocumentModel(text: text)
        let editor = EditorContainer()
        editor.bind(to: document)

        let initial = editor.lineIndex
        XCTAssertEqual(initial?.lastUpdateScannedLineCount, 0,
                       "the first request builds the index with a full scan")

        // Insert a line ahead of everything; the cached offsets and line starts
        // both move, so a stale index would report the wrong line.
        document.replaceCharacters(in: NSRange(location: 0, length: 0), with: "zero\n")

        let updated = editor.lineIndex
        XCTAssertEqual(updated?.lineStarts, LineIndex(document.text).lineStarts,
                       "the spliced index must agree with a fresh scan")
        XCTAssertGreaterThan(updated?.lastUpdateScannedLineCount ?? 0, 0,
                            "the edit was spliced, not rescanned")
        XCTAssertLessThan(updated?.lastUpdateScannedLineCount ?? Int.max, 10,
                          "only the edited line band should be rescanned")
    }

    func testLineIndexSplicesSameLengthEditThatMovesALineBoundary() {
        let document = DocumentModel(text: "abcd")
        let editor = EditorContainer()
        editor.bind(to: document)
        _ = editor.lineIndex

        // Same UTF-16 length, but the LF moves the line boundary one slot left.
        // A length-only cache guard could not catch this; the recorded edit does.
        document.replaceCharacters(in: NSRange(location: 2, length: 1), with: "\n")

        let updated = editor.lineIndex
        XCTAssertEqual(updated?.lineStarts, LineIndex("ab\nd").lineStarts)
        XCTAssertGreaterThan(updated?.lastUpdateScannedLineCount ?? 0, 0)
    }
}

// MARK: - Per-document syntax-highlight cache (Lane B D3)

/// The split-view scroll-sync regression: alternating between two panes must
/// keep each document's token store and painted band, not reset the shared one.
