import Foundation

/// Maps source lines to Markdown heading anchors.
public enum MarkdownAnchorMap {

    /// Returns the anchor of the last heading at or before `line`.
    public static func anchorID(forLine line: Int, headings: [MarkdownHeading]) -> String? {
        var result: String?
        for heading in headings {
            if heading.line <= line {
                result = heading.anchor
            } else {
                break
            }
        }
        return result
    }
}
