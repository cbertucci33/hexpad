import XCTest
import Foundation
@testable import HexpadKit

/// Coverage for `SnippetStore`: persistence round-trip, tolerance of a
/// missing/corrupt file, per-entry skipping of invalid entries, validation
/// limits, and the saved-list size cap.
final class SnippetStoreTests: XCTestCase {
    func testRoundTrip() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnippetStoreTests-\(UUID().uuidString)")
        SnippetStore.overrideDirectory = tmp
        defer {
            SnippetStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: tmp)
        }

        let original = [Snippet(title: "Title", trigger: "trg", body: "body")]
        try SnippetStore.save(original)
        XCTAssertEqual(SnippetStore.load(), original)
    }

    func testMissingFileReturnsEmpty() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnippetStoreTests-\(UUID().uuidString)")
        SnippetStore.overrideDirectory = tmp
        defer {
            SnippetStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: tmp)
        }

        XCTAssertEqual(SnippetStore.load(), [])
    }

    func testSkipsInvalidEntries() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnippetStoreTests-\(UUID().uuidString)")
        SnippetStore.overrideDirectory = tmp
        defer {
            SnippetStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: tmp)
        }

        let dir = SnippetStore.fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let payload = Data("""
        [{"title":"","trigger":"t","body":"b"},{"title":"Ok","trigger":"x","body":"y"}]
        """.utf8)
        try payload.write(to: SnippetStore.fileURL)

        XCTAssertEqual(
            SnippetStore.load(),
            [Snippet(title: "Ok", trigger: "x", body: "y")])
    }

    func testValidate() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnippetStoreTests-\(UUID().uuidString)")
        SnippetStore.overrideDirectory = tmp
        defer {
            SnippetStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: tmp)
        }

        XCTAssertNotNil(SnippetStore.validate(Snippet(title: "", trigger: "t", body: "b")))
        XCTAssertNotNil(SnippetStore.validate(Snippet(title: "x", trigger: "", body: "b")))
        XCTAssertNotNil(SnippetStore.validate(
            Snippet(title: "x", trigger: String(repeating: "a", count: 33), body: "b")))
        XCTAssertNotNil(SnippetStore.validate(
            Snippet(title: "x", trigger: "t", body: String(repeating: "a", count: 4097))))
        XCTAssertNil(SnippetStore.validate(Snippet(title: "T", trigger: "t", body: "b")))
    }

    func testTooManySnippets() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnippetStoreTests-\(UUID().uuidString)")
        SnippetStore.overrideDirectory = tmp
        defer {
            SnippetStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: tmp)
        }

        let many = Array(repeating: Snippet(title: "T", trigger: "t", body: "b"), count: 501)
        XCTAssertThrowsError(try SnippetStore.save(many)) { error in
            guard let storeError = error as? SnippetStoreError else {
                XCTFail("Expected SnippetStoreError")
                return
            }
            XCTAssertEqual(storeError, SnippetStoreError.tooManySnippets(count: 501, max: 500))
        }
    }
}
