import XCTest
import AppKit
@testable import HexpadKit

extension DocumentModelTests {
    func testDirtyFlagTracksProgrammaticReplaceAndUndoRedo() {
        let doc = DocumentModel(text: "alpha")
        XCTAssertFalse(doc.unsavedChanges)

        doc.replaceAllText(with: "beta")
        XCTAssertTrue(doc.unsavedChanges)

        doc.undoManager.undo()
        XCTAssertEqual(doc.text, "alpha")
        XCTAssertFalse(doc.unsavedChanges, "undo back to the baseline is clean")

        doc.undoManager.redo()
        XCTAssertEqual(doc.text, "beta")
        XCTAssertTrue(doc.unsavedChanges)

        doc.setModified(false)
        XCTAssertFalse(doc.unsavedChanges)
    }

    func testSaveWritesThroughSymlinkAndKeepsLink() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-symlink-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("target.txt")
        let link = dir.appendingPathComponent("link.txt")
        try "old".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let doc = DocumentModel(text: "new", filePath: link)
        try doc.save()
        XCTAssertEqual(try link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink, true)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "new")
        XCTAssertEqual(doc.filePath, link)
    }
}
