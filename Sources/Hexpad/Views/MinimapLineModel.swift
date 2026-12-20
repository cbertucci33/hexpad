import AppKit
import HexpadKit

/// One logical line in the minimap.
///
/// `type` is the line's dominant token type (`nil` for a blank line) and
/// `widthFraction` is the line's horizontal weight relative to
/// ``MinimapLineModel/referenceColumns``, capped at 1 so a long line simply
/// fills the minimap width.
struct MinimapLine: Equatable {
    let line: Int
    let type: TokenType?
    let widthFraction: CGFloat
}

/// Cached, per-logical-line colour model for the minimap.
///
/// Building the model tokenizes the whole buffer once. It is intentionally a
/// value type: the view compares a freshly built model with the cached one and
/// only asks for a redraw when the rows actually changed, so typing inside a
/// line whose dominant type and width do not change costs no repaint.
struct MinimapLineModel: Equatable {

    /// Columns that fill the minimap width. Longer lines are clamped to 1.
    static let referenceColumns = 100

    /// Above this length the minimap renders plain foreground rows instead of
    /// tokenizing the whole file. Mirrors ``TokenStore/largeFileThreshold`` so
    /// the minimap cannot become the one O(document) pass on huge files.
    static let maxTokenizedLength = 1_000_000

    let lines: [MinimapLine]
    let language: Language

    /// Content range of each logical line, parallel to `lines` and excluding
    /// the LF terminator. Cached so an edit can map one character offset to a
    /// line without rescanning the document from the start.
    let lineRanges: [NSRange]

    /// UTF-16 length of the text this model describes.
    let textLength: Int

    /// Computes the per-line colour model for `text`.
    ///
    /// Line boundaries use LF only, exactly like ``GutterGeometry``, so the
    /// minimap and the gutter always agree on line numbering (including the
    /// trailing empty line after a final newline).
    static func compute(text: String, language: Language) -> MinimapLineModel {
        let nsText = text as NSString
        let ranges = lineRanges(in: nsText)
        let lines = rows(text: text,
                         nsText: nsText,
                         language: language,
                         ranges: ranges,
                         firstLineNumber: 1)
        return MinimapLineModel(lines: lines,
                                language: language,
                                lineRanges: ranges,
                                textLength: nsText.length)
    }

    /// Recomputes only the line-aligned `band` touched by an edit and keeps
    /// the cached rows outside it.
    ///
    /// `band` is expressed in the post-edit text and must start/end on line
    /// boundaries (``MinimapView`` expands every edit with
    /// `TokenStore.lineRange`). Everything before the band is unchanged, and
    /// everything after it only shifts by the edit's delta, so the surrounding
    /// rows and their token types stay valid.
    static func updated(_ cached: MinimapLineModel,
                        text newText: String,
                        language: Language,
                        band: NSRange) -> MinimapLineModel {
        guard cached.language == language else {
            return compute(text: newText, language: language)
        }

        let nsText = newText as NSString
        let newLength = nsText.length
        let oldLineCount = cached.lines.count
        guard oldLineCount > 0, !cached.lineRanges.isEmpty,
              cached.lineRanges.count == oldLineCount else {
            return compute(text: newText, language: language)
        }

        let bandStart = min(max(0, band.location), newLength)
        let bandEnd = min(max(bandStart, NSMaxRange(band)), newLength)
        let oldStartLine = min(lineIndex(startingAtOrAfter: bandStart,
                                         in: cached.lineRanges),
                               oldLineCount - 1)

        // The suffix after the band is unchanged; map its start back into the
        // cached text so the rows to replace are known without keeping a copy
        // of the old document.
        let delta = newLength - cached.textLength
        let oldEndLocation = max(0, bandEnd - delta)
        let oldEndLine: Int
        if oldEndLocation >= cached.textLength {
            oldEndLine = oldLineCount - 1
        } else {
            oldEndLine = max(oldStartLine - 1,
                             lineIndex(startingAtOrAfter: oldEndLocation,
                                       in: cached.lineRanges) - 1)
        }

        let freshRanges = lineRanges(in: nsText, from: bandStart, to: bandEnd)
        let freshLines = rows(text: newText,
                              nsText: nsText,
                              language: language,
                              ranges: freshRanges,
                              firstLineNumber: oldStartLine + 1)

        let tailStart = min(max(oldStartLine, oldEndLine + 1), oldLineCount)
        let dropped = tailStart - oldStartLine
        let lineShift = freshLines.count - dropped

        var lines = Array(cached.lines[0..<oldStartLine])
        lines.append(contentsOf: freshLines)
        lines.append(contentsOf: cached.lines[tailStart...].map {
            MinimapLine(line: $0.line + lineShift,
                        type: $0.type,
                        widthFraction: $0.widthFraction)
        })

        var ranges = Array(cached.lineRanges[0..<oldStartLine])
        ranges.append(contentsOf: freshRanges)
        ranges.append(contentsOf: cached.lineRanges[tailStart...].map {
            NSRange(location: $0.location + delta, length: $0.length)
        })

        return MinimapLineModel(lines: lines,
                                language: language,
                                lineRanges: ranges,
                                textLength: newLength)
    }

