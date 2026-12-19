import Foundation

/// A language definition parsed from a Notepad++ UDL file.
///
/// Notepad++ stores user-defined languages in `userDefineLang.xml` (one
/// `<UserLang>` child per language) or in individual XML files under
/// `userDefineLangs/`. This model keeps the pieces the tokenizer can use and
/// ignores the rest: unknown elements and attributes are skipped and every
/// packed list is decoded defensively, so a partially malformed file still
/// yields a usable language instead of failing the whole load.
public struct UserDefineLang: Equatable {

    // MARK: - Nested model

    /// One `<Keywords name="KeywordsN">` list.
    public struct KeywordGroup: Equatable {
        /// Canonical group name (`Keywords1` ... `Keywords8`).
        public var name: String
        public var keywords: [String]
        /// `<Prefix KeywordsN="yes">`: a keyword also matches longer words
        /// that start with it.
        public var prefixMode: Bool

        public init(name: String, keywords: [String], prefixMode: Bool = false) {
            self.name = name
            self.keywords = keywords
            self.prefixMode = prefixMode
        }
    }

    /// Number syntax from the `<Keywords name="Numbers, ...">` entries.
    public struct NumberStyle: Equatable {
        /// Strings that may lead a number (`0x`, `$`, ...).
        public var prefixes: [String]
        /// Strings that may trail a number (`h`, `%`, ...).
        public var suffixes: [String]
        /// Extra characters/strings allowed inside a number.
        public var extras: [String]
        /// Separator between the two ends of a numeric range (for example `-`).
        public var range: String?

        public init(prefixes: [String] = [],
                    suffixes: [String] = [],
                    extras: [String] = [],
                    range: String? = nil) {
            self.prefixes = prefixes
            self.suffixes = suffixes
            self.extras = extras
            self.range = range
        }
    }

    /// One open/close delimiter pair (a string, parenthesis, comment-like
    /// region, ...).
    public struct DelimiterPair: Equatable {
        public var open: String
        public var close: String

        public init(open: String, close: String) {
            self.open = open
            self.close = close
        }
    }

    /// Folding triggers. They are metadata for a folding pass rather than
    /// highlighting rules, so they are parsed and preserved but not turned
    /// into tokens.
    public struct FolderRules: Equatable {
        public var code1Open: [String] = []
        public var code1Middle: [String] = []
        public var code1Close: [String] = []
        public var code2Open: [String] = []
        public var code2Middle: [String] = []
        public var code2Close: [String] = []
        public var commentOpen: [String] = []
        public var commentMiddle: [String] = []
        public var commentClose: [String] = []

        public init(code1Open: [String] = [],
                    code1Middle: [String] = [],
                    code1Close: [String] = [],
                    code2Open: [String] = [],
                    code2Middle: [String] = [],
                    code2Close: [String] = [],
                    commentOpen: [String] = [],
                    commentMiddle: [String] = [],
                    commentClose: [String] = []) {
            self.code1Open = code1Open
            self.code1Middle = code1Middle
            self.code1Close = code1Close
            self.code2Open = code2Open
            self.code2Middle = code2Middle
            self.code2Close = code2Close
            self.commentOpen = commentOpen
            self.commentMiddle = commentMiddle
            self.commentClose = commentClose
        }
    }

    // MARK: - Stored properties

    /// Name from the `<UserLang name="...">` attribute.
    public let name: String
    /// File extensions (without dots) from the `ext` attribute.
    public let extensions: [String]
    /// `<Global caseIgnored="yes">`: keywords match case-insensitively.
    public let caseInsensitive: Bool
    /// Keyword groups in `Keywords1` ... `Keywords8` order.
    public let keywordGroups: [KeywordGroup]
    /// Line-comment triggers (usually one, but the packed format allows more).
    public let lineComments: [String]
    public let blockCommentStart: String?
    public let blockCommentEnd: String?
    public let numbers: NumberStyle
    /// Operators matched even when touching other text (`1+2`).
    public let operators1: [String]
    /// Operators that only match when surrounded by whitespace (`1 + 2`).
    public let operators2: [String]
    /// Up to eight open/close delimiter pairs.
    public let delimiters: [DelimiterPair]
    /// Escape sequence used inside delimiter pairs (for example `\`).
    public let escape: String?
    public let folderRules: FolderRules

