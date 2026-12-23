import Foundation

/// A heading extracted from a Markdown source.
public struct MarkdownHeading: Equatable {
    public let line: Int
    public let level: Int
    public let anchor: String
    public let title: String
    public init(line: Int, level: Int, anchor: String, title: String) {
        self.line = line; self.level = level; self.anchor = anchor; self.title = title
    }
}
/// The rendered result of a Markdown source.
public struct MarkdownDocument: Equatable {
    public let html: String
    public let headings: [MarkdownHeading]
    public let isTruncated: Bool
    public init(html: String, headings: [MarkdownHeading], isTruncated: Bool) {
        self.html = html; self.headings = headings; self.isTruncated = isTruncated
    }
}
/// Renders a small, dependency-free subset of GitHub-flavored Markdown.
public enum MarkdownRenderer {
    public static let maxSourceBytes = 2_000_000
    public static let maxHeadings = 5_000
    public static let maxHTMLBytes = 4_000_000

    /// Builds a stable anchor slug from a heading title.
    public static func slug(for title: String) -> String {
        var result = ""
        var pendingHyphen = false
        for scalar in title.unicodeScalars {
            let value = scalar.value
            let isUpper = value >= 65 && value <= 90
            let isLower = value >= 97 && value <= 122
            let isDigit = value >= 48 && value <= 57
            if isUpper || isLower || isDigit {
                if pendingHyphen, !result.isEmpty { result.append("-") }
                pendingHyphen = false
                result.append(Character(UnicodeScalar(isUpper ? value + 32 : value)!))
            } else if !result.isEmpty { pendingHyphen = true }
        }
        return result.isEmpty ? "section" : result
    }

    /// Renders Markdown source to an HTML fragment.
    public static func render(_ source: String) -> MarkdownDocument {
        if source.utf8.count > maxSourceBytes {
            return MarkdownDocument(html: "", headings: [], isTruncated: true)
        }
        var parser = Parser(lines: sourceLines(from: source))
        parser.parse()
        let truncated = parser.isTruncated || parser.headings.count > maxHeadings
            || parser.html.utf16.count > maxHTMLBytes
        return MarkdownDocument(html: parser.html, headings: parser.headings, isTruncated: truncated)
    }
}

private extension MarkdownRenderer {
    static func sourceLines(from source: String) -> [String] {
        if source.isEmpty { return [] }
        var lines: [String] = []; var current = ""
        for char in source {
            if char == "\n" {
                if current.last == "\r" { current.removeLast() }; lines.append(current); current = ""
            } else { current.append(char) }
        }
        if !current.isEmpty || source.last != "\n" {
            if current.last == "\r" { current.removeLast() }; lines.append(current)
        }
        return lines
    }
    static func escapeHTML(_ text: String) -> String {
        var result = ""
        for char in text {
            switch char {
            case "&": result.append("&amp;")
            case "<": result.append("&lt;")
            case ">": result.append("&gt;")
            case "\"": result.append("&quot;")
            default: result.append(char)
            }
        }
        return result
    }
    static func isAllowedLinkScheme(_ url: String) -> Bool {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.firstIndex(of: ":") else { return false }
        let scheme = String(trimmed[..<colon]).lowercased()
        guard let first = scheme.unicodeScalars.first, first.properties.isAlphabetic else { return false }
        return ["http", "https", "mailto"].contains(scheme)
    }

    struct Parser {
        let lines: [String]
        var index = 0; var html = ""; var headings: [MarkdownHeading] = []
        var isTruncated = false; var usedAnchors: [String: Int] = [:]; var lineOffset = 0

