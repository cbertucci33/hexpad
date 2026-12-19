import Foundation

// MARK: - Lexer conversion

public extension UserDefineLang {

    /// Convert this UDL onto the `LexerDefinition` shape the tokenizer
    /// consumes.
    ///
    /// Notepad++ has many style categories but the tokenizer understands a
    /// small set of token types, so categories are folded onto them:
    /// keywords become `keyword`, comments become `comment`, numbers become
    /// `number`, operators become `operator`, and delimiter contents become
    /// `string` (the delimiter punctuation itself becomes `punctuation` so an
    /// unmatched delimiter is still visible).
    ///
    /// This never throws: a rule whose generated regex cannot compile is
    /// dropped by `LexerDefinitionLoader`.
    func lexerDefinition() -> LexerDefinition {
        var rules: [LexerDefinition.Rule] = []
        let casePrefix = caseInsensitive ? "(?i)" : ""

        appendCommentRules(to: &rules, casePrefix: casePrefix)
        appendDelimiterRules(to: &rules, casePrefix: casePrefix)
        appendKeywordRules(to: &rules, casePrefix: casePrefix)
        appendNumberRules(to: &rules, casePrefix: casePrefix)
        appendOperatorRules(to: &rules, casePrefix: casePrefix)

        // Structural bracket pairs from bracket-shaped delimiters.
        var brackets: [LexerDefinition.BracketPair] = []
        for pair in delimiters where Self.isBracketPair(pair) {
            let bracket = LexerDefinition.BracketPair(open: pair.open, close: pair.close)
            if !brackets.contains(bracket) {
                brackets.append(bracket)
            }
        }

        let comments: LexerDefinition.CommentSyntax?
        if lineComments.first != nil || blockCommentStart != nil || blockCommentEnd != nil {
            comments = .init(linePrefix: lineComments.first,
                             blockStart: blockCommentStart,
                             blockEnd: blockCommentEnd)
        } else {
            comments = nil
        }

        return LexerDefinition(language: name,
                               rules: rules,
                               comments: comments,
                               brackets: brackets)
    }

    /// Comments: a line comment runs to the end of its line, a block comment
    /// runs to its end marker (or to the end of the text while the user is
    /// still typing it).
    private func appendCommentRules(to rules: inout [LexerDefinition.Rule], casePrefix: String) {
        let lineAlternatives = lineComments
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
            .map(Self.escaped)
        if !lineAlternatives.isEmpty {
            rules.append(.init(
                name: "comment",
                patterns: [casePrefix + "(?:" + lineAlternatives.joined(separator: "|") + ").*"]
            ))
        }
        if let start = blockCommentStart, let end = blockCommentEnd,
           !start.isEmpty, !end.isEmpty {
            let open = Self.escaped(start)
            let close = Self.escaped(end)
            rules.append(.init(
                name: "comment",
                patterns: [casePrefix + "(?:" + open + "(?s:.*?)" + close + "|" + open + "(?s:.*))"]
            ))
        }
    }

    /// Delimiters: the whole delimited span is a string, and the markers
    /// themselves are punctuation for when no closing marker exists.
    private func appendDelimiterRules(to rules: inout [LexerDefinition.Rule], casePrefix: String) {
        for pair in delimiters where !pair.open.isEmpty && !pair.close.isEmpty {
            let open = Self.escaped(pair.open)
            let close = Self.escaped(pair.close)
            let body: String
            if let escape, !escape.isEmpty {
                body = "(?s:(?:" + Self.escaped(escape) + ".|(?!" + close + ").))*?"
            } else {
                body = "(?s:(?!" + close + ").)*?"
            }
            rules.append(.init(name: "string", patterns: [casePrefix + open + body + close]))
            rules.append(.init(
                name: "punctuation",
                patterns: [casePrefix + "(?:" + open + "|" + close + ")"]
            ))
        }
    }