    public init(name: String,
                extensions: [String] = [],
                caseInsensitive: Bool = false,
                keywordGroups: [KeywordGroup] = [],
                lineComments: [String] = [],
                blockCommentStart: String? = nil,
                blockCommentEnd: String? = nil,
                numbers: NumberStyle = NumberStyle(),
                operators1: [String] = [],
                operators2: [String] = [],
                delimiters: [DelimiterPair] = [],
                escape: String? = nil,
                folderRules: FolderRules = FolderRules()) {
        self.name = name
        self.extensions = extensions
        self.caseInsensitive = caseInsensitive
        self.keywordGroups = keywordGroups
        self.lineComments = lineComments
        self.blockCommentStart = blockCommentStart
        self.blockCommentEnd = blockCommentEnd
        self.numbers = numbers
        self.operators1 = operators1
        self.operators2 = operators2
        self.delimiters = delimiters
        self.escape = escape
        self.folderRules = folderRules
    }
}

// MARK: - Loading

public extension UserDefineLang {

    /// Parse every `<UserLang>` child of a `userDefineLang.xml` document.
    ///
    /// Unknown elements and attributes are ignored. Throws only when the XML
    /// itself cannot be parsed.
    static func parse(xml: String) throws -> [UserDefineLang] {
        guard let data = xml.data(using: .utf8) else {
            throw UserDefineLangError.invalidXML
        }
        let parser = XMLParser(data: data)
        let delegate = XMLDelegate()
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? UserDefineLangError.invalidXML
        }
        return delegate.languages
    }

    /// Load `directory/userDefineLang.xml` plus every `*.xml` file under
    /// `directory/userDefineLangs/`.
    ///
    /// Missing and malformed files are skipped; the result is ordered by file
    /// name within each location and main-file languages come first.
    static func loadAll(from directory: URL) -> [UserDefineLang] {
        let fileManager = FileManager.default
        var languages: [UserDefineLang] = []

        let mainFile = directory.appendingPathComponent("userDefineLang.xml")
        if let xml = try? String(contentsOf: mainFile, encoding: .utf8),
           let parsed = try? parse(xml: xml) {
            languages.append(contentsOf: parsed)
        }

        let subdirectory = directory.appendingPathComponent("userDefineLangs")
        if let files = try? fileManager.contentsOfDirectory(
            at: subdirectory,
            includingPropertiesForKeys: nil
        ) {
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where file.pathExtension.lowercased() == "xml" {
                if let xml = try? String(contentsOf: file, encoding: .utf8),
                   let parsed = try? parse(xml: xml) {
                    languages.append(contentsOf: parsed)
                }
            }
        }

        return languages
    }
}

/// Errors raised while reading UDL documents.
public enum UserDefineLangError: Error, Equatable {
    /// The supplied XML could not be parsed.
    case invalidXML
}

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

        // Comments: a line comment runs to the end of its line, a block
        // comment runs to its end marker (or to the end of the text while the
        // user is still typing it).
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

        // Delimiters: the whole delimited span is a string, and the markers
        // themselves are punctuation for when no closing marker exists.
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

        // Keyword groups.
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

        // Numbers.
        if let numberPattern = numberPattern() {
            rules.append(.init(name: "number", patterns: [casePrefix + numberPattern]))
        }

        // Operators: group 1 is matched anywhere, group 2 only between
        // whitespace/boundaries.
        if let operators = operatorAlternation(operators1) {
            rules.append(.init(name: "operator", patterns: [casePrefix + "(?:" + operators + ")"]))
        }
        if let operators = operatorAlternation(operators2) {
            rules.append(.init(
                name: "operator",
                patterns: [casePrefix + "(?<!\\S)(?:" + operators + ")(?!\\S)"]
            ))
        }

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