    /// Per-line rows for `ranges`. Tokenizes only from the first line's start
    /// to the last line's end, so an incremental band never pays for a whole
    /// document pass.
    private static func rows(text: String,
                             nsText: NSString,
                             language: Language,
                             ranges: [NSRange],
                             firstLineNumber: Int) -> [MinimapLine] {
        guard let first = ranges.first, let last = ranges.last else { return [] }

        // Plain text has no syntax tokens, and huge files deliberately skip
        // tokenization. Both render one foreground-coloured row per line.
        if language == .plain || nsText.length > maxTokenizedLength {
            return ranges.enumerated().map { index, range -> MinimapLine in
                let count = nonWhitespaceCount(in: range, text: nsText)
                return MinimapLine(line: firstLineNumber + index,
                                   type: count > 0 ? .plain : nil,
                                   widthFraction: widthFraction(for: count))
            }
        }

        let tokenRange = NSRange(location: first.location,
                                 length: NSMaxRange(last) - first.location)
        let tokens = SyntaxTokenizer.tokenize(text, language: language, in: tokenRange)
        var counts = Array(repeating: [TokenType: Int](), count: ranges.count)

        // Tokens are sorted and non-overlapping. `tokenIndex` only advances
        // past tokens that ended before the current line; a multi-line token
        // (block comment, multi-line string) keeps being counted on every line
        // it intersects.
        var tokenIndex = 0
        for (lineIndex, range) in ranges.enumerated() {
            let lineStart = range.location
            let lineEnd = NSMaxRange(range)

            while tokenIndex < tokens.count,
                  NSMaxRange(tokens[tokenIndex].range) <= lineStart {
                tokenIndex += 1
            }

            var scan = tokenIndex
            while scan < tokens.count, tokens[scan].range.location < lineEnd {
                let token = tokens[scan]
                let start = max(token.range.location, lineStart)
                let end = min(NSMaxRange(token.range), lineEnd)
                if end > start, token.type != .whitespace {
                    counts[lineIndex][token.type, default: 0] += end - start
                }
                scan += 1
            }
        }

        return ranges.enumerated().map { index, range -> MinimapLine in
            let count = nonWhitespaceCount(in: range, text: nsText)
            return MinimapLine(line: firstLineNumber + index,
                               type: dominantType(in: counts[index]),
                               widthFraction: widthFraction(for: count))
        }
    }

    /// The token type covering the most characters on a line.
    ///
    /// Whitespace is never dominant (it is not in the priority list). Ties use
    /// declaration order, so the result is deterministic rather than dependent
    /// on dictionary iteration order.
    static func dominantType(in counts: [TokenType: Int]) -> TokenType? {
        let priority: [TokenType] = [
            .keyword, .string, .comment, .number, .type,
            .function, .variable, .operator, .punctuation, .plain
        ]
        var best: TokenType?
        var bestCount = 0
        for type in priority {
            let count = counts[type] ?? 0
            if count > bestCount {
                best = type
                bestCount = count
            }
        }
        return best
    }

    // MARK: - Line math

    /// One range per logical line, excluding the LF terminator. Always at
    /// least one range so an empty document still has a single row.
    private static func lineRanges(in text: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var start = 0
        let length = text.length
        for index in 0..<length where text.character(at: index) == 10 {
            ranges.append(NSRange(location: start, length: index - start))
            start = index + 1
        }
        ranges.append(NSRange(location: start, length: length - start))
        return ranges
    }

    /// Line ranges for a line-aligned `[start, end)` band. Unlike the
    /// whole-document version this only walks the band's characters; the
    /// caller guarantees both endpoints sit on line boundaries (end may equal
    /// the document length).
    private static func lineRanges(in text: NSString,
                                   from start: Int,
                                   to end: Int) -> [NSRange] {
        guard start >= 0, end >= start,
              start <= text.length, end <= text.length else { return [] }

        var ranges: [NSRange] = []
        var lineStart = start
        var index = start
        while index < end {
            if text.character(at: index) == 10 {
                ranges.append(NSRange(location: lineStart, length: index - lineStart))
                lineStart = index + 1
            }
            index += 1
        }

        if lineStart < end {
            ranges.append(NSRange(location: lineStart, length: end - lineStart))
        } else if lineStart == end, end == text.length,
                  start == end || text.character(at: end - 1) == 10 {
            // The band ends with a line break at the end of the document, so
            // the trailing empty line belongs to it.
            ranges.append(NSRange(location: end, length: 0))
        }

        if ranges.isEmpty {
            // A zero-length band (empty document, or an insert at EOF) still
            // needs one row.
            ranges.append(NSRange(location: min(start, text.length), length: 0))
        }
        return ranges
    }

    /// Index of the first cached line whose start is at or after `location`.
    /// Used to map a line-aligned offset to its line without scanning text.
    private static func lineIndex(startingAtOrAfter location: Int,
                                  in ranges: [NSRange]) -> Int {
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = (low + high) / 2
            if ranges[mid].location < location {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private static func nonWhitespaceCount(in range: NSRange, text: NSString) -> Int {
        guard range.length > 0 else { return 0 }
        var count = 0
        for index in range.location..<NSMaxRange(range) {
            switch text.character(at: index) {
            case 9, 11, 12, 13, 32: // tab, vertical tab, form feed, CR, space
                continue
            default:
                count += 1
            }
        }
        return count
    }

    private static func widthFraction(for count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return min(1, CGFloat(count) / CGFloat(referenceColumns))
    }
}
