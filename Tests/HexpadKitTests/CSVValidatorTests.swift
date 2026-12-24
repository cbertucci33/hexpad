import XCTest
@testable import HexpadKit

final class CSVValidatorTests: XCTestCase {
    func testValid() {
        let diagnostics = CSVValidator.validate("a,b\n1,2\n", delimiter: ",")
        XCTAssertEqual(diagnostics.count, 0)
    }

    func testWidthMismatch() {
        let diagnostics = CSVValidator.validate("a,b\n1\n", delimiter: ",")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].severity, .warning)
        XCTAssertEqual(diagnostics[0].range, NSRange(location: 4, length: 1))
        XCTAssertEqual(diagnostics[0].message, "Row has 1 columns; header has 2")
    }

    func testUnterminatedQuote() {
        let diagnostics = CSVValidator.validate("a,\"bc", delimiter: ",")
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].severity, .error)
        XCTAssertEqual(diagnostics[0].range, NSRange(location: 5, length: 0))
        XCTAssertEqual(diagnostics[0].message, "Unterminated quoted field")
    }

    func testSourceTooLarge() {
        let source = String(repeating: "a", count: 2_000_001)
        let diagnostics = CSVValidator.validate(source, delimiter: ",")
        XCTAssertEqual(diagnostics.count, 0)
    }
}
