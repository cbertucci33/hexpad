import XCTest
@testable import HexpadKit

final class TOMLValidatorTests: XCTestCase {
    func testValid() {
        let diagnostics = TOMLValidator.validate("a = 1")
        XCTAssertEqual(diagnostics.count, 0)
    }

    func testValidTable() {
        let diagnostics = TOMLValidator.validate("[table]\na = 1\n")
        XCTAssertEqual(diagnostics.count, 0)
    }

    func testInvalidTableHeader() {
        let diagnostics = TOMLValidator.validate("[a\n")
        XCTAssertTrue(diagnostics.contains { $0.message == "Invalid table header" })
    }

    func testMissingEquals() {
        let diagnostics = TOMLValidator.validate("a 1")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].message, "Expected '=' in key/value line")
        XCTAssertEqual(diagnostics[0].range, NSRange(location: 0, length: 3))
    }

    func testMissingKey() {
        let diagnostics = TOMLValidator.validate("= 1")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].message, "Missing key")
        XCTAssertEqual(diagnostics[0].range, NSRange(location: 0, length: 3))
    }

    func testUnterminatedString() {
        let diagnostics = TOMLValidator.validate("a = \"x")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].message, "Unterminated string")
        XCTAssertEqual(diagnostics[0].range, NSRange(location: 0, length: 6))
    }

    func testUnbalancedBrackets() {
        let diagnostics = TOMLValidator.validate("a = [1, 2")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].message, "Unbalanced brackets")
        XCTAssertEqual(diagnostics[0].range, NSRange(location: 0, length: 9))
    }
}
