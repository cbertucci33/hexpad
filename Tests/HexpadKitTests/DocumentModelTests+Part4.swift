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
}
