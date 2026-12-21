import Foundation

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
        let sourceText = text as NSString
        let length = sourceText.length
        guard caret >= 0, caret <= length, length > 0 else { return nil }

        let tokens = scanTokens(in: sourceText)
        guard let anchorIndex = tokens.firstIndex(where: { tokenTouchesCaret($0, caret: caret) }) else {
            return nil
        }
        let anchor = tokens[anchorIndex]
        guard !anchor.isSelfClosing else { return nil }

        if anchor.isClosing {
            return backwardMatchingTagName(anchor: anchor, anchorIndex: anchorIndex, tokens: tokens)
        }
        return forwardMatchingTagName(anchor: anchor, anchorIndex: anchorIndex, tokens: tokens)
    }

    /// Name of the nearest unclosed opening tag before `caret`, ignoring
    /// comments, declarations, processing instructions and self-closing tags.
    /// Used by HTML/XML close-tag auto-insert when the user types `</`.
    public static func unmatchedOpenTagName(in text: String, before caret: Int) -> String? {
        let sourceText = text as NSString
        guard caret >= 0, caret <= sourceText.length else { return nil }
        let tokens = scanTokens(in: sourceText)
        var stack: [String] = []
        for token in tokens {
            guard NSMaxRange(token.tokenRange) <= caret else { break }
            if token.isSelfClosing || token.name.isEmpty { continue }
            if token.isClosing {
                if let index = stack.lastIndex(where: { namesEqual($0, token.name) }) {
                    stack.removeSubrange(index..<stack.count)
                }
            } else {
                stack.append(token.name)
            }
        }
        return stack.last
    }

    private static func backwardMatchingTagName(
        anchor: TagToken,
        anchorIndex: Int,
        tokens: [TagToken]
    ) -> [NSRange]? {
        var depth = 0
        var index = anchorIndex
        while index >= 0 {
            let token = tokens[index]
            if isRelevant(token: token, for: anchor) {
                depth += token.isClosing ? 1 : -1
                if !token.isClosing && depth == 0 {
                    return [token.nameRange, anchor.nameRange]
                }
            }
            index -= 1
        }
        return nil
    }

    private static func forwardMatchingTagName(
        anchor: TagToken,
        anchorIndex: Int,
        tokens: [TagToken]
    ) -> [NSRange]? {
        var depth = 0
        var index = anchorIndex
        while index < tokens.count {
            let token = tokens[index]
            if isRelevant(token: token, for: anchor) {
                depth += token.isClosing ? -1 : 1
                if token.isClosing && depth == 0 {
                    return [anchor.nameRange, token.nameRange]
                }
            }
            index += 1
        }
        return nil
    }

    private static func isRelevant(token: TagToken, for anchor: TagToken) -> Bool {
        !token.isSelfClosing && namesEqual(token.name, anchor.name)
    }

    // MARK: - Scanning

    private static func scanTokens(in sourceText: NSString) -> [TagToken] {
        let length = sourceText.length
        var tokens: [TagToken] = []
        var index = 0

        while index < length {
            let character = sourceText.character(at: index)

            // Skip HTML/XML comments <!-- ... -->
            if character == 60 /* < */, startsComment(sourceText, at: index) {
                if let end = findCommentEnd(sourceText, from: index + 4) {
                    index = end
                    continue
                } else {
                    break
                }
            }

            guard character == 60 /* < */ else {
                index += 1
                continue
            }

            // Parse a tag token.
            if let token = parseTag(in: sourceText, at: index) {
                // Skip declarations / processing instructions / bogus names.
                if !token.name.isEmpty {
                    tokens.append(token)
                }
                index = max(index + 1, token.tokenRange.location + token.tokenRange.length)
            } else {
                index += 1
            }
        }

        return tokens
    }

    private static func parseTag(in sourceText: NSString, at start: Int) -> TagToken? {
        let length = sourceText.length
        guard start < length, sourceText.character(at: start) == 60 else { return nil }
        var index = start + 1
        guard index < length else { return nil }

        // Skip processing instructions / declarations like <!DOCTYPE or <?
        let first = sourceText.character(at: index)
        if first == 63 /* ? */ || first == 33 /* ! */ {
            // Find the closing '>' (naive; comments handled earlier).
            if let end = findTagEnd(in: sourceText, from: index + 1) {
                return TagToken(name: "", nameRange: NSRange(location: NSNotFound, length: 0),
                                tokenRange: NSRange(location: start, length: end - start),
                                isClosing: false, isSelfClosing: true)
            }
            return nil
        }

        var isClosing = false
        if first == 47 /* / */ {
            isClosing = true
            index += 1
        }

        guard index < length, isNameStart(sourceText.character(at: index)) else {
            // Not a tag we recognize (e.g. "< 1").
            return nil
        }

        let nameStart = index
        index += 1
        while index < length, isNameChar(sourceText.character(at: index)) {
            index += 1
        }
        let nameLength = index - nameStart
        let name = sourceText.substring(with: NSRange(location: nameStart, length: nameLength))

        // Scan to end of tag, tracking quotes so '>' inside quotes doesn't end it.
        guard let end = findTagEnd(in: sourceText, from: index) else {
            // Unterminated tag; treat as a token to the end.
            let tokenRange = NSRange(location: start, length: length - start)
            let nameRange = NSRange(location: nameStart, length: nameLength)
            return TagToken(name: name, nameRange: nameRange, tokenRange: tokenRange,
                            isClosing: isClosing, isSelfClosing: false)
        }

        let tokenRange = NSRange(location: start, length: end - start)
        let nameRange = NSRange(location: nameStart, length: nameLength)

        // Self-closing if '/>' appears (ignoring trailing space).
        let isSelfClosing = !isClosing && isSelfClosingToken(in: sourceText, range: tokenRange)
        return TagToken(name: name, nameRange: nameRange, tokenRange: tokenRange,
                        isClosing: isClosing, isSelfClosing: isSelfClosing)
    }

    private static func findTagEnd(in sourceText: NSString, from index: Int) -> Int? {
        let length = sourceText.length
        var scanIndex = index
        var activeQuote: unichar?
        while scanIndex < length {
            let character = sourceText.character(at: scanIndex)
            if let currentQuote = activeQuote {
                if character == currentQuote { activeQuote = nil }
                scanIndex += 1
                continue
            }
            if character == 34 /* " */ || character == 39 /* ' */ {
                activeQuote = character
                scanIndex += 1
                continue
            }
            if character == 62 /* > */ {
                return scanIndex + 1
            }
            scanIndex += 1
        }
        return nil
    }

    private static func isSelfClosingToken(in sourceText: NSString, range: NSRange) -> Bool {
        // Look for '/' before the final '>' , skipping whitespace.
        var index = range.location + range.length - 2 // index of char before '>'
        let minIndex = range.location
        while index > minIndex {
            let character = sourceText.character(at: index)
            if character == 32 || character == 9 || character == 10 || character == 13 {
                index -= 1
                continue
            }
            return character == 47 /* / */
        }
        return false
    }

    private static func startsComment(_ sourceText: NSString, at index: Int) -> Bool {
        let length = sourceText.length
        guard index + 4 <= length else { return false }
        return sourceText.character(at: index) == 60     // <
            && sourceText.character(at: index + 1) == 33  // !
            && sourceText.character(at: index + 2) == 45  // -
            && sourceText.character(at: index + 3) == 45  // -
    }

    private static func findCommentEnd(_ sourceText: NSString, from index: Int) -> Int? {
        let length = sourceText.length
        var scanIndex = index
        while scanIndex + 3 <= length {
            let isDashDash = sourceText.character(at: scanIndex) == 45
                && sourceText.character(at: scanIndex + 1) == 45
            let isClose = sourceText.character(at: scanIndex + 2) == 62
            if isDashDash && isClose {
                return scanIndex + 3
            }
            scanIndex += 1
        }
        return nil
    }

    private static func tokenTouchesCaret(_ token: TagToken, caret: Int) -> Bool {
        // "Inside or adjacent to" the tag: caret within [tokenStart, tokenEnd] inclusive.
        let start = token.tokenRange.location
        let end = token.tokenRange.location + token.tokenRange.length
        return caret >= start && caret <= end
    }

    private static func namesEqual(_ leftName: String, _ rightName: String) -> Bool {
        leftName.caseInsensitiveCompare(rightName) == .orderedSame
    }

    private static func isNameStart(_ character: unichar) -> Bool {
        switch character {
        case 65...90, 97...122: // A-Z a-z
            return true
        default:
            return false
        }
    }

    private static func isNameChar(_ character: unichar) -> Bool {
        switch character {
        case 65...90, 97...122, 48...57, 58, 46, 95, 45: // A-Z a-z 0-9 : . _ -
            return true
        default:
            return false
        }
    }
}
