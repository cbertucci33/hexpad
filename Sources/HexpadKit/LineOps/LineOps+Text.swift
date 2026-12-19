import Foundation

extension LineOps {

    // MARK: - N++ bookmark and blank operations

    /// Keeps only the lines whose 1-based number is in `bookmarkedLines`, in
    /// document order. This is the pure counterpart of Notepad++'s
    /// `Remove Non-Bookmarked Lines`: the caller owns the bookmark state and
    /// remaps it to the surviving lines.
    public static func removeNonBookmarkedLines(_ lines: [String],
                                                bookmarkedLines: Set<Int>) -> [String] {
        var result: [String] = []
        result.reserveCapacity(bookmarkedLines.count)
        for (index, line) in lines.enumerated() where bookmarkedLines.contains(index + 1) {
            result.append(line)
        }
        return result
    }

    /// Text convenience wrapper over the line-array form.
    public static func removeNonBookmarkedLines(_ text: String,
                                                bookmarkedLines: Set<Int>) -> String {
        removeNonBookmarkedLines(text.components(separatedBy: "\n"),
                                 bookmarkedLines: bookmarkedLines)
            .joined(separator: "\n")
    }

    /// Inserts a blank line between every pair of lines (Notepad++ `Open Lines`).
    public static func openLines(_ text: String) -> String {
        text.components(separatedBy: "\n").joined(separator: "\n\n")
    }

    /// Collapses runs of blank lines to a single blank line and removes blank
    /// lines at the start and end of the document (Notepad++'s `Remove
    /// Unnecessary Blank and EOL`). Whitespace-only lines count as blank; every
    /// surviving line keeps its original whitespace.
    public static func removeUnnecessaryBlankLines(_ text: String) -> String {
        let isBlank = { (line: String) in line.trimmingCharacters(in: .whitespaces).isEmpty }
        var result: [String] = []
        for line in text.components(separatedBy: "\n") {
            if isBlank(line), result.isEmpty || isBlank(result[result.count - 1]) { continue }
            result.append(line)
        }
        while let last = result.last, isBlank(last) {
            result.removeLast()
        }
        return result.joined(separator: "\n")
    }

    /// Replaces every line ending with `replacement` (a single space for
    /// Notepad++'s `EOL to Space`), folding the document onto one line.
    public static func eolToWhitespace(_ text: String, replacement: String = " ") -> String {
        text.components(separatedBy: "\n").joined(separator: replacement)
    }

    // MARK: - Wave 5A: line-ops remainder

    // All operations in this section are pure text-in/text-out transforms,
    // matching the rest of `LineOps`. Callers apply them to a selection (or the
    // whole buffer when there is none) through the registry's
    // `LineCommandOps.applying`, the same way the earlier line ops are applied.

    /// Randomizes line order (N++ `Randomize Line Order`) with a Fisher-Yates
    /// shuffle. Pass `seed` for reproducible output (tests, macro replay); with
    /// no seed the system generator is used.
    public static func randomizeLines(_ text: String, seed: UInt64? = nil) -> String {
        var lines = text.components(separatedBy: "\n")
        if let seed {
            var generator = SeededRandomNumberGenerator(seed: seed)
            lines.shuffle(using: &generator)
        } else {
            lines.shuffle()
        }
        return lines.joined(separator: "\n")
    }

    /// Splits long lines at a wrap column, the Kit equivalent of N++ `Split
    /// Lines`. N++ splits at the last configured Vertical Edge column, or at
    /// the current editor width when no edge is set; neither view setting is
    /// available in the Kit, so the caller supplies the column (the registry
    /// command uses 80 by default and accepts a macro parameter override).
    ///
    /// Each line longer than `column` is broken into successive chunks of at
    /// most `column` characters; shorter lines are unchanged. Counting is by
    /// `Character` (extended grapheme cluster), not UTF-16 code unit, so emoji
    /// and accented clusters stay intact. The N++ manual documents no separate
    /// "split at caret" command, so the wrap-column form is the pinned Mac
    /// equivalent. Non-positive columns are a no-op.
    public static func splitLines(_ text: String, atColumn column: Int) -> String {
        guard column > 0 else { return text }
        return text.components(separatedBy: "\n")
            .flatMap { line -> [String] in
                guard line.count > column else { return [line] }
                var chunks: [String] = []
                var remaining = line[...]
                while remaining.count > column {
                    let boundary = remaining.index(remaining.startIndex, offsetBy: column)
                    chunks.append(String(remaining[..<boundary]))
                    remaining = remaining[boundary...]
                }
                chunks.append(String(remaining))
                return chunks
            }
            .joined(separator: "\n")
    }

