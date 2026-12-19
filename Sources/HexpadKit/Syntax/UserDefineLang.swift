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
