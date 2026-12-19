import XCTest
@testable import HexpadKit
import Foundation

extension SessionStoreTests {
    func testUTF16CleanBufferRestoresClean() throws {
        let file = testDir.appendingPathComponent("utf16-clean-\(UUID().uuidString).txt")
        let onDisk = "already saved\n"
        let bomData = Data([0xFF, 0xFE])
        let bodyData = try XCTUnwrap(onDisk.data(using: .utf16LittleEndian))
        try (bomData + bodyData).write(to: file)

        let doc = DocumentModel(text: onDisk, filePath: file, encoding: "UTF-16LE")
        doc.keepsBOM = true

        let store = TabStore()
        store.addDocument(doc)
        try SessionStore.save(store)

        let restored = try XCTUnwrap(SessionStore.restore()?.tabs.documents.first)
        XCTAssertFalse(restored.unsavedChanges, "an unchanged UTF-16 buffer restores clean")
        XCTAssertTrue(restored.keepsBOM, "BOM state survives the session")
    }

    // MARK: - R6: snapshots are taken on the caller's (main) thread

    /// The write queue must serialize only the snapshot built at schedule time.
    /// Editing the live model afterwards must not change what lands on disk —
    /// and `SessionStore` must never read the editor's `NSTextStorage` itself.
    func testScheduledSaveWritesCallerSnapshotNotLiveModels() throws {
        let doc = DocumentModel(text: "before")
        let store = TabStore()
        store.addDocument(doc)

        SessionStore.scheduleSave(store, after: 0.05)
        doc.replaceAllText(with: "after")

        let deadline = Date().addingTimeInterval(2)
        while SessionStore.hasPendingChanges && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        XCTAssertFalse(SessionStore.hasPendingChanges, "the scheduled save did not run")

        let restored = try XCTUnwrap(SessionStore.restore())
        XCTAssertEqual(restored.tabs.documents.first?.text, "before",
                       "the write must use the snapshot, not the live buffer")
    }

    /// The quit path hands SessionStore finished dictionaries; it writes them
    /// without needing a TabStore at all.
    func testSnapshotRoundTripsWithoutATabStore() throws {
        let doc = DocumentModel(text: "snapshot text")
        let snapshot = SessionStore.Snapshot(tabs: [doc.toSessionData()], selectedIndex: 0)
        try SessionStore.save(snapshot)

        let restored = try XCTUnwrap(SessionStore.restore())
        XCTAssertEqual(restored.tabs.documents.first?.text, "snapshot text")
        XCTAssertEqual(restored.selectedIndex, 0)
    }

    // MARK: - D2: lazy restore

    /// PERF D2: restore hands back metadata immediately and defers every
    /// NSTextStorage. Persisting the restored workspace must not force that
    /// deferred work either.
    func testRestoreDefersStorageAndSessionSaveDoesNotMaterialize() throws {
        let store = TabStore()
        store.addDocument(DocumentModel(text: "first"))
        store.addDocument(DocumentModel(text: "second"))
        try SessionStore.save(store)

        let restored = try XCTUnwrap(SessionStore.restore())
        let first = restored.tabs.documents[0]
        let second = restored.tabs.documents[1]
        XCTAssertFalse(first.isContentLoaded)
        XCTAssertFalse(second.isContentLoaded)

        // A session save after restore must reuse the pending text instead of
        // building the storage it was deliberately deferring.
        XCTAssertEqual(first.toSessionData()["text"] as? String, "first")
        XCTAssertFalse(first.isContentLoaded, "snapshotting materialized the buffer")
        XCTAssertFalse(second.isContentLoaded)

        XCTAssertEqual(first.text, "first")
        XCTAssertTrue(first.isContentLoaded, "reading text is the materialization point")
        XCTAssertFalse(second.isContentLoaded,
                       "one tab must not drag the rest of the session in with it")
    }

    /// A lazy restored dirty tab reports and preserves its dirty state without
    /// touching the file or building storage; the saved baseline is resolved on
    /// first use, exactly as the eager path did.
    func testRestoredDirtyBufferStaysDirtyBeforeMaterialization() throws {
        let file = testDir.appendingPathComponent("lazy-dirty-\(UUID().uuidString).txt")
        try "on disk\n".write(to: file, atomically: true, encoding: .utf8)

        let doc = DocumentModel(text: "on disk\n", filePath: file)
        doc.text = "unsaved edit\n"
        XCTAssertTrue(doc.unsavedChanges)
        let store = TabStore()
        store.addDocument(doc)
        try SessionStore.save(store)

        let restored = try XCTUnwrap(SessionStore.restore()?.tabs.documents.first)
        XCTAssertFalse(restored.isContentLoaded)
        XCTAssertTrue(restored.unsavedChanges,
                      "the persisted dirty flag is authoritative before hydration")

        XCTAssertEqual(restored.text, "unsaved edit\n")
        XCTAssertTrue(restored.isContentLoaded)
        XCTAssertTrue(restored.unsavedChanges,
                      "hydration must establish the disk baseline without clearing dirty")
    }
}
