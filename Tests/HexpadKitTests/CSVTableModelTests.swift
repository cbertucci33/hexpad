import XCTest
@testable import HexpadKit

final class CSVTableModelTests: XCTestCase {

    func testSimpleParse() {
        let result = CSVTableModel.parse("a,b\n1,2\n", delimiter: ",")
        XCTAssertEqual(result.rows, [["a", "b"], ["1", "2"]])
        XCTAssertEqual(result.rowStartLines, [1, 2])
        XCTAssertEqual(result.columnCount, 2)
        XCTAssertFalse(result.isRowTruncated)
        XCTAssertFalse(result.isColumnTruncated)
        XCTAssertFalse(result.isCellTruncated)
        XCTAssertFalse(result.isSourceTooLarge)
        XCTAssertFalse(result.isQuoteUnterminated)
    }

    func testQuotedComma() {
        let result = CSVTableModel.parse("a,\"b,c\"\n", delimiter: ",")
        XCTAssertEqual(result.rows, [["a", "b,c"]])
    }

    func testEmbeddedNewlineAndDoubledQuote() {
        let newlineResult = CSVTableModel.parse("a,\"x\ny\"\n", delimiter: ",")
        XCTAssertEqual(newlineResult.rows, [["a", "x\ny"]])
        let doubledResult = CSVTableModel.parse("\"a\"\"b\"", delimiter: ",")
        XCTAssertEqual(doubledResult.rows, [["a\"b"]])
    }

    func testBlankLineIsEmptyRow() {
        let result = CSVTableModel.parse("a,b\n\nc,d\n", delimiter: ",")
        XCTAssertEqual(result.rows, [["a", "b"], [], ["c", "d"]])
    }

    func testTrailingNewlineNoPhantomRow() {
        let result = CSVTableModel.parse("a,b\n", delimiter: ",")
        XCTAssertEqual(result.rows, [["a", "b"]])
        XCTAssertEqual(result.rowStartLines, [1])
    }

    func testTSV() {
        let result = CSVTableModel.parse("a\tb\n", delimiter: "\t")
        XCTAssertEqual(result.rows, [["a", "b"]])
    }

    func testCRLF() {
        let result = CSVTableModel.parse("a,b\r\nc,d\r\n", delimiter: ",")
        XCTAssertEqual(result.rows, [["a", "b"], ["c", "d"]])
        XCTAssertEqual(result.rowStartLines, [1, 2])
    }

    func testColumnCap() {
        let source = (0..<101).map { "c\($0)" }.joined(separator: ",")
        let result = CSVTableModel.parse(source, delimiter: ",")
        XCTAssertEqual(result.rows[0].count, 100)
        XCTAssertTrue(result.isColumnTruncated)
    }

    func testCellCap() {
        let source = String(repeating: "a", count: 65537)
        let result = CSVTableModel.parse(source, delimiter: ",")
        XCTAssertEqual(result.rows[0].count, 1)
        XCTAssertEqual(result.rows[0][0].count, 65536)
        XCTAssertTrue(result.isCellTruncated)
    }

    func testRowCap() {
        let source = String(repeating: "a\n", count: 5001)
        let result = CSVTableModel.parse(source, delimiter: ",")
        XCTAssertEqual(result.rows.count, 5000)
        XCTAssertTrue(result.isRowTruncated)
    }

    func testSourceTooLarge() {
        let source = String(repeating: "a", count: 2_000_001)
        let result = CSVTableModel.parse(source, delimiter: ",")
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertTrue(result.isSourceTooLarge)
    }

    func testUnterminatedQuote() {
        let result = CSVTableModel.parse("a,\"bc", delimiter: ",")
        XCTAssertEqual(result.rows, [["a", "bc"]])
        XCTAssertTrue(result.isQuoteUnterminated)
    }
}
