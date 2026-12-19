import Foundation

/// Where a completion candidate came from.
public enum CompletionKind: String {
    case word
    case keyword
    case function
}

/// One completion suggestion together with its origin.
public struct CompletionCandidate: Equatable {
    public let text: String
    public let kind: CompletionKind

    public init(text: String, kind: CompletionKind) {
        self.text = text
        self.kind = kind
    }
}

/// One function overload shown in the call-tip popup.
public struct FunctionSignature: Equatable {
    public let name: String
    public let returnType: String?
    public let parameters: [String]
    public let description: String?

    public init(name: String,
                returnType: String? = nil,
                parameters: [String] = [],
                description: String? = nil) {
        self.name = name
        self.returnType = returnType
        self.parameters = parameters
        self.description = description
    }

    /// Single-line call tip: `retVal name(param1, param2) descr`, omitting
    /// nil or empty parts.
    public var displayText: String {
        var text = ""
        if let returnType, !returnType.isEmpty {
            text += returnType + " "
        }
        text += name
        text += "(" + parameters.joined(separator: ", ") + ")"
        if let description, !description.isEmpty {
            text += " " + description
        }
        return text
    }
}

/// Per-language keyword and function completions, merged with the
/// current document's words.
///
/// Keywords are read from the language's `LexerDefinition` (the grammar the
/// tokenizer highlights with), so the completion list cannot drift from the
/// highlighting rules. Functions are a small embedded standard-library
/// table for the common languages.
public enum CompletionDefinitions {

    // MARK: - Keywords from the lexer grammar

    /// Every literal keyword the language's grammar declares, extracted
    /// from its `keyword` rules.
    ///
    /// Handles the shapes the definitions use: `\b(a|b|c)\b` and
    /// `\b(?:a|b)\b` alternations, leading inline flags such as `(?scanIndex)`,
    /// lookaround guards around the group, and single-literal patterns
    /// such as `~` or `true`. Non-literal constructs (character classes,
    /// quantifiers, wildcard dots, anchored line patterns) contribute
    /// nothing. Returns `[]` for `.plain` and for languages whose keyword
    /// rules hold no literal words.
    public static func keywords(for language: Language) -> [String] {
        guard language != .plain,
              let definition = LexerDefinitions.definition(for: language) else {
            return []
        }
        var seen = Set<String>()
        var words: [String] = []
        for rule in definition.rules where rule.name == "keyword" {
            for pattern in rule.patterns {
                for word in literalKeywords(inPattern: pattern)
                where seen.insert(word).inserted {
                    words.append(word)
                }
            }
        }
        words.sort { lhs, rhs in
            let lowerLHS = lhs.lowercased()
            let lowerRHS = rhs.lowercased()
            if lowerLHS != lowerRHS { return lowerLHS < lowerRHS }
            return lhs < rhs
        }
        return words
    }

    // MARK: - Embedded function table

    /// Common standard-library function and callable names for the
    /// languages with an embedded table; `[]` for everything else.
    public static func functions(for language: Language) -> [String] {
        guard let list = functionTable[language] else { return [] }
        var seen = Set<String>()
        var words: [String] = []
        for name in list where seen.insert(name).inserted {
            words.append(name)
        }
        words.sort { lhs, rhs in
            let lowerLHS = lhs.lowercased()
            let lowerRHS = rhs.lowercased()
            if lowerLHS != lowerRHS { return lowerLHS < lowerRHS }
            return lhs < rhs
        }
        return words
    }

    // MARK: - Function signatures

    /// Overloads for `name` in `language`, looked up case-insensitively.
    /// Returns `[]` for unknown names and for `.plain`.
    public static func overloads(for name: String,
                                 language: Language) -> [FunctionSignature] {
        guard language != .plain,
              let table = signatureTable[language] else {
            return []
        }
        return table[name.lowercased()] ?? []
    }

    // MARK: - Merged candidates

    /// Completion candidates for `prefix`: document words, language
    /// keywords and standard-library functions that start with the prefix
    /// (case-insensitively).
    ///
    /// Duplicates collapse to a single entry, preferring `.function` over
    /// `.keyword` over `.word`. Results sort functions first, then
    /// keywords, then words, alphabetically (case-insensitively) inside
    /// each kind, and are capped at `limit`. Returns `[]` for an empty
    /// prefix, a prefix shorter than `minimumLength`, or a non-positive
    /// `limit`; a candidate equal to the prefix is excluded, matching
    /// `WordCompletionModel`.
    public static func candidates(prefix: String,
                                  language: Language,
                                  documentWords: [String],
                                  minimumLength: Int,
                                  limit: Int) -> [CompletionCandidate] {
        guard !prefix.isEmpty,
              prefix.count >= minimumLength,
              limit > 0 else {
            return []
        }

        let lowerPrefix = prefix.lowercased()

        func matches(_ text: String) -> Bool {
            let lowerText = text.lowercased()
            return !text.isEmpty
                && lowerText.hasPrefix(lowerPrefix)
                && lowerText != lowerPrefix
        }

        func rank(of kind: CompletionKind) -> Int {
            switch kind {
            case .function: return 0
            case .keyword: return 1
            case .word: return 2
            }
        }

        // Insert in priority order so the first writer for a given
        // (lowercased) text wins the dedupe: function casing and kind
        // beat keyword, which beats the document word's.
        var byLowercasedText: [String: CompletionCandidate] = [:]
        let sources: [(CompletionKind, [String])] = [
            (.function, functions(for: language)),
            (.keyword, keywords(for: language)),
            (.word, documentWords)
        ]
        for (kind, texts) in sources {
            for text in texts where matches(text) {
                let key = text.lowercased()
                if byLowercasedText[key] == nil {
                    byLowercasedText[key] = CompletionCandidate(text: text, kind: kind)
                }
            }
        }

        let sorted = byLowercasedText.values.sorted { lhs, rhs in
            let rankLHS = rank(of: lhs.kind)
            let rankRHS = rank(of: rhs.kind)
            if rankLHS != rankRHS { return rankLHS < rankRHS }
            let lowerLHS = lhs.text.lowercased()
            let lowerRHS = rhs.text.lowercased()
            if lowerLHS != lowerRHS { return lowerLHS < lowerRHS }
            return lhs.text < rhs.text
        }
        return Array(sorted.prefix(limit))
    }
}
