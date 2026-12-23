import XCTest
@testable import HexpadKit

final class SearchRegexCompileTests: XCTestCase {

    func testCompileValidRegex() {
        do {
            _ = try SearchEngine.compileRegex(pattern: "a+b", options: [])
        } catch {
            XCTFail("compileRegex should not throw for a valid pattern: \(error)")
        }
    }

    func testCompileInvalidRegexThrows() {
        // Literal mode escapes "(", so the invalid-pattern throw is only
        // reachable in regex mode; compileRegex passes the raw pattern through
        // unless [.regex] is set.
        XCTAssertThrowsError(try SearchEngine.compileRegex(pattern: "a(b", options: [.regex])) { error in
            guard let regexError = error as? RegexCompileError else {
                XCTFail("expected RegexCompileError, got \(type(of: error))")
                return
            }
            XCTAssertFalse(regexError.message.isEmpty)
        }
    }

    func testLiteralModeEscapes() {
        do {
            let regex = try SearchEngine.compileRegex(pattern: "a.b", options: [])
            let text = "a.b"
            let whole = NSRange(location: 0, length: (text as NSString).length)
            XCTAssertNotNil(regex.firstMatch(in: text, range: whole))

            let other = "axb"
            let otherWhole = NSRange(location: 0, length: (other as NSString).length)
            XCTAssertNil(regex.firstMatch(in: other, range: otherWhole))
        } catch {
            XCTFail("compileRegex threw unexpectedly: \(error)")
        }
    }

    func testRegexMode() {
        do {
            let regex = try SearchEngine.compileRegex(pattern: "a.b", options: [.regex])
            let text = "axb"
            let whole = NSRange(location: 0, length: (text as NSString).length)
            XCTAssertNotNil(regex.firstMatch(in: text, range: whole))
        } catch {
            XCTFail("compileRegex threw unexpectedly: \(error)")
        }
    }

    func testCaseSensitive() {
        do {
            let insensitive = try SearchEngine.compileRegex(pattern: "Abc", options: [])
            let text = "abc"
            let whole = NSRange(location: 0, length: (text as NSString).length)
            XCTAssertNotNil(insensitive.firstMatch(in: text, range: whole))

            let sensitive = try SearchEngine.compileRegex(pattern: "Abc", options: [.caseSensitive])
            XCTAssertNil(sensitive.firstMatch(in: text, range: whole))
        } catch {
            XCTFail("compileRegex threw unexpectedly: \(error)")
        }
    }
}
