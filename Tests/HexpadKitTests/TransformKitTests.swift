import XCTest
@testable import HexpadKit

final class TransformKitTests: XCTestCase {

    // MARK: - Base64

    func testBase64RoundTrip() {
        XCTAssertEqual(TransformKit.base64Encode("hello"), "aGVsbG8=")
        XCTAssertEqual(TransformKit.base64Decode("aGVsbG8="), "hello")
    }

    func testBase64DecodeRejectsInvalid() {
        XCTAssertNil(TransformKit.base64Decode("%%%"))
    }

    // MARK: - URL

    func testURLEncode() {
        XCTAssertEqual(TransformKit.urlEncode("a b&c"), "a%20b%26c")
        XCTAssertEqual(TransformKit.urlEncode("abc-._~"), "abc-._~")
    }

    func testURLDecode() {
        XCTAssertEqual(TransformKit.urlDecode("a%20b%26c"), "a b&c")
        XCTAssertNil(TransformKit.urlDecode("%ZZ"))
    }

    // MARK: - ASCII/Hex

    func testASCIIHexRoundTrip() {
        XCTAssertEqual(TransformKit.asciiToHex("Hi"), "4869")
        XCTAssertEqual(TransformKit.hexToAscii("4869"), "Hi")
        XCTAssertEqual(TransformKit.hexToAscii("48 69"), "Hi")
        XCTAssertNil(TransformKit.hexToAscii("486"))
        XCTAssertNil(TransformKit.hexToAscii("zz"))
    }

    // MARK: - Transform command ops

    func testTransformOpsReplacesSelection() {
        let text = "xxhello yy"
        let selection = NSRange(location: 2, length: 5)
        let result = TransformCommandOps.apply(TransformKit.base64Encode, text: text, selection: selection)
        XCTAssertEqual(result.text, "xxaGVsbG8= yy")
        XCTAssertEqual(result.selection, NSRange(location: 2, length: 8))
    }

    func testTransformOpsWholeDocumentOnCaret() {
        let text = "hello"
        let selection = NSRange(location: 0, length: 0)
        let result = TransformCommandOps.apply(TransformKit.base64Encode, text: text, selection: selection)
        XCTAssertEqual(result.text, "aGVsbG8=")
        XCTAssertEqual(result.selection, NSRange(location: 8, length: 0))
    }

    func testTransformOpsInvalidLeavesUnchanged() {
        let text = "%%%"
        let selection = NSRange(location: 0, length: 0)
        let result = TransformCommandOps.apply(TransformKit.base64Decode, text: text, selection: selection)
        XCTAssertEqual(result.text, "%%%")
        XCTAssertEqual(result.selection, selection)
    }

    // MARK: - Registry

    func testRegistryHasTransformCommands() {
        let registry = CommandRegistry.default
        let identifiers = registry.toolCommands.map(\.identifier)
        let titles = registry.toolCommands.map(\.title)

        XCTAssertTrue(identifiers.contains("transform-base64-encode"))
        XCTAssertTrue(identifiers.contains("transform-base64-decode"))
        XCTAssertTrue(identifiers.contains("transform-url-encode"))
        XCTAssertTrue(identifiers.contains("transform-url-decode"))
        XCTAssertTrue(identifiers.contains("transform-ascii-to-hex"))
        XCTAssertTrue(identifiers.contains("transform-hex-to-ascii"))

        XCTAssertTrue(titles.contains("Base64 Encode"))
        XCTAssertTrue(titles.contains("Base64 Decode"))
        XCTAssertTrue(titles.contains("URL Encode"))
        XCTAssertTrue(titles.contains("URL Decode"))
        XCTAssertTrue(titles.contains("ASCII to Hex"))
        XCTAssertTrue(titles.contains("Hex to ASCII"))
    }
}