// MARK: - XML parsing

/// Collects `<UserLang>` elements from a UDL document.
private final class XMLDelegate: NSObject, XMLParserDelegate {

    var languages: [UserDefineLang] = []

    private var builder: Builder?
    private var keywordListName: String?
    private var keywordListText = ""

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "UserLang":
            builder = Builder(attributes: attributeDict)

        case "Global":
            guard builder != nil else { return }
            if let value = attribute(attributeDict, "caseIgnored"),
               value.caseInsensitiveCompare("yes") == .orderedSame
                || value == "1"
                || value.caseInsensitiveCompare("true") == .orderedSame {
                builder?.caseInsensitive = true
            }
            if let value = attribute(attributeDict, "commentLine"), !value.isEmpty {
                builder?.globalCommentLine = value
            }
            if let value = attribute(attributeDict, "commentStart"), !value.isEmpty {
                builder?.globalCommentStart = value
            }
            if let value = attribute(attributeDict, "commentEnd"), !value.isEmpty {
                builder?.globalCommentEnd = value
            }

        case "Prefix":
            guard builder != nil else { return }
            for (key, value) in attributeDict {
                guard key.lowercased().hasPrefix("keywords") else { continue }
                let index = Int(key.drop(while: { !$0.isNumber })) ?? 1
                builder?.prefixModes[index] = value.caseInsensitiveCompare("yes") == .orderedSame
                    || value == "1"
            }

