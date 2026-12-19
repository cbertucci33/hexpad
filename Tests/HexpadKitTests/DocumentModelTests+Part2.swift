import XCTest
import AppKit
@testable import HexpadKit

extension DocumentModelTests {
    func testSessionDataCarriesSaveEncodingAndPendingConversion() throws {
        let doc = DocumentModel(text: "héllo", encoding: "UTF-8")
        try doc.convertEncoding(to: "UTF-16LE")

        let data = doc.toSessionData()

        XCTAssertEqual(data["encoding"] as? String, "UTF-8")
        XCTAssertEqual(data["saveEncoding"] as? String, "UTF-16LE")
        XCTAssertEqual(data["saveConversionPending"] as? Bool, true)

        let restored = try XCTUnwrap(DocumentModel.fromSessionData(data))
        XCTAssertEqual(restored.encoding, "UTF-8", "Convert to does not change the decode encoding")
        XCTAssertEqual(restored.saveEncoding, "UTF-16LE")
        XCTAssertTrue(restored.hasPendingSaveConversion)
        XCTAssertTrue(restored.unsavedChanges, "a pending conversion must survive the round trip")
    }

    func testLegacySessionWithoutConversionKeysHasNoPendingConversion() throws {
        // Exactly the shape sessions had before saveEncoding/keepsBOM existed.
        let legacy: [String: Any] = [
            "id": UUID().uuidString,
            "text": "legacy text",
            "name": "legacy.txt",
            "encoding": "Windows-1252",
            "eolType": "LF",
            "language": "Plain Text",
            "isModified": false
        ]

        let restored = try XCTUnwrap(DocumentModel.fromSessionData(legacy))

        XCTAssertEqual(restored.saveEncoding, "Windows-1252", "missing key falls back to the decode encoding")
        XCTAssertFalse(restored.hasPendingSaveConversion)
        XCTAssertFalse(restored.keepsBOM)
        XCTAssertFalse(restored.unsavedChanges)
    }

    func testSaveReEmitsUTF16LEBOM() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-bom-save-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let doc = DocumentModel(text: "hello", filePath: tmp, encoding: "UTF-16LE")
        doc.keepsBOM = true
        try doc.save()

