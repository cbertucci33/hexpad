import XCTest
@testable import HexpadKit

final class MultiTermSearchTests: XCTestCase {

    func testParseTermsAndExclusions() {
        guard case .success(let query) = MultiTermSearch.parse("foo bar -baz \"hello world\"") else {
            XCTFail("Expected parse to succeed")
            return
        }
        XCTAssertEqual(query.terms, ["foo", "bar", "hello world"])
        XCTAssertEqual(query.exclusions, ["baz"])
    }

    func testParseEscapedHyphen() {
        guard case .success(let query) = MultiTermSearch.parse("\\-x") else {
            XCTFail("Expected parse to succeed")
            return
        }
        XCTAssertEqual(query.terms, ["-x"])
        XCTAssertTrue(query.exclusions.isEmpty)
    }

    func testParseUnterminatedQuote() {
        if case .failure(.unterminatedQuote) = MultiTermSearch.parse("\"abc") {
            return
        }
        XCTFail("Expected .failure(.unterminatedQuote)")
    }

    func testParseTooManyTerms() {
        var terms = [String]()
        for termIndex in 1...33 {
            terms.append("term\(termIndex)")
        }
        let query = terms.joined(separator: " ")
        if case .failure(.tooManyTerms) = MultiTermSearch.parse(query) {
            return
        }
        XCTFail("Expected .failure(.tooManyTerms)")
    }

    func testMatchesIncludeExclude() {
        guard case .success(let query) = MultiTermSearch.parse("alpha -beta") else {
            XCTFail("Expected parse to succeed")
            return
        }
        XCTAssertTrue(MultiTermSearch.matches(line: "alpha gamma", query: query, caseSensitive: false))
        XCTAssertFalse(MultiTermSearch.matches(line: "alpha beta", query: query, caseSensitive: false))
        XCTAssertFalse(MultiTermSearch.matches(line: "gamma", query: query, caseSensitive: false))
    }

    func testEmptyTermsNeverMatch() {
        let query = MultiTermQuery(terms: [], exclusions: [])
        XCTAssertFalse(MultiTermSearch.matches(line: "x", query: query, caseSensitive: false))
    }

    func testCaseSensitive() {
        let query = MultiTermQuery(terms: ["Alpha"], exclusions: [])
        XCTAssertTrue(MultiTermSearch.matches(line: "alpha", query: query, caseSensitive: false))
        XCTAssertFalse(MultiTermSearch.matches(line: "alpha", query: query, caseSensitive: true))
        XCTAssertTrue(MultiTermSearch.matches(line: "Alpha", query: query, caseSensitive: true))
    }

    func testFilterLines() {
        // Query "alpha -beta": "alpha" must occur and "beta" must not.
        let text = "alpha\nbeta\nalpha beta\n"
        let results = MultiTermSearch.filterLines(in: text, query: "alpha -beta", caseSensitive: false)
        // Line 1 matches and its range stops before the LF; line 3 is dropped
        // because it contains the excluded term "beta".
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].line, 1)
        XCTAssertEqual(results[0].range, NSRange(location: 0, length: 5))
        XCTAssertFalse(results.contains { $0.line == 3 })

        // A trailing LF opens a final empty line, but "alpha" still matches on line 1.
        let single = MultiTermSearch.filterLines(in: "alpha\n", query: "alpha -beta", caseSensitive: false)
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].range, NSRange(location: 0, length: 5))
    }

    func testFilterLinesInvalidQueryReturnsEmpty() {
        let results = MultiTermSearch.filterLines(in: "alpha", query: "\"abc", caseSensitive: false)
        XCTAssertEqual(results, [])
    }
}