        case "Keywords":
            keywordListName = attributeDict["name"]
            keywordListText = ""

        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if keywordListName != nil {
            keywordListText += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard keywordListName != nil else { return }
        keywordListText += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "Keywords":
            if let name = keywordListName {
                builder?.apply(keywordList: keywordListText, named: name)
            }
            keywordListName = nil
            keywordListText = ""

        case "UserLang":
            if let builder {
                languages.append(builder.build())
            }
            builder = nil

        default:
            break
        }
    }

    private func attribute(_ attributes: [String: String], _ name: String) -> String? {
        if let value = attributes[name] { return value }
        let lowered = name.lowercased()
        for (key, value) in attributes where key.lowercased() == lowered {
            return value
        }
        return nil
    }

    /// Mutable state for one `<UserLang>` element.
    private struct Builder {
        var name = ""
        var extensions: [String] = []
        var caseInsensitive = false
        var globalCommentLine: String?
        var globalCommentStart: String?
        var globalCommentEnd: String?

        var prefixModes: [Int: Bool] = [:]
        var keywords: [Int: [String]] = [:]
        var lineComments: [String] = []
        var blockStart: String?
        var blockEnd: String?
        var numbers = UserDefineLang.NumberStyle()
        var operators1: [String] = []
        var operators2: [String] = []
        var delimiterSlots: [Int: String] = [:]
        var folderRules = UserDefineLang.FolderRules()

        init(attributes: [String: String]) {
            name = attributes["name"] ?? ""
            extensions = (attributes["ext"] ?? "")
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
        }

        mutating func apply(keywordList text: String, named rawName: String) {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = name.lowercased()

            if let index = Self.keywordGroupIndex(lowered) {
                keywords[index, default: []].append(contentsOf: Self.tokens(in: text))
                return
            }

            switch lowered {
            case "comments":
                let entries = UserDefineLang.packedEntries(text)
                for entry in entries where !entry.value.isEmpty {
                    switch entry.id {
                    case 0:
                        lineComments.append(entry.value)
                    case 1:
                        if blockStart == nil { blockStart = entry.value }
                    case 2:
                        if blockEnd == nil { blockEnd = entry.value }
                    case 3:
                        if blockStart == nil { blockStart = entry.value }
                    case 4:
                        if blockEnd == nil { blockEnd = entry.value }
                    default:
                        break
                    }
                }

            case "numbers, prefix1", "numbers, prefix2", "numbers, prefix":
                numbers.prefixes.append(contentsOf: Self.tokens(in: text))

            case "numbers, suffix1", "numbers, suffix2", "numbers, suffix":
                numbers.suffixes.append(contentsOf: Self.tokens(in: text))

            case "numbers, extras1", "numbers, extras2", "numbers, extra":
                numbers.extras.append(contentsOf: Self.tokens(in: text))

            case "numbers, range":
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { numbers.range = value }

            case "operators1":
                operators1.append(contentsOf: Self.tokens(in: text))

            case "operators2":
                operators2.append(contentsOf: Self.tokens(in: text))

            case "delimiters":
                // Packed slots: even ids below 16 are a pair's open marker,
                // odd ids its close marker, and slot 16 is the escape. Later
                // duplicates of a slot replace earlier ones, matching how
                // Notepad++ fills its fixed slot array.
                for entry in UserDefineLang.packedEntries(text) where !entry.value.isEmpty {
                    delimiterSlots[entry.id] = entry.value
                }

            case "folders in code1, open":
                folderRules.code1Open = Self.tokens(in: text)
            case "folders in code1, middle":
                folderRules.code1Middle = Self.tokens(in: text)
            case "folders in code1, close":
                folderRules.code1Close = Self.tokens(in: text)
            case "folders in code2, open":
                folderRules.code2Open = Self.tokens(in: text)
            case "folders in code2, middle":
                folderRules.code2Middle = Self.tokens(in: text)
            case "folders in code2, close":
                folderRules.code2Close = Self.tokens(in: text)
            case "folders in comment, open":
                folderRules.commentOpen = Self.tokens(in: text)
            case "folders in comment, middle":
                folderRules.commentMiddle = Self.tokens(in: text)
            case "folders in comment, close":
                folderRules.commentClose = Self.tokens(in: text)

            default:
                break
            }
        }

        /// `KeywordsN`, plus the older `instreN` and `typeN` spellings.
        static func keywordGroupIndex(_ loweredName: String) -> Int? {
            for prefix in ["keywords", "instre", "type"] where loweredName.hasPrefix(prefix) {
                let suffix = loweredName.dropFirst(prefix.count)
                if suffix.isEmpty { return 1 }
                if let index = Int(suffix), (1...8).contains(index) { return index }
            }
            return nil
        }

        /// Split a keyword/operator list on whitespace, honouring the double
        /// quotes Notepad++ uses for phrases that contain spaces.
        static func tokens(in text: String) -> [String] {
            var tokens: [String] = []
            var current = ""
            var quoted = false
            for character in text {
                if character == "\"" {
                    quoted.toggle()
                } else if !quoted && character.isWhitespace {
                    if !current.isEmpty {
                        tokens.append(current)
                        current = ""
                    }
                } else {
                    current.append(character)
                }
            }
            if !current.isEmpty { tokens.append(current) }
            return tokens
        }

        func build() -> UserDefineLang {
            var lineComments = self.lineComments
            if let global = globalCommentLine, !global.isEmpty,
               !lineComments.contains(global) {
                lineComments.append(global)
            }
            let blockStart = self.blockStart ?? globalCommentStart
            let blockEnd = self.blockEnd ?? globalCommentEnd

            let groups: [UserDefineLang.KeywordGroup] = (1...8).compactMap { index in
                guard let words = keywords[index], !words.isEmpty else { return nil }
                return UserDefineLang.KeywordGroup(
                    name: "Keywords\(index)",
                    keywords: words,
                    prefixMode: prefixModes[index] ?? false
                )
            }

            let pairs: [UserDefineLang.DelimiterPair] = (0..<8).compactMap { index in
                let open = delimiterSlots[index * 2] ?? ""
                let close = delimiterSlots[index * 2 + 1] ?? ""
                guard !open.isEmpty, !close.isEmpty else { return nil }
                return UserDefineLang.DelimiterPair(open: open, close: close)
            }

            return UserDefineLang(
                name: name,
                extensions: extensions,
                caseInsensitive: caseInsensitive,
                keywordGroups: groups,
                lineComments: lineComments,
                blockCommentStart: blockStart,
                blockCommentEnd: blockEnd,
                numbers: numbers,
                operators1: operators1,
                operators2: operators2,
                delimiters: pairs,
                escape: delimiterSlots[16],
                folderRules: folderRules
            )
        }
    }
}