        mutating func parse() {
            while index < lines.count {
                if isBlank(lines[index]) { index += 1; continue }
                if parseFence() || parseATX() || parseQuote() || parseList() || parseTable() { continue }
                parseParagraphOrSetext()
            }
        }
        func lineNumber() -> Int { index + 1 + lineOffset }
        func isBlank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).isEmpty }
        mutating func appendHTML(_ string: String) { html.append(string) }

        mutating func registerHeading(line: Int, level: Int, title: String) -> String {
            let base = MarkdownRenderer.slug(for: title)
            let count = (usedAnchors[base] ?? 0) + 1; usedAnchors[base] = count
            let anchor = count == 1 ? base : "\(base)-\(count)"
            headings.append(MarkdownHeading(line: line, level: level, anchor: anchor, title: title))
            if headings.count > MarkdownRenderer.maxHeadings { isTruncated = true }; return anchor
        }
        mutating func parseFence() -> Bool {
            guard let fence = Self.fenceInfo(for: lines[index]) else { return false }
            index += 1; var code: [String] = []
            while index < lines.count {
                let line = lines[index]
                if Self.isFenceClose(line, char: fence.char, minCount: fence.count) { index += 1; break }
                code.append(line); index += 1
            }
            appendHTML("<pre><code>")
            if !code.isEmpty { appendHTML(MarkdownRenderer.escapeHTML(code.joined(separator: "\n")) + "\n") }
            appendHTML("</code></pre>\n")
            return true
        }
        mutating func parseATX() -> Bool {
            let trimmed = Self.trimLead(lines[index], max: 3)
            var level = 0; var pos = trimmed.startIndex
            while pos < trimmed.endIndex, trimmed[pos] == "#", level < 6 {
                level += 1; trimmed.formIndex(after: &pos)
            }
            guard level > 0 else { return false }
            if pos < trimmed.endIndex {
                guard trimmed[pos] == " " || trimmed[pos] == "\t" else { return false }
                while pos < trimmed.endIndex, trimmed[pos] == " " || trimmed[pos] == "\t" {
                    trimmed.formIndex(after: &pos)
                }
            }
            let raw = String(trimmed[pos...]).trimmingCharacters(in: .whitespaces)
            let title = Self.stripHashes(from: raw)
            let anchor = registerHeading(line: lineNumber(), level: level, title: title)
            appendHTML("<h\(level) id=\"\(MarkdownRenderer.escapeHTML(anchor))\">")
            appendHTML("\(MarkdownRenderer.renderInline(title))</h\(level)>\n")
            index += 1
            return true
        }
        mutating func parseQuote() -> Bool {
            guard Self.isQuote(lines[index]) else { return false }
            let startOffset = lineNumber() - 1; var inner: [String] = []
            while index < lines.count, Self.isQuote(lines[index]) {
                inner.append(Self.stripQuote(lines[index])); index += 1
            }
            var nested = MarkdownRenderer.Parser(lines: inner)
            nested.usedAnchors = usedAnchors; nested.lineOffset = startOffset; nested.parse()
            usedAnchors = nested.usedAnchors; headings.append(contentsOf: nested.headings)
            if nested.isTruncated || headings.count > MarkdownRenderer.maxHeadings { isTruncated = true }
            appendHTML("<blockquote>\n\(nested.html)</blockquote>\n"); return true
        }
        mutating func parseList() -> Bool {
            guard Self.bulletItem(from: lines[index]) != nil else { return false }
            appendHTML("<ul>\n")
            while index < lines.count, let item = Self.bulletItem(from: lines[index]) {
                appendHTML("<li>\(MarkdownRenderer.renderInline(item))"); index += 1
                while index < lines.count {
                    let line = lines[index]
                    if isBlank(line) || isBlockStart(line, at: index) || Self.bulletItem(from: line) != nil { break }
                    appendHTML("\n\(MarkdownRenderer.renderInline(line.trimmingCharacters(in: .whitespaces)))")
                    index += 1
                }
                appendHTML("</li>\n")
            }
            appendHTML("</ul>\n"); return true
        }
        mutating func parseTable() -> Bool {
            guard index + 1 < lines.count, Self.isTableRow(lines[index]),
                Self.isSeparator(lines[index + 1]) else { return false }
            let header = Self.cells(lines[index]); index += 2
            appendHTML("<table>\n<thead>\n<tr>\n")
            for cell in header {
                let text = cell.trimmingCharacters(in: .whitespaces)
                appendHTML("<th>\(MarkdownRenderer.renderInline(text))</th>\n")
            }
            appendHTML("</tr>\n</thead>\n")
            if index < lines.count, Self.isTableRow(lines[index]), !Self.isSeparator(lines[index]) {
                appendHTML("<tbody>\n")
                while index < lines.count {
                    let line = lines[index]
                    if isBlank(line) || !Self.isTableRow(line) || Self.isSeparator(line) { break }
                    let row = Self.cells(line); appendHTML("<tr>\n")
                    for col in 0..<header.count {
                        let value = col < row.count ? row[col] : ""
                        let text = value.trimmingCharacters(in: .whitespaces)
                        appendHTML("<td>\(MarkdownRenderer.renderInline(text))</td>\n")
                    }
                    appendHTML("</tr>\n"); index += 1
                }
                appendHTML("</tbody>\n")
            }
            appendHTML("</table>\n")
            return true
        }
        mutating func parseParagraphOrSetext() {
            let startIndex = index; var paragraph: [String] = []
            while index < lines.count {
                let line = lines[index]
                if isBlank(line) || isBlockStart(line, at: index) || Self.bulletItem(from: line) != nil { break }
                if Self.isSetext(line), !paragraph.isEmpty {
                    let headingLine = paragraph.removeLast()
                    if !paragraph.isEmpty { emitParagraph(paragraph) }
                    let level: Int = line.trimmingCharacters(in: .whitespaces).first == "=" ? 1 : 2
                    let title = headingLine.trimmingCharacters(in: .whitespaces)
                    let sourceLine = startIndex + paragraph.count + 1 + lineOffset
                    let anchor = registerHeading(line: sourceLine, level: level, title: title)
                    appendHTML("<h\(level) id=\"\(MarkdownRenderer.escapeHTML(anchor))\">")
                    appendHTML("\(MarkdownRenderer.renderInline(title))</h\(level)>\n")
                    index += 1; return
                }
                paragraph.append(line); index += 1
            }
            if !paragraph.isEmpty { emitParagraph(paragraph) }
        }
        mutating func emitParagraph(_ lines: [String]) {
            let content = lines.map { MarkdownRenderer.renderInline($0.trimmingCharacters(in: .whitespaces)) }
            appendHTML("<p>\(content.joined(separator: "\n"))</p>\n")
        }
        func isBlockStart(_ line: String, at index: Int) -> Bool {
            if Self.fenceInfo(for: line) != nil || Self.isATXHeadingLine(line) { return true }
            return Self.isQuote(line) || (index + 1 < lines.count
                && Self.isTableRow(lines[index]) && Self.isSeparator(lines[index + 1]))
        }
    }
}

