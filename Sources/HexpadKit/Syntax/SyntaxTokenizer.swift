import Foundation
import AppKit

/// Token types for syntax highlighting
public enum TokenType: String {
    case keyword
    case string
    case comment
    case number
    case type
    case function
    case variable
    case `operator`
    case punctuation
    case whitespace
    case plain
}

/// Represents a highlighted token
public struct Token: Identifiable {
    /// Derived from the token's range. Syntax tokens never overlap, so the
    /// location is unique; deriving the id avoids allocating a UUID per token.
    public var id: Int { range.location }
    public let type: TokenType
    public let range: NSRange
    public let text: String
}

/// Resolves the comment tokens a document's language declares.
///
/// Comment tokens are metadata, not syntax rules: they are the
/// ``LexerDefinition/comments`` fields of the language's grammar. Keeping the
/// lookup here (next to `Language`) lets both the editor and tests resolve
/// them from one place.
///
/// A language that does not declare a token has no valid way to be commented,
/// so the resolvers return `nil` instead of guessing a C-family default. The
/// app uses that `nil` to disable the corresponding menu item.
public enum CommentPrefixResolver {

    /// The line-comment prefix a document's language declares, or `nil` when
    /// the language has no line-comment metadata (plain text, JSON, Diff,
    /// HTML, CSS, XML, Markdown, OCaml, or an unknown language). Falls back to
    /// a user-defined language's first non-empty line comment when the name is
    /// not a built-in language.
    public static func lineCommentPrefix(for document: DocumentModel?) -> String? {
        guard let document else { return nil }
        if let language = Language(rawValue: document.language) {
            return lineCommentPrefix(for: language)
        }
        guard let udl = UserDefineLangStore.definition(named: document.language) else {
            return nil
        }
        return udl.lineComments.first(where: { !$0.isEmpty })
    }

    /// Resolves the line prefix directly from a language.
    public static func lineCommentPrefix(for language: Language) -> String? {
        guard let prefix = LexerDefinitions.definition(for: language)?.comments?.linePrefix,
              !prefix.isEmpty else {
            return nil
        }
        return prefix
    }

    /// The block-comment delimiters a document's language declares, or `nil`
    /// when the language has no complete block pair (for example Python,
    /// Shell, YAML or JSON). Falls back to a user-defined language's block
    /// comment delimiters when the name is not a built-in language.
    public static func blockCommentDelimiters(
        for document: DocumentModel?
    ) -> (open: String, close: String)? {
        guard let document else { return nil }
        if let language = Language(rawValue: document.language) {
            return blockCommentDelimiters(for: language)
        }
        guard let udl = UserDefineLangStore.definition(named: document.language),
              let open = udl.blockCommentStart, !open.isEmpty,
              let close = udl.blockCommentEnd, !close.isEmpty else {
            return nil
        }
        return (open, close)
    }

    /// Resolves the block delimiters directly from a language.
    public static func blockCommentDelimiters(
        for language: Language
    ) -> (open: String, close: String)? {
        guard let comments = LexerDefinitions.definition(for: language)?.comments,
              let open = comments.blockStart, !open.isEmpty,
              let close = comments.blockEnd, !close.isEmpty else {
            return nil
        }
        return (open, close)
    }

    /// Encodes a language's block pair as the registry command's
    /// `"open close"` macro parameter, or `nil` when there is no pair.
    public static func blockCommentParameter(for document: DocumentModel?) -> String? {
        guard let delimiters = blockCommentDelimiters(for: document) else {
            return nil
        }
        return "\(delimiters.open) \(delimiters.close)"
    }
}

/// Regex-based syntax tokenizer
public final class SyntaxTokenizer {

    // MARK: - Rule Metadata

    /// Every highlighted language is described by a `LexerDefinition` in
    /// `LexerDefinitions.dataDriven`; `Language.plain` has no definition and
    /// therefore no compiled rules.
    ///
    /// Map rule names to token types. Shared by the definitions and the
    /// data-driven `LexerDefinitionLoader`.
    static let tokenTypeByName: [String: TokenType] = [
        "keyword": .keyword, "string": .string, "comment": .comment, "number": .number,
        "type": .type, "function": .function, "variable": .variable, "operator": .`operator`,
        "punctuation": .punctuation, "whitespace": .whitespace, "plain": .plain,
        "tag": .keyword, "closing_tag": .keyword, "attribute": .variable, "selector": .type,
        "property": .variable, "value": .string, "entity": .number, "heading": .function,
        "bold": .type, "italic": .type, "code": .string, "link": .variable, "image": .variable,
        "blockquote": .comment, "list": .`operator`, "hrule": .`operator`
    ]