// MARK: - Packed lists

extension UserDefineLang {

    /// Decode Notepad++'s packed list format: a two-digit slot id followed by
    /// the slot value, all separated by whitespace (for example
    /// `00# 01/* 02*/`). Tokens that do not start with two digits continue the
    /// previous value, which is how values containing spaces survive.
    fileprivate static func packedEntries(_ raw: String) -> [(id: Int, value: String)] {
        var entries: [(id: Int, value: String)] = []
        for token in raw.split(whereSeparator: { $0.isWhitespace }) {
            let characters = Array(token)
            if characters.count >= 2, let id = Int(String(characters[0...1])) {
                entries.append((id, String(characters.dropFirst(2))))
            } else if !entries.isEmpty {
                entries[entries.count - 1].value += " " + token
            }
        }
        return entries
    }
}

// MARK: - XML serialization

public extension UserDefineLang {

    /// Serialize this language as one `<UserLang>` element.
    ///
    /// The output uses the same element and packed-list spellings
    /// ``parse(xml:)`` reads, so a language that came from a file (or from the
    /// Define Your Language dialog) survives a save/load round trip. Empty
    /// optional sections are omitted rather than written as empty elements.
    func xmlEntry() -> String {
        var lines: [String] = []

        var attributes = "name=\"\(Self.xmlEscaped(name))\""
        let extensionList = extensions.filter { !$0.isEmpty }.joined(separator: " ")
        if !extensionList.isEmpty {
            attributes += " ext=\"\(Self.xmlEscaped(extensionList))\""
        }
        lines.append("<UserLang \(attributes)>")

        if caseInsensitive {
            lines.append("    <Global caseIgnored=\"yes\"/>")
        }

        // Prefix modes live on their own element; the parser matches them to
        // keyword groups by the KeywordsN attribute name.
        let prefixAttributes = keywordGroups.enumerated().compactMap { offset, group -> String? in
            guard group.prefixMode else { return nil }
            return "Keywords\(Self.keywordIndex(for: group, fallback: offset + 1))=\"yes\""
        }
        if !prefixAttributes.isEmpty {
            lines.append("    <Prefix \(prefixAttributes.joined(separator: " "))/>")
        }

        // Comments use the packed slot format: 0 line comment, 1/2 block
        // start/end (3/4 are Notepad++'s alternates and are not modelled).
        var commentSlots: [String] = []
        for comment in lineComments where !comment.isEmpty {
            commentSlots.append(Self.packedSlot(0, comment))
        }
        if let blockCommentStart, !blockCommentStart.isEmpty {
            commentSlots.append(Self.packedSlot(1, blockCommentStart))
        }
        if let blockCommentEnd, !blockCommentEnd.isEmpty {
            commentSlots.append(Self.packedSlot(2, blockCommentEnd))
        }
        if !commentSlots.isEmpty {
            lines.append(Self.keywordElement("Comments", commentSlots.joined(separator: " ")))
        }

        for (offset, group) in keywordGroups.enumerated() {
            let text = Self.serializedTokens(group.keywords)
            guard !text.isEmpty else { continue }
            let index = Self.keywordIndex(for: group, fallback: offset + 1)
            lines.append(Self.keywordElement("Keywords\(index)", text))
        }

        let prefixes = Self.serializedTokens(numbers.prefixes)
        if !prefixes.isEmpty { lines.append(Self.keywordElement("Numbers, Prefix1", prefixes)) }
        let suffixes = Self.serializedTokens(numbers.suffixes)
        if !suffixes.isEmpty { lines.append(Self.keywordElement("Numbers, Suffix1", suffixes)) }
        let extras = Self.serializedTokens(numbers.extras)
        if !extras.isEmpty { lines.append(Self.keywordElement("Numbers, Extras1", extras)) }
        if let range = numbers.range?.trimmingCharacters(in: .whitespacesAndNewlines),
           !range.isEmpty {
            lines.append(Self.keywordElement("Numbers, Range", range))
        }

        let operators1Text = Self.serializedTokens(operators1)
        if !operators1Text.isEmpty { lines.append(Self.keywordElement("Operators1", operators1Text)) }
        let operators2Text = Self.serializedTokens(operators2)
        if !operators2Text.isEmpty { lines.append(Self.keywordElement("Operators2", operators2Text)) }

        // Delimiter pairs fill fixed packed slots: even ids open a pair, odd
        // ids close it, and slot 16 is the escape sequence.
        var delimiterSlots: [String] = []
        for (index, pair) in delimiters.prefix(8).enumerated() {
            if !pair.open.isEmpty { delimiterSlots.append(Self.packedSlot(index * 2, pair.open)) }
            if !pair.close.isEmpty { delimiterSlots.append(Self.packedSlot(index * 2 + 1, pair.close)) }
        }
        if let escape, !escape.isEmpty {
            delimiterSlots.append(Self.packedSlot(16, escape))
        }
        if !delimiterSlots.isEmpty {
            lines.append(Self.keywordElement("Delimiters", delimiterSlots.joined(separator: " ")))
        }

        func appendFolderRule(_ values: [String], _ name: String) {
            let text = Self.serializedTokens(values)
            guard !text.isEmpty else { return }
            lines.append(Self.keywordElement(name, text))
        }
        appendFolderRule(folderRules.code1Open, "Folders in code1, open")
        appendFolderRule(folderRules.code1Middle, "Folders in code1, middle")
        appendFolderRule(folderRules.code1Close, "Folders in code1, close")
        appendFolderRule(folderRules.code2Open, "Folders in code2, open")
        appendFolderRule(folderRules.code2Middle, "Folders in code2, middle")
        appendFolderRule(folderRules.code2Close, "Folders in code2, close")
        appendFolderRule(folderRules.commentOpen, "Folders in comment, open")
        appendFolderRule(folderRules.commentMiddle, "Folders in comment, middle")
        appendFolderRule(folderRules.commentClose, "Folders in comment, close")

        lines.append("</UserLang>")
        return lines.joined(separator: "\n")
    }

