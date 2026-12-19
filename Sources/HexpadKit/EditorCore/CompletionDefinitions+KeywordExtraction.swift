import Foundation

extension CompletionDefinitions {

    // MARK: - Keyword literal extraction

    /// Literal words declared by one keyword pattern.
    static func literalKeywords(inPattern pattern: String) -> [String] {
        let chars = Array(stripLeadingInlineFlags(pattern))
        var words: [String] = []
        var index = 0
        while index < chars.count {
            guard let nextIndex = consumeKeywordToken(chars: chars, index: index, words: &words) else {
                break
            }
            index = nextIndex
        }
        if words.isEmpty, let word = singleLiteralKeyword(chars) {
            words.append(word)
        }
        return words
    }

    private static func consumeKeywordToken(
        chars: [Character],
        index: Int,
        words: inout [String]
    ) -> Int? {
        let character = chars[index]
        if character == "\\" {
            return index + 2
        }
        if character == "[" {
            return indexAfterCharacterClass(chars, from: index)
        }
        if character == "(" {
            return consumeGroupToken(chars: chars, index: index, words: &words)
        }
        return index + 1
    }

    private static func consumeGroupToken(
        chars: [Character],
        index: Int,
        words: inout [String]
    ) -> Int? {
        guard let contentStart = alternationContentStart(chars, at: index) else {
            guard let close = matchingParen(chars, openAt: index) else { return nil }
            return close + 1
        }
        guard let close = matchingParen(chars, openAt: index) else { return nil }
        if hasAcceptableSuffix(chars, after: close) {
            let content = Array(chars[contentStart..<close])
            for alternative in splitTopLevelAlternatives(content) {
                if let word = literalString(from: alternative) {
                    words.append(word)
                }
            }
        }
        return close + 1
    }

    /// Index just past the `(` (and any `?:`) of a plain or non-capturing
    /// alternation group opening at `index`, or `nil` when the group at
    /// `index` is not one (lookarounds, named groups, `(?flags)` tokens).
    static func alternationContentStart(_ chars: [Character], at index: Int) -> Int? {
        guard index + 1 < chars.count else { return nil }
        if chars[index + 1] != "?" {
            return index + 1
        }
        // "(?:" non-capturing group.
        if index + 2 < chars.count, chars[index + 2] == ":" {
            return index + 3
        }
        // "(?flags:" scoped group.
        var scanIndex = index + 2
        while scanIndex < chars.count, chars[scanIndex].isLetter || chars[scanIndex] == "-" {
            scanIndex += 1
        }
        if scanIndex > index + 2, scanIndex < chars.count, chars[scanIndex] == ":" {
            return scanIndex + 1
        }
        return nil
    }

    /// Whether what follows a group makes its alternatives standalone
    /// keywords: end of pattern, a word boundary, an end anchor, or a
    /// trailing lookaround guard. A group continued by `-`, a quantifier
    /// or a character class (for example the verb half of a PowerShell
    /// cmdlet pattern) is not a complete keyword on its own.
    static func hasAcceptableSuffix(_ chars: [Character], after closeIndex: Int) -> Bool {
        let next = closeIndex + 1
        guard next < chars.count else { return true }
        if chars[next] == "$" {
            return true
        }
        if chars[next] == "\\", next + 1 < chars.count, chars[next + 1] == "b" {
            return true
        }
        if chars[next] == "(", next + 1 < chars.count, chars[next + 1] == "?" {
            return true
        }
        return false
    }

