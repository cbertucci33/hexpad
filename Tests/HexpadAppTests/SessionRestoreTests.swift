import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// Fresh-eyes P2-9/P2-10 coverage: BOM-free buffers for UTF-16 files, the
/// external-change watcher's dirty-buffer path, and the session restore filter
/// for tabs whose file has disappeared.
final class SessionRestoreTests: XCTestCase {

    var testDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        testDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-session-restore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)
        SessionStore.overrideDirectory = testDir
        SessionStore.debounceInterval = 2.0
    }

    override func tearDownWithError() throws {
        SessionStore.cancelScheduledSave()
        SessionStore.overrideDirectory = nil
        if let testDir {
            try? FileManager.default.removeItem(at: testDir)
        }
        try super.tearDownWithError()
    }

    func makeController() -> (controller: MainWindowController, window: MainWindow) {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view // loadView + viewDidLoad; creates the first tab
        return (controller, window)
    }

    func toolsMenuItem(titled title: String) throws -> NSMenuItem {
        let menu = HexpadAppDelegate().buildMainMenu()
        let tools = try XCTUnwrap(menu.item(withTitle: "Tools")?.submenu)
        return try XCTUnwrap(tools.items.first { $0.title == title })
    }

    /// Sends the item's own action through NSApplication, exactly as a menu
    /// click does, instead of calling `toggleFileMonitoring` directly.
    @discardableResult
    func dispatchMenuAction(_ item: NSMenuItem,
                            to controller: MainWindowController) -> Bool {
        guard let action = item.action else { return false }
        return NSApp.sendAction(action, to: controller, from: item)
    }

    func utf16LEFile(named name: String, text: String) throws -> URL {
        let url = testDir.appendingPathComponent("\(name)-\(UUID().uuidString).txt")
        let body = try XCTUnwrap(text.data(using: .utf16LittleEndian))
        try (Data([0xFF, 0xFE]) + body).write(to: url)
        return url
    }

    // MARK: - P2-9: BOM handling on open/save

    func testUTF16LEFileWithBOMOpensAtFirstRealCharacterAndSavesBOMBack() throws {
        let text = "hello"
        let file = try utf16LEFile(named: "open-bom", text: text)
        let (controller, _) = makeController()

        controller.openFile(atPath: file.path)

        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        XCTAssertEqual(doc.text, text, "the buffer must start at the first real character")
        XCTAssertFalse(doc.text.hasPrefix("\u{FEFF}"), "no stray BOM in the buffer")
        XCTAssertEqual(doc.encoding, "UTF-16LE")
        XCTAssertTrue(doc.keepsBOM, "the BOM is remembered for the next save")

        doc.text = "hello world"
        try doc.save()

        let saved = try Data(contentsOf: file)
        XCTAssertTrue(saved.starts(with: Data([0xFF, 0xFE])), "the BOM must survive the save")
        XCTAssertEqual(String(data: EncodingDetective.strippingBOM(from: saved),
                              encoding: .utf16LittleEndian),
                       "hello world")
    }

    // MARK: - P2-8: external-change watcher

    func testExternalChangeToDirtyBufferKeepsEditsAndFlagsConflict() throws {
        let file = try utf16LEFile(named: "dirty-external", text: "original line\n")
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)

        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "local edit\n"

        // First pass records the watcher's mtime baseline.
        controller.checkExternalChanges()

        let external = try XCTUnwrap("external line\n".data(using: .utf16LittleEndian))
        try (Data([0xFF, 0xFE]) + external).write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )

        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "local edit\n", "the user's buffer must not be overwritten")
        XCTAssertTrue(doc.unsavedChanges)
        XCTAssertTrue(doc.hasExternalChange, "the conflict must be recorded, not silently dropped")
    }

    func testExternalChangeToCleanBufferReloadsAndStaysClean() throws {
        let file = try utf16LEFile(named: "clean-external", text: "original line\n")
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)

        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        controller.checkExternalChanges()

        let external = try XCTUnwrap("external line\n".data(using: .utf16LittleEndian))
        try (Data([0xFF, 0xFE]) + external).write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )

        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "external line\n", "a clean buffer follows the file on disk")
        XCTAssertFalse(doc.unsavedChanges)
        XCTAssertTrue(doc.keepsBOM, "the reloaded BOM state is recorded")
    }

    /// BUG 1 (P-10 follow-up): a watcher reload replaces the buffer without
    /// adding an undo step, but the old stack still holds closures that capture
    /// ranges from the pre-reload text. Applying one after the reload would
    /// silently edit the new buffer at stale offsets, so the reload must become
    /// a new undo baseline.
    func testExternalReloadAfterSaveClearsStaleUndoEntries() throws {
        let file = testDir.appendingPathComponent("stale-undo-\(UUID().uuidString).txt")
        try "original line\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        doc.text = "saved edit\n"
        try doc.save()
        XCTAssertTrue(doc.undoManager.canUndo,
                      "typing before the save leaves undo history to go stale")

        // Record the post-save watcher baseline.
        controller.checkExternalChanges()

        try "external line\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "external line\n")
        XCTAssertFalse(doc.undoManager.canUndo,
                       "a watcher reload must drop undo closures from the replaced buffer")
    }

    // MARK: - V19g: Monitoring mode (tail -f)

    /// Tail mode owns external changes: a dirty buffer follows the file instead
    /// of raising the save-time conflict alert.
    func testTailMonitoringAutoReloadsDirtyBufferAndSuppressesPrompt() throws {
        let file = testDir.appendingPathComponent("tail-dirty-\(UUID().uuidString).txt")
        try "original line\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        controller.setFileMonitoring(true, for: doc)
        doc.text = "local edit\n"
        XCTAssertTrue(doc.unsavedChanges)

        try "external line\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "external line\n", "tail mode follows the file even while dirty")
        XCTAssertFalse(doc.unsavedChanges, "the reload is the clean baseline")
        XCTAssertFalse(doc.hasExternalChange, "tail mode never leaves a pending conflict")

        var prompted = false
        controller.externalChangeResolver = { _ in
            prompted = true
            return .cancel
        }
        doc.noteExternalChange()
        let resolution = controller.externalChangeResolution(for: doc)
        XCTAssertFalse(prompted, "the changed-on-disk alert is suppressed while tailing")
        if case .saveAnyway = resolution {} else {
            XCTFail("tail mode should bypass the prompt, got \(resolution)")
        }
    }

    /// P-10: a tailed log is replaced on every append; each reload must not
    /// push a whole-buffer undo entry (memory would grow with file size ×
    /// appends). An explicit File > Reload stays undoable.
    func testTailReloadsDoNotGrowTheUndoStackButExplicitReloadDoes() throws {
        let file = testDir.appendingPathComponent("tail-undo-\(UUID().uuidString).txt")
        try "one\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        controller.setFileMonitoring(true, for: doc)
        // Register undo history before the watcher replaces the buffer: those
        // entries capture the old text and must be dropped by the reload.
        doc.text = "local edit\n"
        try doc.save()
        XCTAssertTrue(doc.undoManager.canUndo)

        try "one\ntwo\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "one\ntwo\n")
        XCTAssertFalse(doc.undoManager.canUndo,
                       "tail appends must not retain full-buffer undo entries")

        try "one\ntwo\nthree\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)],
            ofItemAtPath: file.path
        )
        controller.reloadActiveDocument(nil)

        XCTAssertEqual(doc.text, "one\ntwo\nthree\n")
        XCTAssertTrue(doc.undoManager.canUndo, "File > Reload stays one undo step")
    }

    /// P-09: a tail append shares the editor's storage, so it must not run a
    /// forced same-document rebind (fold/bookmark/hidden-line rebuilds plus an
    /// editor-state capture/apply) on every 0.5 s tick. `bookmarkBindCount` is
    /// the container's "full bookmark-model build" hook.
    func testTailAppendDoesNotRebindTheVisibleEditor() throws {
        let file = testDir.appendingPathComponent("tail-rebind-\(UUID().uuidString).txt")
        try "one\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let editor = try XCTUnwrap(controller.editorContainer)
        controller.setFileMonitoring(true, for: doc)
        let builds = editor.bookmarkBindCount

        try "one\ntwo\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "one\ntwo\n")
        XCTAssertEqual(editor.bookmarkBindCount, builds,
                       "a tail append must not force a same-document rebind")
    }

    /// Turning tail mode on records the current mtime, so an edit that landed
    /// before the toggle is not replayed as if it arrived while watching.
    func testEnablingTailMonitoringRecordsFreshBaseline() throws {
        let file = testDir.appendingPathComponent("tail-baseline-\(UUID().uuidString).txt")
        try "before\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        try "arrived before monitoring\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.setFileMonitoring(true, for: doc)
        controller.checkExternalChanges()

        XCTAssertEqual(doc.text, "before\n", "the enabling baseline absorbs the earlier edit")
    }

    /// A caret parked at the old end follows appended text; a caret elsewhere
    /// is left alone even though the viewport may be bottom-pinned.
    func testTailMonitoringFollowsEndOnlyWhenCaretWasAtTheEnd() throws {
        let file = testDir.appendingPathComponent("tail-follow-\(UUID().uuidString).txt")
        try "one\ntwo\n".write(to: file, atomically: true, encoding: .utf8)
        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        controller.setFileMonitoring(true, for: doc)

        // Bottom-pinned caret: it should move to the new end after the append.
        let oldLength = (doc.text as NSString).length
        textView.setSelectedRange(NSRange(location: oldLength, length: 0))
        try "one\ntwo\nthree\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 30)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()
        XCTAssertEqual(doc.text, "one\ntwo\nthree\n")
        XCTAssertEqual(textView.selectedRange.location, (doc.text as NSString).length)

        // Caret moved back into the buffer: the next append must not move it.
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        try "one\ntwo\nthree\nfour\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)],
            ofItemAtPath: file.path
        )
        controller.checkExternalChanges()
        XCTAssertEqual(doc.text, "one\ntwo\nthree\nfour\n")
        XCTAssertEqual(textView.selectedRange.location, 0, "a caret away from the tail stays put")
    }

    /// P-13: Tools > Monitor File must work through its real menu dispatch.
    /// Calling `setFileMonitoring` directly (as the older tests do) cannot catch
    /// a nil-targeted item wired to the wrong selector or a validation branch
    /// that never draws the checkmark.
}
