import XCTest
@testable import HexpadKit

/// Tests for ``CommandLineOptions.parse(_:)`` and ``CommandLineOptions.usage``.
final class CommandLineOptionsTests: XCTestCase {

    // MARK: - parse: all flags and file arguments

    func testParseAllFlagsAndFileArguments() {
        let o = CommandLineOptions.parse(["hexpad", "-l", "42", "-c", "7", "-ro", "-nosession", "-openSession", "/tmp/s.session", "a.swift", "b.txt"])
        XCTAssertEqual(o.line, 42)
        XCTAssertEqual(o.column, 7)
        XCTAssertTrue(o.readOnly)
        XCTAssertTrue(o.noSession)
        XCTAssertEqual(o.openSessionPath, "/tmp/s.session")
        XCTAssertEqual(o.files, ["a.swift", "b.txt"])
        XCTAssertFalse(o.help)
    }

    // MARK: - parse: help flags and usage

    func testParseHelpFlags() {
        XCTAssertTrue(CommandLineOptions.parse(["hexpad", "--help"]).help)
        XCTAssertTrue(CommandLineOptions.parse(["hexpad", "-h"]).help)
        XCTAssertFalse(CommandLineOptions.usage.isEmpty)
        XCTAssertTrue(CommandLineOptions.usage.contains("-nosession"))
    }

    // MARK: - parse: invalid values and unknown flags

    func testParseInvalidValuesAndUnknownFlags() {
        let o = CommandLineOptions.parse(["hexpad", "-l", "abc", "-zzz", "file.txt"])
        XCTAssertNil(o.line)
        XCTAssertEqual(o.files, ["file.txt"])
        XCTAssertFalse(o.readOnly)

        let empty = CommandLineOptions.parse(["hexpad"])
        XCTAssertEqual(empty.files, [])
        XCTAssertFalse(empty.help)
        XCTAssertNil(empty.line)
        XCTAssertNil(empty.column)
    }
}
