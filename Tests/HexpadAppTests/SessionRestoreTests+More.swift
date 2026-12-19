import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension SessionRestoreTests {
    func testMonitorFileMenuActionTogglesTailStateAndCheckmark() throws {
        let file = testDir.appendingPathComponent("monitor-menu-\(UUID().uuidString).txt")
        try "one\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let item = try toolsMenuItem(titled: "Monitor File")

        XCTAssertFalse(controller.isFileMonitoring(doc))
        XCTAssertTrue(controller.validateMenuItem(item),
                      "a file-backed document makes the toggle available")
        XCTAssertEqual(item.state, .off)

        XCTAssertTrue(dispatchMenuAction(item, to: controller))
        XCTAssertTrue(controller.isFileMonitoring(doc),
                      "the menu action enables tail-follow")
        XCTAssertTrue(controller.validateMenuItem(item))
        XCTAssertEqual(item.state, .on, "the checkmark follows the document's tail state")

        XCTAssertTrue(dispatchMenuAction(item, to: controller))
        XCTAssertFalse(controller.isFileMonitoring(doc),
                       "dispatching again turns tail-follow off")
        XCTAssertTrue(controller.validateMenuItem(item))
        XCTAssertEqual(item.state, .off)
    }

    /// P-14: the viewport-pinned half of the tail rule. A tall buffer scrolled
    /// up must not be treated as bottom-pinned, so an append leaves the clip
    /// where the user put it. The old rule compared `textView.frame.maxY` with
    /// the clip height; with the editor's `.height` autoresizing mask that frame
    /// could collapse to the viewport and every viewport looked pinned.
    func testTailAppendDoesNotScrollAScrolledUpViewport() throws {
        let file = testDir.appendingPathComponent("tail-scrollback-\(UUID().uuidString).txt")
        let original = String(repeating: "line\n", count: 2_000)
        try original.write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let editor = try XCTUnwrap(controller.editorContainer)
        let textView = try XCTUnwrap(controller.editorTextView)

        // Give the editor a real viewport and force a full layout so the clip
        // view can actually scroll through the tall buffer.
        editor.frame = NSRect(x: 0, y: 0, width: 800, height: 400)
        editor.layout()
        editor.textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))
        let clip = editor.scrollView.contentView
        clip.scroll(to: CGPoint(x: 0, y: 240))
        editor.scrollView.reflectScrolledClipView(clip)
        XCTAssertEqual(clip.bounds.origin.y, 240, accuracy: 1,
                       "fixture must actually be scrolled into the buffer")

        XCTAssertFalse(controller.isViewportAtDocumentEnd(doc),
                       "a scrolled-up viewport is not pinned to the document end")

        controller.setFileMonitoring(true, for: doc)
        try (original + "appended\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, original + "appended\n")
        XCTAssertFalse(controller.isViewportAtDocumentEnd(doc))
        XCTAssertEqual(clip.bounds.origin.y, 240, accuracy: 1,
                       "a tail append must not yank a user reading scrollback to the end")
    }

    /// P-15: cadence is 0.5 s while any document is tailed and 2.0 s otherwise;
    /// closing the last tailed document restores the slower poll.
    func testWatchCadenceFollowsTailedDocumentsAndRestoresOnLastClose() throws {
        let fileA = testDir.appendingPathComponent("cadence-a-\(UUID().uuidString).txt")
        let fileB = testDir.appendingPathComponent("cadence-b-\(UUID().uuidString).txt")
        try "a\n".write(to: fileA, atomically: true, encoding: .utf8)
        try "b\n".write(to: fileB, atomically: true, encoding: .utf8)

        let (controller, _) = makeController()
        controller.openFile(atPath: fileA.path)
        let docA = try XCTUnwrap(controller.tabStore.selectedDocument)
        XCTAssertEqual(controller.currentWatchInterval(), 2.0, accuracy: 0.0001,
                       "no tailed document keeps the ordinary watcher cadence")

        controller.setFileMonitoring(true, for: docA)
        XCTAssertEqual(controller.currentWatchInterval(), 0.5, accuracy: 0.0001,
                       "tail mode shortens the poll for live appends")

        controller.openFile(atPath: fileB.path)
        let docB = try XCTUnwrap(controller.tabStore.selectedDocument)
        controller.setFileMonitoring(true, for: docB)
        XCTAssertEqual(controller.currentWatchInterval(), 0.5, accuracy: 0.0001,
                       "two tailed documents still use the short cadence")

        controller.closeDocument(docA)
        XCTAssertEqual(controller.currentWatchInterval(), 0.5, accuracy: 0.0001,
                       "one remaining tailed document keeps the short cadence")

        controller.closeDocument(docB)
        XCTAssertFalse(controller.isFileMonitoring(docA))
        XCTAssertFalse(controller.isFileMonitoring(docB))
        XCTAssertEqual(controller.currentWatchInterval(), 2.0, accuracy: 0.0001,
                       "closing the last tailed document restores the ordinary cadence")
    }

    /// P-02: a non-empty selection is part of the parked state. The old
    /// restore path only handled zero-length carets, so every append collapsed
    /// the selection to the new end.
    func testTailMonitoringPreservesNonEmptySelectionThroughAppend() throws {
        let file = testDir.appendingPathComponent("tail-selection-\(UUID().uuidString).txt")
        try "one\ntwo\nthree\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        controller.setFileMonitoring(true, for: doc)
        let selection = NSRange(location: 4, length: 3) // "two"
        textView.setSelectedRange(selection)

        try "one\ntwo\nthree\nfour\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "one\ntwo\nthree\nfour\n")
        XCTAssertEqual(textView.selectedRange, selection,
                       "a non-empty selection must survive the tail reload")
    }

    /// P-04: log rotation can shrink a tailed file under a parked caret. The
    /// restore path must clamp into the new buffer instead of handing AppKit an
    /// out-of-range selection (NSRangeException).
    func testTailMonitoringClampsCaretWhenFileShrinks() throws {
        let file = testDir.appendingPathComponent("tail-shrink-\(UUID().uuidString).txt")
        try String(repeating: "0123456789", count: 300)
            .write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        controller.setFileMonitoring(true, for: doc)
        textView.setSelectedRange(NSRange(location: 1500, length: 0))

        try "short\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "short\n")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 6, length: 0),
                       "the parked caret clamps to the shrunken buffer")
    }

    // MARK: - P2-10: missing files and session scheduling

    func testMissingFileWithUnsavedChangesIsKeptAsDirtyTab() throws {
        let missingDirtyURL = testDir.appendingPathComponent("gone-\(UUID().uuidString).txt")
        let dirty = DocumentModel(text: "saved text", filePath: missingDirtyURL)
        dirty.text = "unsaved edits"
        XCTAssertTrue(dirty.unsavedChanges)

        // The same document after a session round trip: the baseline is
        // unreadable, so the whole buffer stays unsaved.
        let restoredDirty = try XCTUnwrap(DocumentModel.fromSessionData(dirty.toSessionData()))
        XCTAssertTrue(restoredDirty.unsavedChanges)

        let missingCleanURL = testDir.appendingPathComponent("also-gone-\(UUID().uuidString).txt")
        let clean = DocumentModel(text: "saved text", filePath: missingCleanURL)
        XCTAssertFalse(clean.unsavedChanges)

        let existingURL = testDir.appendingPathComponent("still-here-\(UUID().uuidString).txt")
        try Data("exists".utf8).write(to: existingURL)
        let existing = DocumentModel(text: "exists", filePath: existingURL)

        let untitled = DocumentModel(text: "draft")

        let kept = HexpadAppDelegate.restorableDocuments(
            from: [restoredDirty, clean, existing, untitled]
        )

        XCTAssertEqual(kept.map(\.id), [restoredDirty.id, clean.id, existing.id, untitled.id])
        XCTAssertNotNil(kept.first?.filePath,
                        "the original path is preserved so Save can re-create the file")
        XCTAssertEqual(kept.first?.text, "unsaved edits")
    }
}
