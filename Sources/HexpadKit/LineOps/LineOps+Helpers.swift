import Foundation

extension LineOps {

    // MARK: - Private helpers

    /// A line's full range (including its terminator) and content range
    /// (excluding its terminator).
    struct LineSpan {
        let full: NSRange
        let content: NSRange
    }

    /// A single replacement in original document coordinates.
    struct TextEdit {
        let location: Int
        let deletedLength: Int
        let insertedText: String

        var insertedLength: Int { (insertedText as NSString).length }
    }

    /// Trims only spaces and tabs (N++ blank-operation semantics) and never
    /// removes a line, so empty lines and the final line ending stay intact.
    static func trimmingLines(_ text: String, leading: Bool, trailing: Bool) -> String {
        text.components(separatedBy: "\n").map { line in
            var result = line
            if leading {
                while let first = result.first, first == " " || first == "\t" {
                    result.removeFirst()
                }
            }
            if trailing {
                while let last = result.last, last == " " || last == "\t" {
                    result.removeLast()
                }
            }
            return result
        }.joined(separator: "\n")
    }

    static func transformCase(_ text: String,
                              selection: NSRange,
                              transform: (String) -> String) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        guard sel.length > 0 else { return (text, sel) }
        let selected = nsText.substring(with: sel)
        let transformed = transform(selected)
        let newText = nsText.replacingCharacters(in: sel, with: transformed)
        return (newText, NSRange(location: sel.location, length: (transformed as NSString).length))
    }

    static func clamped(_ selection: NSRange, in text: NSString) -> NSRange {
        guard selection.location != NSNotFound else { return NSRange(location: 0, length: 0) }
        let location = max(0, min(selection.location, text.length))
        let length = max(0, min(selection.length, text.length - location))
        return NSRange(location: location, length: length)
    }

    static func lineSpan(at location: Int, in text: NSString) -> LineSpan {
        let clampedLocation = max(0, min(location, text.length))
        var start = 0
        var end = 0
        var contentsEnd = 0
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd,
                          for: NSRange(location: clampedLocation, length: 0))
        return LineSpan(full: NSRange(location: start, length: end - start),
                        content: NSRange(location: start, length: contentsEnd - start))
    }

    /// Range covering every line touched by `selection`.
    ///
    /// A non-empty selection ending exactly at the start of a line does not
    /// include that following line: the last selected character is the
    /// preceding line terminator.
    static func selectedLineSpan(_ selection: NSRange, in text: NSString) -> LineSpan {
        let first = lineSpan(at: selection.location, in: text)
        let lastLocation: Int
        if selection.length > 0 {
            lastLocation = selection.location + selection.length - 1
        } else {
            lastLocation = selection.location
        }
        let last = lineSpan(at: lastLocation, in: text)
        return LineSpan(full: NSRange(location: first.full.location,
                                      length: last.full.upperBound - first.full.location),
                        content: NSRange(location: first.full.location,
                                         length: last.content.upperBound - first.full.location))
    }

    static func lineSpans(in span: LineSpan, of text: NSString) -> [LineSpan] {
        guard span.full.length > 0 else { return [lineSpan(at: span.full.location, in: text)] }
        var spans: [LineSpan] = []
        var location = span.full.location
        while location < span.full.upperBound {
            let current = lineSpan(at: location, in: text)
            spans.append(current)
            guard current.full.upperBound > location else { break }
            location = current.full.upperBound
        }
        return spans
    }

    private static func isLineTerminator(_ character: unichar) -> Bool {
        character == 0x000A || character == 0x000D || character == 0x0085
            || character == 0x2028 || character == 0x2029
    }

    static func hasLineTerminator(atEndOf range: NSRange, in text: NSString) -> Bool {
        guard range.length > 0 else { return false }
        return isLineTerminator(text.character(at: range.upperBound - 1))
    }

    /// Length of the line ending immediately before `location` (0 when the
    /// preceding character is not a line terminator).
    static func lineEndingLength(before location: Int, in text: NSString) -> Int {
        guard location > 0, location <= text.length else { return 0 }
        let previous = text.character(at: location - 1)
        guard isLineTerminator(previous) else { return 0 }
        if previous == 0x000A, location >= 2, text.character(at: location - 2) == 0x000D {
            return 2
        }
        return 1
    }

    static func preferredLineEnding(in text: NSString) -> String {
        let string = text as String
        if string.contains("\r\n") { return "\r\n" }
        if string.contains("\r") { return "\r" }
        if string.contains("\n") { return "\n" }
        if string.contains("\u{2028}") { return "\u{2028}" }
        if string.contains("\u{2029}") { return "\u{2029}" }
        return "\n"
    }

    static func leadingWhitespaceLength(in line: String) -> Int {
        let nsText = line as NSString
        var length = 0
        while length < nsText.length {
            let character = nsText.character(at: length)
            guard character == 0x0020 || character == 0x0009 else { break }
            length += 1
        }
        return length
    }

    /// Maps an original UTF-16 offset through edits that only touch line
    /// prefixes. Unless `shiftInsertionsAtOffset` is set (used for carets),
    /// insertions exactly at `offset` are treated as outside the mapped range
    /// so a selection keeps covering the same characters.
    static func mapOffset(_ offset: Int,
                          through edits: [TextEdit],
                          shiftInsertionsAtOffset: Bool) -> Int {
        var delta = 0
        for edit in edits.sorted(by: { $0.location < $1.location }) {
            if edit.deletedLength == 0 {
                if edit.location < offset || (shiftInsertionsAtOffset && edit.location == offset) {
                    delta += edit.insertedLength
                } else {
                    break
                }
            } else if edit.location + edit.deletedLength <= offset {
                delta += edit.insertedLength - edit.deletedLength
            } else if edit.location < offset {
                return edit.location + delta + edit.insertedLength
            } else {
                break
            }
        }
        return offset + delta
    }
}
