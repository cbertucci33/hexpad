import XCTest
@testable import HexpadKit

/// Coverage for MarkdownRenderer and MarkdownAnchorMap against the documented
/// public API: slug generation, heading rendering, duplicate anchors, fenced
/// code ignoring, list/table output, raw HTML escaping, anchor lookup, and
/// truncation of very large inputs.
final class MarkdownRendererTests: XCTestCase {

    // MARK: Slugs

    func testSlug() {
        XCTAssertEqual(MarkdownRenderer.slug(for: "Hello World!"), "hello-world")
        XCTAssertEqual(MarkdownRenderer.slug(for: "  "), "section")
    }

    // MARK: Headings

    func testHeading() {
        let document = MarkdownRenderer.render("# Hello")
        XCTAssertEqual(document.headings.count, 1)
        XCTAssertEqual(document.headings[0].level, 1)
        XCTAssertEqual(document.headings[0].anchor, "hello")
        XCTAssertEqual(document.headings[0].title, "Hello")
        XCTAssertEqual(document.html, "<h1 id=\"hello\">Hello</h1>\n")
    }

    // MARK: Duplicate anchors

    func testDuplicateAnchors() {
        let document = MarkdownRenderer.render("# A\n\n# A")
        XCTAssertEqual(document.headings.map(\.anchor), ["a", "a-2"])
    }

    // MARK: Fenced code

    func testHeadingInsideFenceIgnored() {
        let document = MarkdownRenderer.render("```\n# not heading\n```")
        XCTAssertTrue(document.headings.isEmpty)
        XCTAssertTrue(document.html.contains("<pre><code># not heading"))
    }

    // MARK: Lists and tables

    func testListAndTable() {
        XCTAssertTrue(MarkdownRenderer.render("- item").html.contains("<li>item</li>"))
        let html = MarkdownRenderer.render("| a | b |\n|---|---|\n| 1 | 2 |").html
        XCTAssertTrue(html.contains("<th>a</th>"))
        XCTAssertTrue(html.contains("<td>1</td>"))
    }

    // MARK: Raw HTML escaping

    func testRawHTMLIsEscaped() {
        XCTAssertEqual(MarkdownRenderer.render("a <b> & x").html, "<p>a &lt;b&gt; &amp; x</p>\n")
    }

    // MARK: Anchor map

    func testAnchorMap() {
        let document = MarkdownRenderer.render("# One\n\n## Two")
        XCTAssertEqual(MarkdownAnchorMap.anchorID(forLine: 1, headings: document.headings), "one")
        XCTAssertEqual(MarkdownAnchorMap.anchorID(forLine: 2, headings: document.headings), "one")
        XCTAssertEqual(MarkdownAnchorMap.anchorID(forLine: 3, headings: document.headings), "two")
        XCTAssertNil(MarkdownAnchorMap.anchorID(forLine: 0, headings: document.headings))
    }

    // MARK: Truncation

    func testTruncation() {
        let document = MarkdownRenderer.render(String(repeating: "a", count: 2_000_001))
        XCTAssertTrue(document.isTruncated)
        XCTAssertEqual(document.html, "")
    }
}