    // MARK: - Compiled Regex Cache

    /// One rule, with its regex compiled exactly once per language.
    /// Internal rather than private so the data-driven loader can build the
    /// same rule set the tokenizer consumes.
    struct CompiledRule {
        let type: TokenType
        let regex: NSRegularExpression
    }

    /// A match gathered from one rule before overlapping matches are resolved.
    private struct Candidate {
        let type: TokenType
        let range: NSRange
    }

    /// NSRegularExpression is documented as thread-safe for matching, so each
    /// language's compiled rule list is built once and shared by every caller.
    private final class RegexCache {
        private let lock = NSLock()
        private var cache: [Language: [CompiledRule]] = [:]

        func rules(for language: Language, make: () -> [CompiledRule]) -> [CompiledRule] {
            lock.lock()
            defer { lock.unlock() }
            if let cached = cache[language] { return cached }
            let built = make()
            cache[language] = built
            return built
        }
    }

    private static let regexCache = RegexCache()

    static func compiledRules(for language: Language) -> [CompiledRule] {
        regexCache.rules(for: language) {
            // The cache is keyed by language, so each definition compiles once.
            // A language without a definition (`plain`) has no rules, which the
            // tokenizer renders as a single plain token.
            guard let definition = LexerDefinitions.definition(for: language) else { return [] }
            return LexerDefinitionLoader.compiledRules(from: definition)
        }
    }

    // MARK: - User Defined Languages

    /// Compiled rules for parsed Notepad++ UDLs, keyed by UDL name so repeated
    /// keystrokes reuse the same regexes instead of recompiling them.
    private final class UserDefineLangCache {
        private let lock = NSLock()
        private var cache: [String: [CompiledRule]] = [:]

        func rules(for name: String, make: () -> [CompiledRule]) -> [CompiledRule] {
            lock.lock()
            defer { lock.unlock() }
            if let cached = cache[name] { return cached }
            let built = make()
            cache[name] = built
            return built
        }

        func invalidate(named name: String) {
            lock.lock()
            cache.removeValue(forKey: name)
            lock.unlock()
        }

        func invalidateAll() {
            lock.lock()
            cache.removeAll()
            lock.unlock()
        }
    }

    private static let userDefineLangCache = UserDefineLangCache()

    static func compiledRules(for userDefineLang: UserDefineLang) -> [CompiledRule] {
        userDefineLangCache.rules(for: userDefineLang.name) {
            LexerDefinitionLoader.compiledRules(from: userDefineLang.lexerDefinition())
        }
    }

    /// Drops cached compiled rules for a named UDL so the next tokenization
    /// recompiles from the current definition.
    public static func invalidateUserDefineLangCache(named name: String) {
        userDefineLangCache.invalidate(named: name)
    }

    /// Drops all cached compiled UDL rules (used when the catalog changes).
    public static func invalidateUserDefineLangCache() {
        userDefineLangCache.invalidateAll()
    }

    // MARK: - Tokenizing

    /// Tokenize the whole text for a given language.
    public static func tokenize(_ text: String, language: Language) -> [Token] {
        let length = (text as NSString).length
        return tokenize(text, language: language, in: NSRange(location: 0, length: length))
    }

    /// Tokenize only `range` of `text`. Token ranges are absolute offsets into
    /// `text`, so callers can attribute just a viewport without touching the
    /// rest of the buffer.
    public static func tokenize(_ text: String, language: Language, in range: NSRange) -> [Token] {
        switch language {
        case .html, .xml:
            return tokenizeEmbeddedLanguages(text, language: language, in: range)
        default:
            return tokenize(text, rules: compiledRules(for: language), in: range)
        }
    }

    /// Tokenize the whole text with a parsed Notepad++ user-defined language.
    public static func tokenize(_ text: String, userDefineLang: UserDefineLang) -> [Token] {
        let length = (text as NSString).length
        return tokenize(text,
                        userDefineLang: userDefineLang,
                        in: NSRange(location: 0, length: length))
    }

    /// Tokenize only `range` of `text` with a parsed Notepad++ user-defined
    /// language. The UDL's compiled rules are cached by language name.
    public static func tokenize(_ text: String,
                                userDefineLang: UserDefineLang,
                                in range: NSRange) -> [Token] {
        tokenize(text, rules: compiledRules(for: userDefineLang), in: range)
    }