    /// Index of the `)` matching the `(` at `openIndex`, honouring escapes
    /// and character classes; `nil` when the pattern ends first.
    static func matchingParen(_ chars: [Character], openAt openIndex: Int) -> Int? {
        var depth = 0
        var index = openIndex
        while index < chars.count {
            let character = chars[index]
            if character == "\\" {
                index += 2
                continue
            }
            if character == "[" {
                guard let after = indexAfterCharacterClass(chars, from: index) else { return nil }
                index = after
                continue
            }
            if character == "(" {
                depth += 1
            } else if character == ")" {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    /// Index just past the `]` closing the character class at `start`;
    /// `nil` when the pattern ends first.
    static func indexAfterCharacterClass(_ chars: [Character], from start: Int) -> Int? {
        var index = start + 1
        if index < chars.count, chars[index] == "^" {
            index += 1
        }
        if index < chars.count, chars[index] == "]" {
            index += 1
        }
        while index < chars.count {
            let character = chars[index]
            if character == "\\" {
                index += 2
                continue
            }
            if character == "]" {
                return index + 1
            }
            index += 1
        }
        return nil
    }

    /// Splits group content on top-level `|` separators.
    static func splitTopLevelAlternatives(_ content: [Character]) -> [[Character]] {
        var alternatives: [[Character]] = []
        var current: [Character] = []
        var depth = 0
        var index = 0
        while index < content.count {
            let character = content[index]
            if character == "\\" {
                if index + 1 < content.count {
                    current.append(character)
                    current.append(content[index + 1])
                    index += 2
                } else {
                    current.append(character)
                    index += 1
                }
                continue
            }
            if character == "[" {
                if let after = indexAfterCharacterClass(content, from: index) {
                    current.append(contentsOf: content[index..<after])
                    index = after
                    continue
                }
                current.append(character)
                index += 1
                continue
            }
            if character == "(" {
                depth += 1
            } else if character == ")" {
                depth -= 1
            } else if character == "|", depth == 0 {
                alternatives.append(current)
                current = []
                index += 1
                continue
            }
            current.append(character)
            index += 1
        }
        alternatives.append(current)
        return alternatives
    }

    /// The whole pattern as one literal keyword, when it is a single
    /// literal (optionally wrapped in `\b` anchors); otherwise `nil`.
    static func singleLiteralKeyword(_ chars: [Character]) -> String? {
        var sliced = chars
        while sliced.count >= 2, sliced[0] == "\\", sliced[1] == "b" {
            sliced.removeFirst(2)
        }
        while sliced.count >= 2,
              sliced[sliced.count - 2] == "\\",
              sliced[sliced.count - 1] == "b" {
            sliced.removeLast(2)
        }
        return literalString(from: sliced)
    }

    /// Unescapes a pattern fragment to the literal text it matches, or
    /// returns `nil` when the fragment contains a non-literal construct:
    /// an alphanumeric escape (`\w`, `\d`, …) or an unescaped regex
    /// metacharacter. Escaped punctuation such as `\-` or `\?` unescapes
    /// to the punctuation itself.
    static func literalString(from fragment: [Character]) -> String? {
        guard !fragment.isEmpty else { return nil }
        var result = ""
        var index = 0
        while index < fragment.count {
            let character = fragment[index]
            if character == "\\" {
                guard index + 1 < fragment.count else { return nil }
                let next = fragment[index + 1]
                guard !next.isLetter, !next.isNumber else { return nil }
                result.append(next)
                index += 2
                continue
            }
            switch character {
            case ".", "*", "+", "?", "(", ")", "[", "]", "{", "}", "^", "$", "|", " ", "\t":
                return nil
            default:
                result.append(character)
                index += 1
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Drops leading standalone inline-flag tokens (`(?scanIndex)`, `(?ms)`, …)
    /// and rewrites a leading scoped group (`(?scanIndex:…`) as `(?:…`.
    static func stripLeadingInlineFlags(_ pattern: String) -> String {
        var chars = Array(pattern)
        while chars.count >= 2, chars[0] == "(", chars[1] == "?" {
            var scanIndex = 2
            while scanIndex < chars.count, chars[scanIndex].isLetter || chars[scanIndex] == "-" {
                scanIndex += 1
            }
            guard scanIndex > 2, scanIndex < chars.count else { break }
            if chars[scanIndex] == ")" {
                chars.removeFirst(scanIndex + 1)
            } else if chars[scanIndex] == ":" {
                var rewritten: [Character] = ["(", "?", ":"]
                if scanIndex + 1 < chars.count {
                    rewritten.append(contentsOf: chars[(scanIndex + 1)...])
                }
                chars = rewritten
                break
            } else {
                break
            }
        }
        return String(chars)
    }

}
