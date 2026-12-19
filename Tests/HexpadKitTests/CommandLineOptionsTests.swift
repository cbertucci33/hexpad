import XCTest
@testable import HexpadKit

/// Tests for ``CommandLineOptions.parse(_:)`` and ``CommandLineOptions.usage``.
final class CommandLineOptionsTests: XCTestCase {

    // MARK: - parse: all flags and file arguments

    func testParseAllFlagsAndFileArguments() {
        let options = CommandLineOptions.parse([
            "hexpad", "-l", "42", "-c", "7", "-ro", "-nosession",
            "-openSession", "/tmp/s.session", "a.swift", "b.txt"
        ])
        XCTAssertEqual(options.line, 42)
        XCTAssertEqual(options.column, 7)
        XCTAssertTrue(options.readOnly)
        XCTAssertTrue(options.noSession)
        XCTAssertEqual(options.openSessionPath, "/tmp/s.session")
        XCTAssertEqual(options.files, ["a.swift", "b.txt"])
        XCTAssertFalse(options.help)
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
        let options = CommandLineOptions.parse(["hexpad", "-l", "abc", "-zzz", "file.txt"])
        XCTAssertNil(options.line)
        XCTAssertEqual(options.files, ["file.txt"])
        XCTAssertFalse(options.readOnly)

        let empty = CommandLineOptions.parse(["hexpad"])
        XCTAssertEqual(empty.files, [])
        XCTAssertFalse(empty.help)
        XCTAssertNil(empty.line)
        XCTAssertNil(empty.column)
    }
}
