import Foundation

/// A parsed multi-term query: every term in `terms` must occur on a line and
/// no term in `exclusions` may occur.
public struct MultiTermQuery: Equatable {
    public let terms: [String]
    public let exclusions: [String]

    public init(terms: [String], exclusions: [String]) {
        self.terms = terms
        self.exclusions = exclusions
    }
}

/// The two ways a multi-term query can be malformed.
public enum MultiTermQueryError: Error, Equatable {
    case unterminatedQuote
    case tooManyTerms
}

/// One matching line: its 1-based line number and the UTF-16 range of the line
/// content (excluding the LF and a trailing CR).
public struct LineMatch: Equatable {
    public let line: Int
    public let range: NSRange

    public init(line: Int, range: NSRange) {
        self.line = line
        self.range = range
    }
}

/// Kit-only multi-term line search, shared by the UI and by tests.
///
/// The query grammar is deliberately small: whitespace separates terms,
/// double quotes group a phrase, and a leading `-` excludes a term. Matching is
/// literal (no regex) and case-insensitive unless asked otherwise.
public enum MultiTermSearch {

    /// Upper bound on the number of lines `filterLines` will return.
    public static let maxLineResults = 5000

    /// Upper bound on the number of included plus excluded terms.
    public static let maxTerms = 32

    /// Parses `query` into included and excluded terms.
    ///
    /// Empty terms are dropped, so `""`, a lone `-` or extra whitespace never
    /// produce an entry. Duplicate terms are kept as written.
    public static func parse(_ query: String) -> Result<MultiTermQuery, MultiTermQueryError> {
        let characters = Array(query)
        var index = 0
        var terms: [String] = []
        var exclusions: [String] = []

        while index < characters.count {
            while index < characters.count, characters[index].isWhitespace {
                index += 1
            }
            guard index < characters.count else { break }

            let token: (text: String, isExclusion: Bool)
            switch scanToken(characters, index: &index) {
            case .success(let scanned):
                token = scanned
            case .failure(let error):
                return .failure(error)
            }

            guard !token.text.isEmpty else { continue }
            guard terms.count + exclusions.count < maxTerms else {
                return .failure(.tooManyTerms)
            }
            if token.isExclusion {
                exclusions.append(token.text)
            } else {
                terms.append(token.text)
            }
        }

        return .success(MultiTermQuery(terms: terms, exclusions: exclusions))
    }

    /// Scans one whitespace-delimited token starting at `index`, consuming it.
    ///
    /// A leading `-` marks the token as an exclusion; `\-` keeps the hyphen as
    /// part of the term instead. Quotes group whitespace into the same token
    /// and are removed from the result.
    private static func scanToken(
        _ characters: [Character],
        index: inout Int
    ) -> Result<(text: String, isExclusion: Bool), MultiTermQueryError> {
        var isExclusion = false
        if characters[index] == "-" {
            isExclusion = true
            index += 1
        } else if characters[index] == "\\",
                  index + 1 < characters.count,
                  characters[index + 1] == "-" {
            // Skip the backslash; the loop below keeps the literal hyphen.
            index += 1
        }

        var text = String()
        var inQuote = false
        while index < characters.count {
            let character = characters[index]
            if character == "\"" {
                inQuote.toggle()
                index += 1
                continue
            }
            if !inQuote, character.isWhitespace {
                break
            }
            text.append(character)
            index += 1
        }

        guard !inQuote else { return .failure(.unterminatedQuote) }
        return .success((text, isExclusion))
    }

    /// Whether `line` satisfies `query`: all included terms occur and no
    /// excluded term occurs. An empty include list never matches.
    public static func matches(line: String, query: MultiTermQuery, caseSensitive: Bool) -> Bool {
        guard !query.terms.isEmpty else { return false }
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]

        for term in query.terms where line.range(of: term, options: options) == nil {
            return false
        }
        for term in query.exclusions where line.range(of: term, options: options) != nil {
            return false
        }
        return true
    }

    /// Parses `query` and returns the matching lines of `text`, in order.
    ///
    /// Lines are split on LF only, matching ``LineIndex``. Each range starts at
    /// the line's first UTF-16 unit and stops before the LF and a trailing CR.
    /// A malformed query yields no results, and at most ``maxLineResults``
    /// matches are returned.
    public static func filterLines(in text: String,
                                   query: String,
                                   caseSensitive: Bool) -> [LineMatch] {
        guard case .success(let parsed) = parse(query) else { return [] }

        let nsText = text as NSString
        let lineIndex = LineIndex(text)
        var results: [LineMatch] = []
        results.reserveCapacity(min(lineIndex.count, maxLineResults))

        for lineNumber in 1...lineIndex.count {
            let start = lineIndex.firstCharIndex(of: lineNumber)
            let end = lineNumber < lineIndex.count
                ? lineIndex.firstCharIndex(of: lineNumber + 1)
                : lineIndex.textLength
            let range = contentRange(in: nsText, start: start, end: end)
            let line = nsText.substring(with: range)
            guard matches(line: line, query: parsed, caseSensitive: caseSensitive) else {
                continue
            }
            results.append(LineMatch(line: lineNumber, range: range))
            if results.count == maxLineResults { break }
        }

        return results
    }

    /// The line range with the LF and a trailing CR removed.
    private static func contentRange(in text: NSString, start: Int, end: Int) -> NSRange {
        var length = end - start
        if length > 0, text.character(at: start + length - 1) == 0x0A {
            length -= 1
        }
        if length > 0, text.character(at: start + length - 1) == 0x0D {
            length -= 1
        }
        return NSRange(location: start, length: length)
    }
}
