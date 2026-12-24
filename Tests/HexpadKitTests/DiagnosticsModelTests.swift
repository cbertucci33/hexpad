import XCTest
@testable import HexpadKit

final class DiagnosticsModelTests: XCTestCase {
    func testNormalizeSortsAndDedupes() {
        let input = [
            Diagnostic(range: NSRange(location: 10, length: 1), severity: .warning, message: "b", source: "x"),
            Diagnostic(range: NSRange(location: 2, length: 1), severity: .error, message: "a", source: "x"),
            Diagnostic(range: NSRange(location: 10, length: 1), severity: .warning, message: "b", source: "x")
        ]
        let normalized = DiagnosticsModel.normalize(input)
        XCTAssertEqual(normalized.count, 2)
        XCTAssertEqual(normalized[0].range.location, 2)
        XCTAssertEqual(normalized[1].range.location, 10)
    }

    func testNormalizeDropsInvalidRanges() {
        let input = [
            Diagnostic(range: NSRange(location: -1, length: 1), severity: .error, message: "x", source: "x"),
            Diagnostic(range: NSRange(location: 0, length: -1), severity: .error, message: "y", source: "x")
        ]
        let normalized = DiagnosticsModel.normalize(input)
        XCTAssertTrue(normalized.isEmpty)
    }

    func testDiagnosticsForLine() {
        let idx = LineIndex("abc\ndef\nghi")
        let items = [
            Diagnostic(range: NSRange(location: 1, length: 1), severity: .warning, message: "x", source: "csv"),
            Diagnostic(range: NSRange(location: 5, length: 1), severity: .warning, message: "y", source: "csv")
        ]
        XCTAssertEqual(DiagnosticsModel.diagnosticsForLine(1, in: items, lineIndex: idx).count, 1)
        XCTAssertEqual(DiagnosticsModel.diagnosticsForLine(2, in: items, lineIndex: idx).count, 1)
        XCTAssertTrue(DiagnosticsModel.diagnosticsForLine(4, in: items, lineIndex: idx).isEmpty)
    }

    func testParseIssues() {
        let issues = LinterOutputParser.parse("a.swift:10:5: bad thing\nb.swift:3: no col\n")
        XCTAssertEqual(issues.count, 2)
        XCTAssertEqual(issues[0].file, "a.swift")
        XCTAssertEqual(issues[0].line, 10)
        XCTAssertEqual(issues[0].column, 5)
        XCTAssertEqual(issues[0].message, "bad thing")
        XCTAssertEqual(issues[1].file, "b.swift")
        XCTAssertEqual(issues[1].line, 3)
        XCTAssertNil(issues[1].column)
        XCTAssertEqual(issues[1].message, "no col")
    }

    func testParseNoFile() {
        let issues = LinterOutputParser.parse("10:5: msg")
        XCTAssertEqual(issues.count, 1)
        XCTAssertNil(issues[0].file)
        XCTAssertEqual(issues[0].line, 10)
        XCTAssertEqual(issues[0].column, 5)
        XCTAssertEqual(issues[0].message, "msg")
    }

    func testParseGarbage() {
        let issues = LinterOutputParser.parse("garbage")
        XCTAssertTrue(issues.isEmpty)
    }

    func testParseMessageWithColon() {
        let issues = LinterOutputParser.parse("a.swift:1: boom: details")
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual(issues[0].file, "a.swift")
        XCTAssertEqual(issues[0].line, 1)
        XCTAssertNil(issues[0].column)
        XCTAssertEqual(issues[0].message, "boom: details")
    }

    func testParseCap() {
        let lines = Array(repeating: "a.swift:1: m", count: 600).joined(separator: "\n")
        let issues = LinterOutputParser.parse(lines)
        XCTAssertEqual(issues.count, 500)
    }
}
