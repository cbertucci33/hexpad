import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension SessionRestoreTests {
    func testDocumentChangeNotificationsScheduleASessionWrite() throws {
        let (controller, _) = makeController()
        SessionStore.cancelScheduledSave()
        XCTAssertFalse(SessionStore.hasPendingChanges)

        // The notice every save/command/conversion path posts. The snapshot
        // build is debounced, but the pending state is marked immediately so
        // callers can still observe a write is coming.
        NotificationCenter.default.post(
            name: NSNotification.Name("DocumentModifiedDidChange"),
            object: nil
        )
        XCTAssertTrue(SessionStore.hasPendingChanges)

        // Typing goes through the model notice republished by textDidChange.
        SessionStore.cancelScheduledSave()
        let textView = try XCTUnwrap(controller.editorTextView)
        textView.insertText("typed", replacementRange: textView.selectedRange)
        XCTAssertTrue(SessionStore.hasPendingChanges)
    }

    // MARK: - R1: Move to Other View into an empty group

    /// Acceptance gate for the split-view crash: inserting the tab selects it
    /// in the receiving store *before* focus moves there. Chrome used to
    /// highlight the new document into the empty pane's unbound storage, which
    /// raised NSRangeException. Binding must land first.
    func testMoveToOtherViewIntoEmptyGroupBindsBeforeHighlighting() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        // Long enough that highlighting it against an empty storage would be a
        // guaranteed out-of-bounds attribute set.
        doc.text = String(repeating: "let value = 1\n", count: 200)

        controller.openSplitView()
        XCTAssertTrue(controller.isSplitViewOpen)
        XCTAssertEqual(controller.tabStore.count, 1, "group 2 starts empty")

        controller.moveToOtherView(nil)

        // The move focuses group 2; its store holds the moved document only if
        // focus followed.
        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === doc)

        let textView = try XCTUnwrap(controller.editorTextView)
        XCTAssertTrue(textView.textStorage === doc.textStorage,
                      "the moved document must be bound before focus chrome runs")
        XCTAssertEqual(textView.string, doc.text)
        XCTAssertNotNil(doc.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil),
                        "chrome/highlighting ran against the bound buffer")
    }

    // MARK: - R2: one file, one document across split groups

    func testOpeningFileAlreadyOpenInOtherGroupFocusesExistingTab() throws {
        let file = testDir.appendingPathComponent("shared-\(UUID().uuidString).txt")
        try "shared text\n".write(to: file, atomically: true, encoding: .utf8)

        let (controller, _) = makeController()
        controller.openFile(atPath: file.path)
        let opened = try XCTUnwrap(controller.tabStore.selectedDocument)
        XCTAssertEqual(opened.filePath?.path, file.path)

        controller.openSplitView()
        controller.moveToOtherView(nil)
        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === opened)

        // Focus group 1, which holds only the original untitled tab.
        controller.focusGroup(.primary)
        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertNil(controller.tabStore.selectedDocument?.filePath)

        controller.openFile(atPath: file.path)

        // Dedupe found the tab in group 2: no second DocumentModel for the same
        // path, and focus followed the existing tab instead of opening here.
        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertTrue(controller.tabStore.selectedDocument === opened)

        controller.focusGroup(.primary)
        XCTAssertEqual(controller.tabStore.count, 1, "group 1 must not gain a duplicate tab")
        XCTAssertNil(controller.tabStore.selectedDocument?.filePath)
    }

    // MARK: - P16e: Save All

    func testSaveAllSavesDirtyFileBackedDocumentsInBothGroups() throws {
        let primaryURL = testDir.appendingPathComponent("save-all-primary.txt")
        let secondaryURL = testDir.appendingPathComponent("save-all-secondary.txt")
        try "original\n".write(to: primaryURL, atomically: true, encoding: .utf8)
        try "original\n".write(to: secondaryURL, atomically: true, encoding: .utf8)

        let (controller, _) = makeController()
        controller.openSplitView()

        let primaryDoc = DocumentModel(text: "original\n", filePath: primaryURL)
        primaryDoc.text = "primary edit\n"
        let secondaryDoc = DocumentModel(text: "original\n", filePath: secondaryURL)
        secondaryDoc.text = "secondary edit\n"
        // NOTE: Save All now prompts Save As for UNTITLED dirty docs (N++
        // parity, Wave 1 lane 1A) — a modal NSSavePanel, which would hang this
        // headless run, so untitled docs are exercised by the URL-core test in
        // DataLossFixTests instead. This test pins the file-backed sweep only.

        controller.tabStore.documents = [primaryDoc]
        let secondaryStore = try XCTUnwrap(
            controller.allPanes.first { $0.group == .secondary }?.tabStore
        )
        secondaryStore.addDocument(secondaryDoc)

        XCTAssertTrue(primaryDoc.unsavedChanges)
        XCTAssertTrue(secondaryDoc.unsavedChanges)

        controller.saveAllDocuments()

        XCTAssertEqual(try String(contentsOf: primaryURL, encoding: .utf8), "primary edit\n")
        XCTAssertEqual(try String(contentsOf: secondaryURL, encoding: .utf8), "secondary edit\n")
        XCTAssertFalse(primaryDoc.unsavedChanges)
        XCTAssertFalse(secondaryDoc.unsavedChanges)
    }

    // MARK: - D2: lazy session restore

    /// PERF D2: startup restore must materialize the selected tab and nothing
    /// else. Every restored tab already has its metadata (name, path, dirty
    /// flag, order), which is all the tab bar and `restorableDocuments` read.
    func testStartupRestoreMaterializesOnlyTheSelectedTab() throws {
        let store = TabStore()
        for index in 0..<5 {
            store.addDocument(DocumentModel(text: "tab \(index)\n"))
        }
        store.selectDocument(at: 3)
        try SessionStore.save(store)

        let (controller, _) = makeController()
        let delegate = HexpadAppDelegate()
        delegate.restoreSessionForTest(into: controller)

        XCTAssertEqual(controller.tabStore.count, 5, "order and count survive the restore")
        XCTAssertEqual(controller.tabStore.selectedIndex, 3)
        let documents = controller.tabStore.documents
        XCTAssertTrue(documents[3].isContentLoaded,
                      "the selected tab must be ready for the first frame")
        for index in [0, 1, 2, 4] {
            XCTAssertFalse(documents[index].isContentLoaded,
                           "tab \(index) must wait until it is first displayed")
        }

        // Displaying another tab materializes exactly that tab.
        controller.selectTab(at: 1)
        XCTAssertTrue(documents[1].isContentLoaded)
        XCTAssertFalse(documents[0].isContentLoaded,
                       "a tab switch must not materialize unrelated tabs")
        XCTAssertEqual(documents[1].text, "tab 1\n")
        XCTAssertEqual(controller.editorTextView?.string, "tab 1\n")
    }

    /// Missing file tabs are kept as placeholders now. Review shape:
    /// [missing, A, B] with index 1 restores all three and still selects A.
    func testRestoreFollowsSavedSelectionWhenAnEarlierTabIsDropped() throws {
        let missingURL = testDir.appendingPathComponent("missing-\(UUID().uuidString).txt")
        let missing = DocumentModel(text: "gone", filePath: missingURL)
        let firstDocument = DocumentModel(text: "A")
        firstDocument.name = "A"
        let secondDocument = DocumentModel(text: "B")
        secondDocument.name = "B"

        let store = TabStore()
        store.addDocument(missing)
        store.addDocument(firstDocument)
        store.addDocument(secondDocument)
        store.selectDocument(at: 1)
        try SessionStore.save(store)

        let (controller, _) = makeController()
        let delegate = HexpadAppDelegate()
        delegate.restoreSessionForTest(into: controller)

        XCTAssertEqual(controller.tabStore.count, 3, "the missing file tab stays as a placeholder")
        XCTAssertEqual(controller.tabStore.documents.map(\.name),
                       [missing.name, "A", "B"])
        XCTAssertEqual(controller.tabStore.selectedIndex, 1)
        XCTAssertEqual(controller.tabStore.selectedDocument?.name, "A",
                       "the saved selection follows the document, not its old index")
    }
}
