import XCTest
import Foundation
@testable import HexpadKit

/// Coverage for `TextDiff.diff` (row kinds, line numbering, truncation cap).
final class TextDiffTests: XCTestCase {

    func testIdentical() {
        let model = TextDiff.diff(old: "a\nb", new: "a\nb")

        XCTAssertFalse(model.isTruncated)
        XCTAssertEqual(model.rows.count, 2)

        let first = model.rows[0]
        XCTAssertEqual(first.kind, .equal)
        XCTAssertEqual(first.oldLine, 1)
        XCTAssertEqual(first.newLine, 1)
        XCTAssertEqual(first.oldText, "a")
        XCTAssertEqual(first.newText, "a")

        let second = model.rows[1]
        XCTAssertEqual(second.kind, .equal)
        XCTAssertEqual(second.oldLine, 2)
        XCTAssertEqual(second.newLine, 2)
    }

    func testReplace() {
        let model = TextDiff.diff(old: "a\nb", new: "a\nc")

        XCTAssertEqual(model.rows.count, 2)

        let first = model.rows[0]
        XCTAssertEqual(first.kind, .equal)
        XCTAssertEqual(first.oldLine, 1)
        XCTAssertEqual(first.newLine, 1)
        XCTAssertEqual(first.oldText, "a")
        XCTAssertEqual(first.newText, "a")

        let second = model.rows[1]
        XCTAssertEqual(second.kind, .replace)
        XCTAssertEqual(second.oldLine, 2)
        XCTAssertEqual(second.newLine, 2)
        XCTAssertEqual(second.oldText, "b")
        XCTAssertEqual(second.newText, "c")
    }

    func testInsert() {
        let model = TextDiff.diff(old: "a\nb", new: "a\nx\nb")

        XCTAssertEqual(model.rows.count, 3)

        let equal1 = model.rows[0]
        XCTAssertEqual(equal1.kind, .equal)
        XCTAssertEqual(equal1.oldLine, 1)
        XCTAssertEqual(equal1.newLine, 1)

        let inserted = model.rows[1]
        XCTAssertEqual(inserted.kind, .insert)
        XCTAssertNil(inserted.oldLine)
        XCTAssertEqual(inserted.newLine, 2)
        XCTAssertEqual(inserted.oldText, nil)
        XCTAssertEqual(inserted.newText, "x")

        let equal2 = model.rows[2]
        XCTAssertEqual(equal2.kind, .equal)
        XCTAssertEqual(equal2.oldLine, 2)
        XCTAssertEqual(equal2.newLine, 3)
    }

    func testDelete() {
        let model = TextDiff.diff(old: "a\nx\nb", new: "a\nb")

        XCTAssertEqual(model.rows.count, 3)

        let equal1 = model.rows[0]
        XCTAssertEqual(equal1.kind, .equal)
        XCTAssertEqual(equal1.oldLine, 1)
        XCTAssertEqual(equal1.newLine, 1)

        let deleted = model.rows[1]
        XCTAssertEqual(deleted.kind, .delete)
        XCTAssertEqual(deleted.oldLine, 2)
        XCTAssertNil(deleted.newLine)
        XCTAssertEqual(deleted.oldText, "x")
        XCTAssertNil(deleted.newText)

        let equal2 = model.rows[2]
        XCTAssertEqual(equal2.kind, .equal)
        XCTAssertEqual(equal2.oldLine, 3)
        XCTAssertEqual(equal2.newLine, 2)
    }

    func testTrailingNewline() {
        let model = TextDiff.diff(old: "a\n", new: "a\n")

        XCTAssertEqual(model.rows.count, 2)

        let first = model.rows[0]
        XCTAssertEqual(first.kind, .equal)
        XCTAssertEqual(first.oldLine, 1)
        XCTAssertEqual(first.newLine, 1)
        XCTAssertEqual(first.oldText, "a")
        XCTAssertEqual(first.newText, "a")

        let second = model.rows[1]
        XCTAssertEqual(second.kind, .equal)
        XCTAssertEqual(second.oldLine, 2)
        XCTAssertEqual(second.newLine, 2)
        XCTAssertEqual(second.oldText, "")
        XCTAssertEqual(second.newText, "")
    }

    func testLineCap() {
        let big = String(repeating: "line\n", count: 20_001)
        let model = TextDiff.diff(old: big, new: "line")

        XCTAssertTrue(model.isTruncated)
        XCTAssertTrue(model.rows.isEmpty)
    }
}
