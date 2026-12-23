import XCTest
@testable import HexpadKit

final class JSONToolsTests: XCTestCase {

    // MARK: - Validate

    func testValidateAcceptsValidJSON() {
        XCTAssertNil(JSONTools.validate("{\"a\": 1}"))
        XCTAssertNil(JSONTools.validate("[1,2]"))
    }

    func testValidateReportsErrorPosition() {
        let err = JSONTools.validate("{\"a\":")
        XCTAssertNotNil(err)
        guard let error = err else { return }
        XCTAssertEqual(error.line, 1)
        XCTAssertEqual(error.column, 4)
        XCTAssertTrue(error.message.contains("Unexpected end"))
    }

    // MARK: - Format

    func testFormatPrettyPrintsAndSortsKeys() {
        let input = "{\"b\":1,\"a\":[true,null,\"x\"]}"
        let expected = "{\n  \"a\" : [\n    true,\n    null,\n    \"x\"\n  ],\n  \"b\" : 1\n}"
        let result = JSONTools.format(input)
        XCTAssertNotNil(result)
        XCTAssertEqual(result!, expected)
    }

    func testMinifyProducesCompactJSON() {
        let input = "{\"b\":1,\"a\":[true,null,\"x\"]}"
        let expected = "{\"a\":[true,null,\"x\"],\"b\":1}"
        let result = JSONTools.minify(input)
        XCTAssertNotNil(result)
        XCTAssertEqual(result!, expected)
    }

    // MARK: - JSONCommandOps selection behavior

    func testInvalidJSONLeavesTextUnchanged() {
        let text = "{"
        let selection = NSRange(location: 0, length: 0)
        let (newText, newSelection) = JSONCommandOps.format(text: text, selection: selection)
        XCTAssertEqual(newText, "{")
        XCTAssertEqual(newSelection, NSRange(location: 0, length: 0))
    }

    func testFormatReplacesSelection() {
        let text = "{\"b\":1,\"a\":2} tail"
        let selection = NSRange(location: 0, length: 13)
        let (newText, newSelection) = JSONCommandOps.format(text: text, selection: selection)
        let pretty = "{\n  \"a\" : 2,\n  \"b\" : 1\n}"
        XCTAssertTrue(newText.hasPrefix(pretty))
        XCTAssertTrue(newText.hasSuffix(" tail"))
        XCTAssertEqual(newSelection.location, 0)
        XCTAssertEqual(newSelection.length, pretty.utf16.count)
    }

    func testFormatEmptySelectionFormatsWholeDocument() {
        let text = "{ \"b\": 1 }"
        let selection = NSRange(location: 0, length: 0)
        let (newText, newSelection) = JSONCommandOps.format(text: text, selection: selection)
        let pretty = "{\n  \"b\" : 1\n}"
        XCTAssertEqual(newText, pretty)
        XCTAssertEqual(newSelection.length, 0)
        XCTAssertEqual(newSelection.location, newText.utf16.count)
    }

    // MARK: - Registry

    func testRegistryHasJSONCommands() {
        let commands = CommandRegistry.default.toolCommands
        let identifiers = commands.map { $0.identifier }
        XCTAssertTrue(identifiers.contains("json-format"))
        XCTAssertTrue(identifiers.contains("json-minify"))
        let titles = commands.map { $0.title }
        XCTAssertTrue(titles.contains("Format JSON"))
        XCTAssertTrue(titles.contains("Minify JSON"))
    }
}