private extension MarkdownRenderer.Parser {
    static func fenceInfo(for line: String) -> (char: Character, count: Int)? {
        let trimmed = trimLead(line, max: 3)
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix(while: { $0 == first }).count
        guard count >= 3 else { return nil }
        if first == "`", trimmed.dropFirst(count).contains("`") { return nil }
        return (first, count)
    }
    static func isFenceClose(_ line: String, char: Character, minCount: Int) -> Bool {
        let trimmed = trimLead(line, max: 3)
        let count = trimmed.prefix(while: { $0 == char }).count
        return count >= minCount && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty
    }
    static func trimLead(_ line: String, max count: Int) -> Substring {
        var remaining = count; var cursor = line.startIndex
        while remaining > 0, cursor < line.endIndex, line[cursor] == " " {
            line.formIndex(after: &cursor); remaining -= 1
        }
        return line[cursor...]
    }
    static func stripHashes(from text: String) -> String {
        guard text.contains("#") else { return text }
        var end = text.endIndex
        while end > text.startIndex {
            let before = text.index(before: end)
            if text[before] != "#" { break }; end = before
        }
        guard end < text.endIndex, end > text.startIndex else { return end == text.startIndex ? "" : text }
        let before = text.index(before: end)
        guard text[before] == " " || text[before] == "\t" else { return text }
        return String(text[..<before]).trimmingCharacters(in: .whitespaces)
    }
    static func isATXHeadingLine(_ line: String) -> Bool {
        let trimmed = trimLead(line, max: 3); var level = 0; var pos = trimmed.startIndex
        while pos < trimmed.endIndex, trimmed[pos] == "#", level < 6 { level += 1; trimmed.formIndex(after: &pos) }
        guard level > 0 else { return false }
        return pos == trimmed.endIndex || trimmed[pos] == " " || trimmed[pos] == "\t"
    }
    static func isQuote(_ line: String) -> Bool { trimLead(line, max: 3).first == ">" }
    static func stripQuote(_ line: String) -> String {
        let trimmed = trimLead(line, max: 3); guard trimmed.first == ">" else { return line }
        var rest = trimmed.dropFirst(); if rest.first == " " { rest = rest.dropFirst() }; return String(rest)
    }
    static func bulletItem(from line: String) -> String? {
        let trimmed = trimLead(line, max: 3); guard trimmed.count >= 2 else { return nil }
        let first = trimmed.first; guard first == "-" || first == "*" else { return nil }
        let second = trimmed.index(after: trimmed.startIndex)
        guard trimmed[second] == " " || trimmed[second] == "\t" else { return nil }
        var idx = second
        while idx < trimmed.endIndex, trimmed[idx] == " " || trimmed[idx] == "\t" { trimmed.formIndex(after: &idx) }
        return String(trimmed[idx...])
    }
    static func isTableRow(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).contains("|") }
    static func isSeparator(_ line: String) -> Bool {
        let parts = cells(line); guard !parts.isEmpty else { return false }
        return parts.allSatisfy { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && trimmed.contains("-") && trimmed.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }
    static func cells(_ line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }; if row.hasSuffix("|") { row.removeLast() }
        var parts: [String] = []; var current = ""; var escaped = false
        for char in row {
            if escaped { current.append(char); escaped = false; continue }
            if char == "\\" { escaped = true; current.append(char); continue }
            if char == "|" { parts.append(current); current = "" } else { current.append(char) }
        }
        parts.append(current); return parts
    }
    static func isSetext(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && (trimmed.allSatisfy({ $0 == "=" }) || trimmed.allSatisfy({ $0 == "-" }))
    }
}
private extension MarkdownRenderer {
    struct InlineMatch { let html: String; let next: String.Index }
    static func renderInline(_ text: String) -> String {
        var result = ""; var index = text.startIndex
        while index < text.endIndex {
            if let match = codeInline(in: text, from: index) ?? linkInline(in: text, from: index)
                ?? strongInline(in: text, from: index) ?? emphasisInline(in: text, from: index) {
                result.append(match.html); index = match.next
            } else { result.append(escapeHTML(String(text[index]))); text.formIndex(after: &index) }
        }
        return result
    }
    static func codeInline(in text: String, from index: String.Index) -> InlineMatch? {
        guard text[index] == "`" else { return nil }
        var end = index; while end < text.endIndex, text[end] == "`" { text.formIndex(after: &end) }
        let delimiter = String(text[index..<end]); var cursor = end
        while cursor < text.endIndex {
            guard text[cursor] == "`" else { text.formIndex(after: &cursor); continue }
            var close = cursor
            while close < text.endIndex, text[close] == "`" { text.formIndex(after: &close) }
            if String(text[cursor..<close]) == delimiter {
                let code = escapeHTML(String(text[end..<cursor]))
                return InlineMatch(html: "<code>\(code)</code>", next: close)
            }
            cursor = close
        }
        return nil
    }
    static func strongInline(in text: String, from index: String.Index) -> InlineMatch? {
        guard hasPrefix("**", in: text, at: index) else { return nil }
        let start = text.index(index, offsetBy: 2); guard start < text.endIndex else { return nil }
        var cursor = start
        while cursor < text.endIndex {
            if hasPrefix("**", in: text, at: cursor) {
                let content = String(text[start..<cursor]); guard !content.isEmpty else { return nil }
                let next = text.index(cursor, offsetBy: 2)
                return InlineMatch(html: "<strong>\(renderInline(content))</strong>", next: next)
            }
            text.formIndex(after: &cursor)
        }
        return nil
    }
    static func emphasisInline(in text: String, from index: String.Index) -> InlineMatch? {
        guard text[index] == "*", !hasPrefix("**", in: text, at: index) else { return nil }
        let start = text.index(after: index); guard start < text.endIndex else { return nil }
        var cursor = start
        while cursor < text.endIndex {
            if text[cursor] == "*" {
                if hasPrefix("**", in: text, at: cursor) { cursor = text.index(cursor, offsetBy: 2); continue }
                let content = String(text[start..<cursor]); guard !content.isEmpty else { return nil }
                return InlineMatch(html: "<em>\(renderInline(content))</em>", next: text.index(after: cursor))
            }
            text.formIndex(after: &cursor)
        }
        return nil
    }
    static func linkInline(in text: String, from index: String.Index) -> InlineMatch? {
        guard text[index] == "[" else { return nil }
        guard let labelEnd = find("]", in: text, from: text.index(after: index)) else { return nil }
        let after = text.index(after: labelEnd)
        guard after < text.endIndex, text[after] == "(" else { return nil }
        guard let urlEnd = find(")", in: text, from: text.index(after: after)) else { return nil }
        let label = String(text[text.index(after: index)..<labelEnd])
        let url = String(text[text.index(after: after)..<urlEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
        let next = text.index(after: urlEnd); let rendered = renderInline(label)
        guard isAllowedLinkScheme(url) else { return InlineMatch(html: rendered, next: next) }
        return InlineMatch(html: "<a href=\"\(escapeHTML(url))\">\(rendered)</a>", next: next)
    }
    static func find(_ delimiter: Character, in text: String, from index: String.Index) -> String.Index? {
        var cursor = index
        while cursor < text.endIndex {
            if text[cursor] == delimiter { return cursor }
            if text[cursor] == "\n" { return nil }
            text.formIndex(after: &cursor)
        }
        return nil
    }
    static func hasPrefix(_ prefix: String, in text: String, at index: String.Index) -> Bool {
        var textIndex = index; var prefixIndex = prefix.startIndex
        while prefixIndex < prefix.endIndex {
            guard textIndex < text.endIndex, text[textIndex] == prefix[prefixIndex] else { return false }
            text.formIndex(after: &textIndex); prefix.formIndex(after: &prefixIndex)
        }
        return true
    }
}