    private func appendKeywordRules(to rules: inout [LexerDefinition.Rule], casePrefix: String) {
        for group in keywordGroups where !group.keywords.isEmpty {
            let alternatives = group.keywords
                .filter { !$0.isEmpty }
                .sorted { $0.count > $1.count }
                .map(Self.escaped)
            guard !alternatives.isEmpty else { continue }
            let alternation = "(?:" + alternatives.joined(separator: "|") + ")"
            let pattern: String
            if group.prefixMode {
                pattern = casePrefix + "(?<![A-Za-z0-9_])" + alternation + "[A-Za-z0-9_]*"
            } else {
                pattern = casePrefix + "(?<![A-Za-z0-9_])" + alternation + "(?![A-Za-z0-9_])"
            }
            rules.append(.init(name: "keyword", patterns: [pattern]))
        }
    }

    private func appendNumberRules(to rules: inout [LexerDefinition.Rule], casePrefix: String) {
        if let numberPattern = numberPattern() {
            rules.append(.init(name: "number", patterns: [casePrefix + numberPattern]))
        }
    }

    /// Operators: group 1 is matched anywhere, group 2 only between
    /// whitespace/boundaries.
    private func appendOperatorRules(to rules: inout [LexerDefinition.Rule], casePrefix: String) {
        if let operators = operatorAlternation(operators1) {
            rules.append(.init(name: "operator", patterns: [casePrefix + "(?:" + operators + ")"]))
        }
        if let operators = operatorAlternation(operators2) {
            rules.append(.init(
                name: "operator",
                patterns: [casePrefix + "(?<!\\S)(?:" + operators + ")(?!\\S)"]
            ))
        }
    }

    // MARK: Regex construction helpers

    /// Escape literal text for use in a regular expression.
    private static func escaped(_ value: String) -> String {
        NSRegularExpression.escapedPattern(for: value)
    }

    /// Longest-first alternation so the regex engine prefers the more
    /// specific operator (`:=` over `:`).
    private func operatorAlternation(_ operators: [String]) -> String? {
        let alternatives = operators
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
            .map(Self.escaped)
        guard !alternatives.isEmpty else { return nil }
        return alternatives.joined(separator: "|")
    }

    /// A regex matching a plain decimal number and, when the UDL declares
    /// them, prefix/suffix/extra/range flavoured numbers.
    private func numberPattern() -> String? {
        let decimal = "[0-9]+(?:\\.[0-9]+)?"

        func alternation(_ values: [String]) -> String? {
            let parts = values
                .filter { !$0.isEmpty }
                .sorted { $0.count > $1.count }
                .map(Self.escaped)
            guard !parts.isEmpty else { return nil }
            return "(?:" + parts.joined(separator: "|") + ")"
        }

        let hasConfiguration = !numbers.prefixes.isEmpty
            || !numbers.suffixes.isEmpty
            || !numbers.extras.isEmpty
            || !(numbers.range ?? "").isEmpty
        guard hasConfiguration else { return decimal }

        // Extras are character-class fragments (`A-F`, `_`, ...), so they are
        // kept mostly verbatim; only characters that would break the class are
        // escaped.
        var extraClass = ""
        for extra in numbers.extras {
            for character in extra {
                switch character {
                case "\\", "]", "^", "[":
                    extraClass += "\\" + String(character)
                default:
                    extraClass.append(character)
                }
            }
        }
        let digitClass = "0-9" + extraClass
        var bodyClass = digitClass
        if let range = numbers.range, !range.isEmpty {
            bodyClass += Self.escaped(range)
        }

        var pattern = ""
        if let prefix = alternation(numbers.prefixes) {
            pattern += prefix + "?"
        }
        pattern += "[\(digitClass)]"
        pattern += "[\(bodyClass)]*"
        if let suffix = alternation(numbers.suffixes) {
            pattern += suffix + "?"
        }

        // The configured form comes first so a longer flavoured number
        // (`0xFF`) is not cut short by the plain decimal alternative.
        return "(?:" + pattern + "|" + decimal + ")"
    }

    private static func isBracketPair(_ pair: DelimiterPair) -> Bool {
        guard pair.open.count == 1, pair.close.count == 1 else { return false }
        switch (pair.open, pair.close) {
        case ("(", ")"), ("[", "]"), ("{", "}"), ("<", ">"):
            return true
        default:
            return false
        }
    }
}