    /// Tokenize the whole text for a language identified by name.
    public static func tokenize(_ text: String, languageName: String) -> [Token] {
        let length = (text as NSString).length
        return tokenize(text, languageName: languageName, in: NSRange(location: 0, length: length))
    }

    /// Tokenize only `range` of `text` for a language identified by name.
    /// Resolution: built-in `Language(rawValue:)` -> built-in tokenization;
    /// else a matching user-defined language -> UDL tokenization;
    /// else plain text (no tokens).
    public static func tokenize(_ text: String, languageName: String, in range: NSRange) -> [Token] {
        if let language = Language(rawValue: languageName) {
            return tokenize(text, language: language, in: range)
        }
        if let udl = UserDefineLangStore.definition(named: languageName) {
            return tokenize(text, userDefineLang: udl, in: range)
        }
        return []
    }

    /// Tokenize `range` with an already-compiled rule set. This is the shared
    /// implementation behind both the language entry point and the parity
    /// checks for data-driven definitions.
    static func tokenize(_ text: String, rules: [CompiledRule], in range: NSRange) -> [Token] {
        let nsText = text as NSString
        let length = nsText.length
        guard range.location >= 0, range.length >= 0,
              range.location <= length,
              range.length <= length - range.location else {
            return []
        }

        guard !rules.isEmpty else {
            // Plain text: one token covering the requested range.
            return [Token(type: .plain, range: range, text: nsText.substring(with: range))]
        }
        guard range.length > 0 else { return [] }

        return mergedTokens(from: candidates(in: text, rules: rules, range: range),
                            text: nsText,
                            range: range)
    }

    /// Collects each rule's matches once over the whole requested range.
    ///
    /// Merging them in document order replaces the old O(tokens × rules) loop,
    /// which recompiled every regex and rescanned the remainder of the document
    /// at every token boundary.
    private static func candidates(in text: String,
                                   rules: [CompiledRule],
                                   range: NSRange) -> [Candidate] {
        var candidates: [Candidate] = []
        for rule in rules {
            for match in rule.regex.matches(in: text, options: [], range: range)
            where match.range.length > 0 {
                candidates.append(Candidate(type: rule.type, range: match.range))
            }
        }

        candidates.sort { lhs, rhs in
            if lhs.range.location != rhs.range.location {
                return lhs.range.location < rhs.range.location
            }
            if lhs.range.length != rhs.range.length {
                return lhs.range.length > rhs.range.length
            }
            return lhs.type.rawValue < rhs.type.rawValue
        }
        return candidates
    }

    /// Resolves overlapping candidates into non-overlapping tokens, filling the
    /// gaps between them.
    private static func mergedTokens(from candidates: [Candidate],
                                     text nsText: NSString,
                                     range: NSRange) -> [Token] {
        var tokens: [Token] = []
        tokens.reserveCapacity(candidates.count * 2 + 2)
        let limit = NSMaxRange(range)
        var cursor = range.location

        for candidate in candidates {
            // A match that starts inside an already-chosen token can only come
            // from a lower-priority construct (keyword inside a string, etc.).
            guard candidate.range.location >= cursor else { continue }
            guard candidate.range.location < limit else { break }

            if candidate.range.location > cursor {
                appendGap(nsText, from: cursor, to: candidate.range.location, into: &tokens)
            }

            let end = min(NSMaxRange(candidate.range), limit)
            let tokenRange = NSRange(location: candidate.range.location, length: end - candidate.range.location)
            tokens.append(Token(type: candidate.type,
                                range: tokenRange,
                                text: nsText.substring(with: tokenRange)))
            cursor = end
        }

        if cursor < limit {
            appendGap(nsText, from: cursor, to: limit, into: &tokens)
        }
        return tokens
    }

    /// Emits the unmatched run between two matches as one token instead of one
    /// token per character.
    private static func appendGap(_ text: NSString,
                                  from location: Int,
                                  to end: Int,
                                  into tokens: inout [Token]) {
        guard end > location else { return }
        let range = NSRange(location: location, length: end - location)
        var onlyWhitespace = true
        for index in location..<end {
            let character = text.character(at: index)
            if character != 0x20 && character != 0x09 && character != 0x0A && character != 0x0D {
                onlyWhitespace = false
                break
            }
        }
        tokens.append(Token(type: onlyWhitespace ? .whitespace : .plain,
                            range: range,
                            text: text.substring(with: range)))
    }

    /// Get highlight color for a token type in a theme
    public static func color(for type: TokenType, theme: Theme) -> NSColor {
        return theme.colors[type] ?? theme.foreground
    }
}