    // MARK: Serialization helpers

    /// Escape the five XML metacharacters. The same form is safe in attribute
    /// values and in element text, so callers do not have to pick.
    private static func xmlEscaped(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)
        for character in value {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            default: result.append(character)
            }
        }
        return result
    }

    private static func keywordElement(_ name: String, _ text: String) -> String {
        "    <Keywords name=\"\(xmlEscaped(name))\">\(xmlEscaped(text))</Keywords>"
    }

    /// Two-digit packed slot id followed by its value.
    private static func packedSlot(_ id: Int, _ value: String) -> String {
        String(format: "%02d", id) + value
    }

    /// Join tokens the way Notepad++ stores them. Tokens containing
    /// whitespace are wrapped in double quotes, which the parser understands.
    private static func serializedTokens(_ tokens: [String]) -> String {
        tokens
            .filter { !$0.isEmpty }
            .map { token in
                token.contains(where: { $0.isWhitespace }) ? "\"\(token)\"" : token
            }
            .joined(separator: " ")
    }

    /// The `KeywordsN` index a group serializes as. Groups built by the parser
    /// already carry that name; a hand-built group falls back to its position.
    private static func keywordIndex(for group: KeywordGroup, fallback: Int) -> Int {
        let lowered = group.name.lowercased()
        for prefix in ["keywords", "instre", "type"] where lowered.hasPrefix(prefix) {
            if let index = Int(lowered.dropFirst(prefix.count)), (1...8).contains(index) {
                return index
            }
        }
        return min(max(fallback, 1), 8)
    }
}
