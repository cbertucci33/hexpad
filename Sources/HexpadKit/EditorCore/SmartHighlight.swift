import Foundation

/// Pure helpers for "smart" word occurrence highlighting.
///
/// All offsets are UTF-16 code-unit offsets (matching `NSString`/`NSRange`),
/// the same convention used by `BraceMatcher` and the editor.
public enum SmartHighlight {

    /// The identifier token (`A-Z a-z 0-9 _`) touching or immediately before or
    /// after `caret`, or `nil` when the caret is not in or adjacent to a word.
    ///
    /// - Parameters:
    ///   - text: The document text.
    ///   - caret: UTF-16 caret offset.
    /// - Returns: The word range in UTF-16 units, or `nil`.
    public static func wordRange(in text: String, caret: Int) -> NSRange? {
        let sourceText = text as NSString
        let length = sourceText.length
        guard caret >= 0, caret <= length else { return nil }

        // Prefer the character immediately before the caret, then the one at
        // the caret (caret between word chars counts as "in/adjacent").
        if caret > 0, isWordUnit(sourceText.character(at: caret - 1)) {
            return wordRange(aroundUTF16Offset: caret - 1, in: sourceText)
        }
        if caret < length, isWordUnit(sourceText.character(at: caret)) {
            return wordRange(aroundUTF16Offset: caret, in: sourceText)
        }
        return nil
    }

    /// Every occurrence of `word` in `text`, found by plain substring search.
    ///
    /// - Parameters:
    ///   - word: The word to search for. An empty word yields no results.
    ///   - text: The document text.
    ///   - caseSensitive: When `false`, comparison ignores ASCII case.
    ///   - wholeWord: When `true`, a match is kept only when it is not adjacent
    ///     to an identifier character (`A-Z a-z 0-9 _`) on either side.
    /// - Returns: Matching UTF-16 ranges in document order, capped at 5000 hits.
    public static func ranges(ofWord word: String,
                              in text: String,
                              caseSensitive: Bool,
                              wholeWord: Bool) -> [NSRange] {
        let needle = word as NSString
        let haystack = text as NSString
        let needleLength = needle.length
        let haystackLength = haystack.length
        guard needleLength > 0, needleLength <= haystackLength else { return [] }

        let options: NSString.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        var results: [NSRange] = []
        results.reserveCapacity(16)

        var searchLocation = 0
        while searchLocation <= haystackLength - needleLength {
            let remaining = haystackLength - searchLocation
            let found = haystack.range(of: word,
                                       options: options,
                                       range: NSRange(location: searchLocation, length: remaining))
            guard found.location != NSNotFound else { break }

            if !wholeWord || isWholeWord(found, in: haystack) {
                results.append(found)
                if results.count >= 5000 { break }
            }

            // Advance by at least one code unit to avoid stalling on a
            // zero-length-like edge case; normal matches advance past the hit.
            let next = found.location + max(1, found.length)
            if next <= searchLocation { break }
            searchLocation = next
        }
        return results
    }

    // MARK: - Private

    private static func wordRange(aroundUTF16Offset offset: Int, in sourceText: NSString) -> NSRange {
        let length = sourceText.length
        var start = offset
        while start > 0, isWordUnit(sourceText.character(at: start - 1)) {
            start -= 1
        }
        var end = offset + 1
        while end < length, isWordUnit(sourceText.character(at: end)) {
            end += 1
        }
        return NSRange(location: start, length: end - start)
    }

    private static func isWholeWord(_ range: NSRange, in sourceText: NSString) -> Bool {
        if range.location > 0 {
            let before = sourceText.character(at: range.location - 1)
            if isWordUnit(before) { return false }
        }
        let end = range.location + range.length
        if end < sourceText.length {
            let after = sourceText.character(at: end)
            if isWordUnit(after) { return false }
        }
        return true
    }

    /// Identifier characters: `A-Z a-z 0-9 _`.
    private static func isWordUnit(_ unit: unichar) -> Bool {
        switch unit {
        case 48...57, 65...90, 97...122, 95: // 0-9 A-Z a-z _
            return true
        default:
            return false
        }
    }
}