    /// Joins lines by replacing their endings with a single space. This is the
    /// pure counterpart of N++ `Join Lines`; the existing `joinLines(_:)` is
    /// reused rather than duplicated, and the registry applies it to the
    /// selection (N++ requires a selection spanning two or more lines).
    public static func joinSelectedLines(_ text: String) -> String {
        joinLines(text)
    }

    /// Replaces tabs with spaces, expanding to the next tab stop of `tabWidth`
    /// (N++ `TAB to Space`). With `leadingOnly`, only tabs in the whitespace
    /// prefix of each line are converted, matching the leading-only blank-op
    /// variants; tabs after the first non-whitespace character are preserved.
    public static func tabToSpace(_ text: String,
                                  tabWidth: Int = 4,
                                  leadingOnly: Bool = false) -> String {
        let width = max(1, tabWidth)
        return text.components(separatedBy: "\n").map { line in
            var result = ""
            var column = 0
            var inLeadingWhitespace = true
            for character in line {
                if character == "\t", !leadingOnly || inLeadingWhitespace {
                    let spaces = width - (column % width)
                    result.append(String(repeating: " ", count: spaces))
                    column += spaces
                } else {
                    result.append(character)
                    column += 1
                }
                if character != " " && character != "\t" {
                    inLeadingWhitespace = false
                }
            }
            return result
        }.joined(separator: "\n")
    }

    /// Consolidates runs of spaces into tabs at tab stops of `tabWidth`
    /// (N++ `Space to TAB (All)` and `Space to TAB (Leading)`). A run is
    /// converted only where it reaches a tab stop; leftover spaces stay as
    /// spaces. `leadingOnly` restricts conversion to the whitespace prefix.
    public static func spaceToTab(_ text: String,
                                  tabWidth: Int = 4,
                                  leadingOnly: Bool = false) -> String {
        let width = max(1, tabWidth)
        return text.components(separatedBy: "\n").map { line in
            let characters = Array(line)
            var result = ""
            var column = 0
            var inLeadingWhitespace = true
            var index = 0
            while index < characters.count {
                let character = characters[index]
                if character == " ", !leadingOnly || inLeadingWhitespace {
                    var runEnd = index
                    while runEnd < characters.count, characters[runEnd] == " " {
                        runEnd += 1
                    }
                    var consumed = 0
                    let runLength = runEnd - index
                    while runLength - consumed >= width - (column % width) {
                        let step = width - (column % width)
                        result.append("\t")
                        column += step
                        consumed += step
                    }
                    if consumed < runLength {
                        result.append(String(repeating: " ", count: runLength - consumed))
                        column += runLength - consumed
                    }
                    index = runEnd
                } else {
                    result.append(character)
                    column += 1
                    if character != " " && character != "\t" {
                        inLeadingWhitespace = false
                    }
                    index += 1
                }
            }
            return result
        }.joined(separator: "\n")
    }

    /// N++ `Trim both and EOL to Space`: trim spaces and tabs from both ends
    /// of every line, then fold the document onto one line with spaces. Uses
    /// the same space/tab-only trim rule as the other blank operations and
    /// preserves the line count until the final EOL conversion.
    public static func trimBothAndEOLToSpace(_ text: String) -> String {
        eolToWhitespace(trimmingLines(text, leading: true, trailing: true))
    }
}
