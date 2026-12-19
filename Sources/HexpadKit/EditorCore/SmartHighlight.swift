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
        let ns = text as NSString
        let length = ns.length
        guard caret >= 0, caret <= length else { return nil }

        // Prefer the character immediately before the caret, then the one at
        // the caret (caret between word chars counts as "in/adjacent").
        if caret > 0, isWordUnit(ns.character(at: caret - 1)) {
            return wordRange(aroundUTF16Offset: caret - 1, in: ns)
        }
        if caret < length, isWordUnit(ns.character(at: caret)) {
            return wordRange(aroundUTF16Offset: caret, in: ns)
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

    private static func wordRange(aroundUTF16Offset offset: Int, in ns: NSString) -> NSRange {
        let length = ns.length
        var start = offset
        while start > 0, isWordUnit(ns.character(at: start - 1)) {
            start -= 1
        }
        var end = offset + 1
        while end < length, isWordUnit(ns.character(at: end)) {
            end += 1
        }
        return NSRange(location: start, length: end - start)
    }

    private static func isWholeWord(_ range: NSRange, in ns: NSString) -> Bool {
        if range.location > 0 {
            let before = ns.character(at: range.location - 1)
            if isWordUnit(before) { return false }
        }
        let end = range.location + range.length
        if end < ns.length {
            let after = ns.character(at: end)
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

/// Pure helper for matching HTML/XML tag names around the caret.
///
/// Offsets are UTF-16 code-unit offsets.
public enum TagMatcher {

    private struct TagToken {
        let name: String
        let nameRange: NSRange
        /// Range of the full `<...>` token.
        let tokenRange: NSRange
        let isClosing: Bool
        let isSelfClosing: Bool
    }

    /// When the caret is inside or adjacent to an opening or closing tag
    /// `<name ...>` / `</name>`, returns the UTF-16 ranges of the two matching
    /// tag names (the opening tag name and its paired closing tag name).
    ///
    /// Uses a simple stack scan of `<...>` tokens and ignores tags inside
    /// `<!-- -->` comments. Returns `nil` when no pair is found.
    public static func matchingTagRanges(in text: String, caret: Int) -> [NSRange]? {
        let ns = text as NSString
        let length = ns.length
        guard caret >= 0, caret <= length, length > 0 else { return nil }

        let tokens = scanTokens(in: ns)
        guard !tokens.isEmpty else { return nil }

        // Find the tag token the caret is inside or adjacent to.
        guard let anchorIndex = tokens.firstIndex(where: { tokenTouchesCaret($0, caret: caret) }) else {
            return nil
        }
        let anchor = tokens[anchorIndex]
        guard !anchor.isSelfClosing else { return nil }

        if anchor.isClosing {
            // Scan backward for the matching opener.
            var depth = 0
            var i = anchorIndex
            while i >= 0 {
                let token = tokens[i]
                if token.isSelfClosing || !namesEqual(token.name, anchor.name) {
                    i -= 1
                    continue
                }
                if token.isClosing {
                    depth += 1
                } else {
                    depth -= 1
                    if depth == 0 {
                        return [token.nameRange, anchor.nameRange]
                    }
                }
                i -= 1
            }
        } else {
            // Scan forward for the matching closer.
            var depth = 0
            var i = anchorIndex
            while i < tokens.count {
                let token = tokens[i]
                if token.isSelfClosing || !namesEqual(token.name, anchor.name) {
                    i += 1
                    continue
                }
                if !token.isClosing {
                    depth += 1
                } else {
                    depth -= 1
                    if depth == 0 {
                        return [anchor.nameRange, token.nameRange]
                    }
                }
                i += 1
            }
        }

        return nil
    }

    // MARK: - Scanning

    private static func scanTokens(in ns: NSString) -> [TagToken] {
        let length = ns.length
        var tokens: [TagToken] = []
        var i = 0

        while i < length {
            let ch = ns.character(at: i)

            // Skip HTML/XML comments <!-- ... -->
            if ch == 60 /* < */, startsComment(ns, at: i) {
                if let end = findCommentEnd(ns, from: i + 4) {
                    i = end
                    continue
                } else {
                    break
                }
            }

            guard ch == 60 /* < */ else {
                i += 1
                continue
            }

            // Parse a tag token.
            if let token = parseTag(in: ns, at: i) {
                // Skip declarations / processing instructions / bogus names.
                if !token.name.isEmpty {
                    tokens.append(token)
                }
                i = max(i + 1, token.tokenRange.location + token.tokenRange.length)
            } else {
                i += 1
            }
        }

        return tokens
    }

    private static func parseTag(in ns: NSString, at start: Int) -> TagToken? {
        let length = ns.length
        guard start < length, ns.character(at: start) == 60 else { return nil }
        var i = start + 1
        guard i < length else { return nil }

        // Skip processing instructions / declarations like <!DOCTYPE or <?
        let first = ns.character(at: i)
        if first == 63 /* ? */ || first == 33 /* ! */ {
            // Find the closing '>' (naive; comments handled earlier).
            if let end = findTagEnd(in: ns, from: i + 1) {
                return TagToken(name: "", nameRange: NSRange(location: NSNotFound, length: 0),
                                tokenRange: NSRange(location: start, length: end - start),
                                isClosing: false, isSelfClosing: true)
            }
            return nil
        }

        var isClosing = false
        if first == 47 /* / */ {
            isClosing = true
            i += 1
        }

        guard i < length, isNameStart(ns.character(at: i)) else {
            // Not a tag we recognize (e.g. "< 1").
            return nil
        }

        let nameStart = i
        i += 1
        while i < length, isNameChar(ns.character(at: i)) {
            i += 1
        }
        let nameLength = i - nameStart
        let name = ns.substring(with: NSRange(location: nameStart, length: nameLength))

        // Scan to end of tag, tracking quotes so '>' inside quotes doesn't end it.
        guard let end = findTagEnd(in: ns, from: i) else {
            // Unterminated tag; treat as a token to the end.
            let tokenRange = NSRange(location: start, length: length - start)
            let nameRange = NSRange(location: nameStart, length: nameLength)
            return TagToken(name: name, nameRange: nameRange, tokenRange: tokenRange,
                            isClosing: isClosing, isSelfClosing: false)
        }

        let tokenRange = NSRange(location: start, length: end - start)
        let nameRange = NSRange(location: nameStart, length: nameLength)

        // Self-closing if '/>' appears (ignoring trailing space).
        let isSelfClosing = !isClosing && isSelfClosingToken(in: ns, range: tokenRange)
        return TagToken(name: name, nameRange: nameRange, tokenRange: tokenRange,
                        isClosing: isClosing, isSelfClosing: isSelfClosing)
    }

    private static func findTagEnd(in ns: NSString, from index: Int) -> Int? {
        let length = ns.length
        var i = index
        var quote: unichar? = nil
        while i < length {
            let ch = ns.character(at: i)
            if let q = quote {
                if ch == q { quote = nil }
                i += 1
                continue
            }
            if ch == 34 /* " */ || ch == 39 /* ' */ {
                quote = ch
                i += 1
                continue
            }
            if ch == 62 /* > */ {
                return i + 1
            }
            i += 1
        }
        return nil
    }

    private static func isSelfClosingToken(in ns: NSString, range: NSRange) -> Bool {
        // Look for '/' before the final '>' , skipping whitespace.
        var i = range.location + range.length - 2 // index of char before '>'
        let minIndex = range.location
        while i > minIndex {
            let ch = ns.character(at: i)
            if ch == 32 || ch == 9 || ch == 10 || ch == 13 {
                i -= 1
                continue
            }
            return ch == 47 /* / */
        }
        return false
    }

    private static func startsComment(_ ns: NSString, at index: Int) -> Bool {
        let length = ns.length
        guard index + 4 <= length else { return false }
        return ns.character(at: index) == 60     // <
            && ns.character(at: index + 1) == 33  // !
            && ns.character(at: index + 2) == 45  // -
            && ns.character(at: index + 3) == 45  // -
    }

    private static func findCommentEnd(_ ns: NSString, from index: Int) -> Int? {
        let length = ns.length
        var i = index
        while i + 3 <= length {
            if ns.character(at: i) == 45 && ns.character(at: i + 1) == 45 && ns.character(at: i + 2) == 62 {
                return i + 3
            }
            i += 1
        }
        return nil
    }

    private static func tokenTouchesCaret(_ token: TagToken, caret: Int) -> Bool {
        // "Inside or adjacent to" the tag: caret within [tokenStart, tokenEnd] inclusive.
        let start = token.tokenRange.location
        let end = token.tokenRange.location + token.tokenRange.length
        return caret >= start && caret <= end
    }

    private static func namesEqual(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }

    private static func isNameStart(_ ch: unichar) -> Bool {
        switch ch {
        case 65...90, 97...122: // A-Z a-z
            return true
        default:
            return false
        }
    }

    private static func isNameChar(_ ch: unichar) -> Bool {
        switch ch {
        case 65...90, 97...122, 48...57, 58, 46, 95, 45: // A-Z a-z 0-9 : . _ -
            return true
        default:
            return false
        }
    }
}
