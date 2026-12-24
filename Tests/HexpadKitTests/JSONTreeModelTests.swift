import XCTest
@testable import HexpadKit

final class JSONTreeModelTests: XCTestCase {

    func testValidObject() {
        let result = JSONTreeModel.parse("{\"a\":1}")
        XCTAssertEqual(result.status, .valid)
        XCTAssertEqual(result.root?.kind, .object)
        XCTAssertEqual(result.root?.children.count, 1)
        let child = result.root?.children[0]
        XCTAssertEqual(child?.label, "a")
        XCTAssertEqual(child?.kind, .number)
        XCTAssertEqual(child?.text, "1")
        XCTAssertEqual(child?.range, NSRange(location: 5, length: 1))
        XCTAssertEqual(result.root?.range, NSRange(location: 0, length: 7))
    }

    func testArrayLabels() {
        let result = JSONTreeModel.parse("[10,true]")
        XCTAssertEqual(result.status, .valid)
        XCTAssertEqual(result.root?.kind, .array)
        XCTAssertEqual(result.root?.children.count, 2)
        let first = result.root?.children[0]
        let second = result.root?.children[1]
        XCTAssertEqual(first?.label, "0")
        XCTAssertEqual(second?.label, "1")
        XCTAssertEqual(first?.kind, .number)
        XCTAssertEqual(second?.kind, .bool)
    }

    func testScalarRoot() {
        let result = JSONTreeModel.parse("42")
        XCTAssertEqual(result.status, .valid)
        let root = result.root
        XCTAssertEqual(root?.kind, .number)
        XCTAssertEqual(root?.text, "42")
        XCTAssertEqual(root?.range, NSRange(location: 0, length: 2))
    }

    func testRejectsJSON5() {
        let result = JSONTreeModel.parse("{a:1}")
        guard case .invalid = result.status else { XCTFail("Expected invalid status"); return }
    }

    func testTrailingContent() {
        let result = JSONTreeModel.parse("1 2")
        guard case .invalid = result.status else { XCTFail("Expected invalid status"); return }
    }

    func testTooLarge() {
        let big = String(repeating: " ", count: 2_000_001)
        let result = JSONTreeModel.parse(big)
        XCTAssertEqual(result.status, .tooLarge)
    }

    func testDeepNestingTruncated() {
        let text = String(repeating: "[", count: 257) + "1" + String(repeating: "]", count: 257)
        let result = JSONTreeModel.parse(text)
        XCTAssertTrue(result.isTruncated)
    }
}
