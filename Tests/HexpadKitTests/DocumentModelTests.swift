import XCTest
import AppKit
@testable import HexpadKit

final class DocumentModelTests: XCTestCase {

    /// Attaches a real NSTextView to the document's storage the same way
    /// EditorContainer does, so tests exercise the shared buffer rather than a
    /// stand-in.
    func makeTextView(for doc: DocumentModel) -> NSTextView {
        let layoutManager = NSLayoutManager()
        doc.textStorage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 400, height: 400))
        layoutManager.addTextContainer(container)
        return NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400),
                          textContainer: container)
    }

    /// Simulates opening `url` the way the editor does: the buffer is
    /// normalized to LF-only, while the file's original line-ending style is
    /// recorded so the next save writes it back.
    func openDocumentKeepingFileEOL(at url: URL) throws -> DocumentModel {
        let data = try Data(contentsOf: url)
        let raw = try XCTUnwrap(String(data: data, encoding: .utf8))
        return DocumentModel(text: EOLDetective.converting(raw, to: "LF"),
                             filePath: url,
                             eolType: EOLDetective.detect(data))
    }

    func testInitialState() {
        let doc = DocumentModel(text: "hello")
        XCTAssertEqual(doc.text, "hello")
        XCTAssertTrue(doc.isUntitled)
        XCTAssertFalse(doc.unsavedChanges)
        XCTAssertEqual(doc.encoding, "UTF-8")
        XCTAssertEqual(doc.eolType, "LF")
        XCTAssertEqual(doc.language, "Plain Text")
    }

    func testModifiedState() {
        let doc = DocumentModel(text: "hello", filePath: URL(fileURLWithPath: "/tmp/test.txt"))
        doc.text = "world"
        XCTAssertTrue(doc.unsavedChanges)
        doc.setModified(false)
        XCTAssertFalse(doc.unsavedChanges)
    }

    // MARK: - Quit loses untitled edits / tab switch clears undo

    func testEditedFromEmptyUntitledReportsUnsaved() {
        let doc = DocumentModel()               // untitled, empty
        XCTAssertFalse(doc.unsavedChanges)
        doc.text = "typed without ever saving"  // the old `!isEmpty` guard
        XCTAssertTrue(doc.unsavedChanges)        // reported "clean" → lost work
    }

    func testEachDocumentHasOwnUndoManager() {
        let firstDocument = DocumentModel()
        let secondDocument = DocumentModel()
        XCTAssertFalse(firstDocument.undoManager === secondDocument.undoManager)
    }

    func testUndoStacksAreIsolatedPerDocument() {
        let firstDocument = DocumentModel()
        let secondDocument = DocumentModel()
        firstDocument.undoManager.registerUndo(withTarget: firstDocument) { _ in }
        XCTAssertTrue(firstDocument.undoManager.canUndo)
        XCTAssertFalse(secondDocument.undoManager.canUndo, "tab switch must not share/clobber stacks")
        secondDocument.undoManager.removeAllActions()
        XCTAssertTrue(firstDocument.undoManager.canUndo, "undoing in b cannot wipe a")
    }

    func testUntitledBufferSurvivesSessionRoundTrip() {
        let store = TabStore()
        let doc = DocumentModel()
        doc.text = "untitled draft"
        store.addDocument(doc)
        let restored = TabStore.fromSessionData(store.toSessionData())
        XCTAssertEqual(restored.documents.count, 1)
        XCTAssertEqual(restored.documents.first?.text, "untitled draft")
    }

    func testEOLConversion() {
        let doc = DocumentModel(text: "a\nb\nc")
        XCTAssertFalse(doc.isModified)

        doc.convertEOL(to: "CRLF")
        XCTAssertEqual(doc.text, "a\nb\nc", "the buffer must stay LF-only")
        XCTAssertEqual(doc.eolType, "CRLF")
        XCTAssertTrue(doc.isModified, "changing the save style must mark the document modified")

        doc.convertEOL(to: "LF")
        XCTAssertEqual(doc.text, "a\nb\nc")
        XCTAssertEqual(doc.eolType, "LF")
        XCTAssertTrue(doc.isModified)

        doc.convertEOL(to: "CR")
        XCTAssertEqual(doc.text, "a\nb\nc", "converting to CR must not put lone \\r into the buffer")
        XCTAssertEqual(doc.eolType, "CR")
        XCTAssertTrue(doc.isModified)
    }

    func testSessionRoundTrip() {
        let doc = DocumentModel(text: "test",
                                filePath: URL(fileURLWithPath: "/tmp/test.txt"),
                                encoding: "UTF-8",
                                eolType: "CRLF")
        doc.setLanguage("Python")

        let data = doc.toSessionData()
        let restored = DocumentModel.fromSessionData(data)

        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.text, "test")
        XCTAssertEqual(restored?.encoding, "UTF-8")
        XCTAssertEqual(restored?.eolType, "CRLF")
        XCTAssertEqual(restored?.language, "Python")
    }

    // MARK: - EOL detection and preservation

    func testInitialEOLDetectedFromText() {
        XCTAssertEqual(DocumentModel(text: "a\r\nb").eolType, "CRLF")
        XCTAssertEqual(DocumentModel(text: "a\nb").eolType, "LF")
        XCTAssertEqual(DocumentModel(text: "a\rb").eolType, "CR")
        XCTAssertEqual(DocumentModel(text: "").eolType, "LF", "empty documents use the LF default")
    }

    func testExplicitEOLTypeOverridesDetection() {
        let doc = DocumentModel(text: "a\r\nb", eolType: "CR")
        XCTAssertEqual(doc.eolType, "CR")
    }

    func testSavePreservesCRLF() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-eol-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        try "one\r\ntwo\r\n".write(to: tmp, atomically: true, encoding: .utf8)
        let onDisk = try String(contentsOf: tmp, encoding: .utf8)

        let doc = DocumentModel(text: onDisk, filePath: tmp)
        XCTAssertEqual(doc.eolType, "CRLF", "opening a CRLF file must record its style")

        // The editor buffer uses LF; saving must put CRLF back on disk.
        doc.text = "one\ntwo\nthree\n"
        try doc.save()

        let saved = try Data(contentsOf: tmp)
        XCTAssertEqual(saved, Data("one\r\ntwo\r\nthree\r\n".utf8))
    }

    func testSavePreservesCR() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-eol-cr-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        try "one\rtwo\r".write(to: tmp, atomically: true, encoding: .utf8)
        let onDisk = try String(contentsOf: tmp, encoding: .utf8)

        let doc = DocumentModel(text: onDisk, filePath: tmp)
        XCTAssertEqual(doc.eolType, "CR")

        doc.text = "one\ntwo\nthree\n"
        try doc.save()

        XCTAssertEqual(try Data(contentsOf: tmp), Data("one\rtwo\rthree\r".utf8))
    }

    /// Converting a CRLF document to LF must leave the LF-only buffer byte
    /// identical and only change the bytes written by save().
    func testConvertCRLFToLFThenSaveWritesLFWithLFBuffer() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-convert-eol-lf-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        try Data("one\r\ntwo\r\nthree\r\n".utf8).write(to: tmp)
        let doc = try openDocumentKeepingFileEOL(at: tmp)
        XCTAssertEqual(doc.eolType, "CRLF")
        XCTAssertEqual(doc.text, "one\ntwo\nthree\n", "the buffer is LF-only")
        XCTAssertFalse(doc.isModified)

        doc.convertEOL(to: "LF")
        XCTAssertEqual(doc.text, "one\ntwo\nthree\n", "convertEOL must not touch the buffer")
        XCTAssertEqual(doc.eolType, "LF")
        XCTAssertTrue(doc.isModified)

        doc.replaceCharacters(in: NSRange(location: 4, length: 3), with: "TWO")
        XCTAssertEqual(doc.text, "one\nTWO\nthree\n")
        try doc.save()

        XCTAssertEqual(try Data(contentsOf: tmp), Data("one\nTWO\nthree\n".utf8))
        XCTAssertFalse(doc.isModified)
    }

    /// The CR variant: the buffer stays LF-only, but save() writes lone CR
    /// bytes for a document converted to the classic-Mac style.
    func testConvertCRLFToCRThenSaveWritesCRWithLFBuffer() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-convert-eol-cr-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        try Data("one\r\ntwo\r\nthree\r\n".utf8).write(to: tmp)
        let doc = try openDocumentKeepingFileEOL(at: tmp)
        XCTAssertEqual(doc.eolType, "CRLF")
        XCTAssertEqual(doc.text, "one\ntwo\nthree\n")

        doc.convertEOL(to: "CR")
        XCTAssertEqual(doc.text, "one\ntwo\nthree\n", "the buffer must not gain lone \\r")
        XCTAssertEqual(doc.eolType, "CR")
        XCTAssertTrue(doc.isModified)

        doc.replaceCharacters(in: NSRange(location: 4, length: 3), with: "TWO")
        XCTAssertFalse(doc.text.contains("\r"), "line-based subsystems require LF-only text")
        try doc.save()

        XCTAssertEqual(try Data(contentsOf: tmp), Data("one\rTWO\rthree\r".utf8))
        XCTAssertEqual(doc.text, "one\nTWO\nthree\n", "saving must not rewrite the buffer")
        XCTAssertFalse(doc.isModified)
    }

    func testSessionWithoutFilePath() {
        let doc = DocumentModel(text: "untitled")
        let data = doc.toSessionData()
        let restored = DocumentModel.fromSessionData(data)
        XCTAssertNotNil(restored)
        XCTAssertNotNil(restored?.id)
    }

    // Saving ASCII-encoded text containing emoji must throw, not write an empty file.
    func testSaveASCIIWithEmojiThrows() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let doc = DocumentModel(text: "😀 hello", filePath: tmp, encoding: "ASCII")
        XCTAssertThrowsError(try doc.save()) { error in
            XCTAssert(error is DocumentError)
        }

        // save() must throw BEFORE writing: no file should exist at all.
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.path),
                       "save wrote a file despite unencodable text")
    }

    // isModified used to compare on-disk mtime, which typing never changes.
    func testFileBackedTypingMarksModified() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-isdirty-\(UUID().uuidString).txt")
        try "original".write(to: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let doc = DocumentModel(text: "original", filePath: tmp)
        XCTAssertFalse(doc.isModified)
        doc.text = "edited"
        XCTAssertTrue(doc.isModified, "typing in a saved file must mark it dirty")
        doc.setModified(false)
        XCTAssertFalse(doc.isModified)
    }

    // Paths with spaces must survive a session round trip (URL(string:) broke them).
}