        let saved = try Data(contentsOf: tmp)
        XCTAssertTrue(saved.starts(with: Data([0xFF, 0xFE])), "the BOM must be written back")
        XCTAssertEqual(String(data: EncodingDetective.strippingBOM(from: saved),
                              encoding: .utf16LittleEndian),
                       "hello")
        XCTAssertEqual(try doc.toSessionData()["keepsBOM"] as? Bool, true)
    }

    func testSaveDoesNotInventBOMWhenTheFileHadNone() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-no-bom-save-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let doc = DocumentModel(text: "hello", filePath: tmp, encoding: "UTF-16LE")
        XCTAssertFalse(doc.keepsBOM)
        try doc.save()

        let saved = try Data(contentsOf: tmp)
        XCTAssertEqual(saved, "hello".data(using: .utf16LittleEndian))
    }

    func testExternalChangeFlagIsClearedWhenTheBufferSettles() {
        let doc = DocumentModel(text: "draft")
        doc.noteExternalChange()
        XCTAssertTrue(doc.hasExternalChange)

        doc.setModified(false)

        XCTAssertFalse(doc.hasExternalChange, "settling the buffer resolves the conflict")
    }

    // MARK: - Per-document editor state (caret, scroll, wrap, zoom)

    func testEditorStateDefaultsOnFreshDocument() {
        let doc = DocumentModel(text: "hello")

        XCTAssertEqual(doc.caretRange, NSRange(location: 0, length: 0))
        XCTAssertEqual(doc.scrollOffset, .zero)
        XCTAssertFalse(doc.wordWrapEnabled)
        XCTAssertEqual(doc.zoomScale, 1.0)
        XCTAssertEqual(doc.editorState, DocumentEditorState())
    }

    func testEditorStateRoundTripsThroughSessionData() {
        let doc = DocumentModel(text: "one\ntwo\nthree")
        doc.caretRange = NSRange(location: 4, length: 3)
        doc.scrollOffset = CGPoint(x: 12.5, y: 240.75)
        doc.wordWrapEnabled = true
        doc.zoomScale = 1.4

        let data = doc.toSessionData()
        let restored = DocumentModel.fromSessionData(data)

        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.caretRange, NSRange(location: 4, length: 3))
        XCTAssertEqual(restored?.scrollOffset.x ?? -1, 12.5, accuracy: 0.0001)
        XCTAssertEqual(restored?.scrollOffset.y ?? -1, 240.75, accuracy: 0.0001)
        XCTAssertTrue(restored?.wordWrapEnabled ?? false)
        XCTAssertEqual(restored?.zoomScale ?? 0, 1.4, accuracy: 0.0001)
    }

    func testEditorStateRoundTripsForUntitledDocument() {
        let doc = DocumentModel()
        doc.text = "untitled draft"
        doc.caretRange = NSRange(location: 2, length: 0)
        doc.scrollOffset = CGPoint(x: 0, y: 33)
        doc.wordWrapEnabled = true
        doc.zoomScale = 0.8

        let restored = DocumentModel.fromSessionData(doc.toSessionData())

        XCTAssertNotNil(restored)
        XCTAssertTrue(restored?.isUntitled ?? false)
        XCTAssertEqual(restored?.text, "untitled draft")
        XCTAssertEqual(restored?.caretRange, NSRange(location: 2, length: 0))
        XCTAssertEqual(restored?.scrollOffset.y ?? -1, 33, accuracy: 0.0001)
        XCTAssertTrue(restored?.wordWrapEnabled ?? false)
        XCTAssertEqual(restored?.zoomScale ?? 0, 0.8, accuracy: 0.0001)
    }

    func testLegacySessionDataWithoutEditorStateUsesDefaults() {
        // Exactly the shape sessions had before this slice: no editorState key.
        let legacy: [String: Any] = [
            "id": UUID().uuidString,
            "text": "legacy text",
            "name": "legacy.txt",
            "encoding": "UTF-8",
            "eolType": "LF",
            "language": "Plain Text",
            "isModified": false
        ]

        let restored = DocumentModel.fromSessionData(legacy)

        XCTAssertNotNil(restored, "old session entries must still restore")
        XCTAssertEqual(restored?.text, "legacy text")
        XCTAssertEqual(restored?.editorState, DocumentEditorState.default)
        XCTAssertEqual(restored?.caretRange, NSRange(location: 0, length: 0))
        XCTAssertEqual(restored?.scrollOffset, CGPoint.zero)
        XCTAssertFalse(restored?.wordWrapEnabled ?? true)
        XCTAssertEqual(restored?.zoomScale ?? 0, 1.0)
    }

    func testPartialEditorStateUsesDefaultsForMissingKeys() {
        // Future/partial writers may supply only some fields; each missing key
        // falls back independently instead of discarding the whole state.
        let partial: [String: Any] = [
            "id": UUID().uuidString,
            "text": "partial",
            "name": "partial.txt",
            "encoding": "UTF-8",
            "eolType": "LF",
            "language": "Plain Text",
            "editorState": [
                "caretLocation": 3,
                "wordWrap": true
            ]
        ]

        let restored = DocumentModel.fromSessionData(partial)

        XCTAssertEqual(restored?.caretRange, NSRange(location: 3, length: 0))
        XCTAssertEqual(restored?.scrollOffset, CGPoint.zero)
        XCTAssertTrue(restored?.wordWrapEnabled ?? false)
        XCTAssertEqual(restored?.zoomScale ?? 0, 1.0)
    }

    func testEditorStateIsIndependentPerDocument() {
        let first = DocumentModel(text: "first document")
        let second = DocumentModel(text: "second document")
        first.caretRange = NSRange(location: 5, length: 1)
        first.scrollOffset = CGPoint(x: 0, y: 100)
        first.wordWrapEnabled = true
        first.zoomScale = 1.5

        second.caretRange = NSRange(location: 2, length: 0)
        second.scrollOffset = CGPoint(x: 10, y: 20)
        second.wordWrapEnabled = false
        second.zoomScale = 0.9

        XCTAssertNotEqual(first.editorState, second.editorState)

        let store = TabStore()
        store.addDocument(first)
        store.addDocument(second)
        let restored = TabStore.fromSessionData(store.toSessionData())

        XCTAssertEqual(restored.documents.count, 2)
        XCTAssertEqual(restored.documents[0].caretRange, NSRange(location: 5, length: 1))
        XCTAssertEqual(restored.documents[0].scrollOffset.y, 100, accuracy: 0.0001)
        XCTAssertTrue(restored.documents[0].wordWrapEnabled)
        XCTAssertEqual(restored.documents[0].zoomScale, 1.5, accuracy: 0.0001)

        XCTAssertEqual(restored.documents[1].caretRange, NSRange(location: 2, length: 0))
        XCTAssertEqual(restored.documents[1].scrollOffset, CGPoint(x: 10, y: 20))
        XCTAssertFalse(restored.documents[1].wordWrapEnabled)
        XCTAssertEqual(restored.documents[1].zoomScale, 0.9, accuracy: 0.0001)
    }

    // MARK: - Per-document fold state

    /// Five folds of mixed kinds, deliberately nested inside a surrounding
    /// brace fold, which is the real-world shape a session has to carry.
    func mixedFoldState(in text: String) -> (state: FoldState, folds: [FoldRange]) {
        let nsText = text as NSString
        let parensStart = nsText.range(of: "()").location
        let bracketsStart = nsText.range(of: "[1, 2]").location
        let commentStart = nsText.range(of: "/*").location
        let commentEnd = NSMaxRange(nsText.range(of: "*/"))

        let folds = [
            FoldRange(location: 0, length: nsText.length, kind: .braces),
            FoldRange(location: parensStart, length: 2, kind: .parentheses),
            FoldRange(location: bracketsStart, length: 6, kind: .brackets),
            FoldRange(location: commentStart,
                      length: commentEnd - commentStart,
                      kind: .blockComment),
            FoldRange(location: nsText.range(of: "// region").location,
                      length: ("// region" as NSString).length,
                      kind: .region)
        ]

        var state = FoldState()
        for fold in folds { state.insert(fold) }
        return (state, folds)
    }

    func testFoldStateDefaultsToEmptyOnFreshDocument() {
        let doc = DocumentModel(text: "hello")

        XCTAssertTrue(doc.foldState.isEmpty)
        XCTAssertEqual(doc.foldState, FoldState())
        XCTAssertEqual(doc.foldState.count, 0)
    }

    func testFoldStateRoundTripsThroughSessionData() {
        let text = """
        func outer() {
            let values = [1, 2]
            /* block
               comment */
            // region
        }
        """
        let doc = DocumentModel(text: text)
        let (state, folds) = mixedFoldState(in: text)
        doc.foldState = state

        let data = doc.toSessionData()
        let restored = DocumentModel.fromSessionData(data)

        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.foldState, state)
        XCTAssertEqual(restored?.foldState.count, folds.count)

        // FoldState equality ignores kind (FoldRange identity is its span), so
        // verify each kind survived the projection explicitly.
        let restoredFolds = restored?.foldState.collapsedRanges ?? []
        for fold in folds {
            XCTAssertTrue(restoredFolds.contains { $0.range == fold.range && $0.kind == fold.kind },
                          "missing \(fold.kind.rawValue) fold at \(fold.range)")
        }
    }
}
