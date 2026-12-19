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
    /// `\b(?:a|b)\b` alternations, leading inline flags such as `(?i)`,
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
            (.word, documentWords),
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

    // MARK: - Keyword literal extraction

    /// Literal words declared by one keyword pattern.
    private static func literalKeywords(inPattern pattern: String) -> [String] {
        let chars = Array(stripLeadingInlineFlags(pattern))
        var words: [String] = []
        var index = 0
        while index < chars.count {
            let ch = chars[index]
            if ch == "\\" {
                index += 2
                continue
            }
            if ch == "[" {
                guard let after = indexAfterCharacterClass(chars, from: index) else { break }
                index = after
                continue
            }
            if ch == "(" {
                guard let contentStart = alternationContentStart(chars, at: index) else {
                    // Lookaround, named group, or scoped flags: skip the
                    // whole group without extracting from it.
                    guard let close = matchingParen(chars, openAt: index) else { break }
                    index = close + 1
                    continue
                }
                guard let close = matchingParen(chars, openAt: index) else { break }
                if hasAcceptableSuffix(chars, after: close) {
                    let content = Array(chars[contentStart..<close])
                    for alternative in splitTopLevelAlternatives(content) {
                        if let word = literalString(from: alternative) {
                            words.append(word)
                        }
                    }
                }
                index = close + 1
                continue
            }
            index += 1
        }
        if words.isEmpty, let word = singleLiteralKeyword(chars) {
            words.append(word)
        }
        return words
    }

    /// Index just past the `(` (and any `?:`) of a plain or non-capturing
    /// alternation group opening at `index`, or `nil` when the group at
    /// `index` is not one (lookarounds, named groups, `(?flags)` tokens).
    private static func alternationContentStart(_ chars: [Character], at index: Int) -> Int? {
        guard index + 1 < chars.count else { return nil }
        if chars[index + 1] != "?" {
            return index + 1
        }
        // "(?:" non-capturing group.
        if index + 2 < chars.count, chars[index + 2] == ":" {
            return index + 3
        }
        // "(?flags:" scoped group.
        var i = index + 2
        while i < chars.count, chars[i].isLetter || chars[i] == "-" {
            i += 1
        }
        if i > index + 2, i < chars.count, chars[i] == ":" {
            return i + 1
        }
        return nil
    }

    /// Whether what follows a group makes its alternatives standalone
    /// keywords: end of pattern, a word boundary, an end anchor, or a
    /// trailing lookaround guard. A group continued by `-`, a quantifier
    /// or a character class (for example the verb half of a PowerShell
    /// cmdlet pattern) is not a complete keyword on its own.
    private static func hasAcceptableSuffix(_ chars: [Character], after closeIndex: Int) -> Bool {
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
    private static func matchingParen(_ chars: [Character], openAt openIndex: Int) -> Int? {
        var depth = 0
        var index = openIndex
        while index < chars.count {
            let ch = chars[index]
            if ch == "\\" {
                index += 2
                continue
            }
            if ch == "[" {
                guard let after = indexAfterCharacterClass(chars, from: index) else { return nil }
                index = after
                continue
            }
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    /// Index just past the `]` closing the character class at `start`;
    /// `nil` when the pattern ends first.
    private static func indexAfterCharacterClass(_ chars: [Character], from start: Int) -> Int? {
        var index = start + 1
        if index < chars.count, chars[index] == "^" {
            index += 1
        }
        if index < chars.count, chars[index] == "]" {
            index += 1
        }
        while index < chars.count {
            let ch = chars[index]
            if ch == "\\" {
                index += 2
                continue
            }
            if ch == "]" {
                return index + 1
            }
            index += 1
        }
        return nil
    }

    /// Splits group content on top-level `|` separators.
    private static func splitTopLevelAlternatives(_ content: [Character]) -> [[Character]] {
        var alternatives: [[Character]] = []
        var current: [Character] = []
        var depth = 0
        var index = 0
        while index < content.count {
            let ch = content[index]
            if ch == "\\" {
                if index + 1 < content.count {
                    current.append(ch)
                    current.append(content[index + 1])
                    index += 2
                } else {
                    current.append(ch)
                    index += 1
                }
                continue
            }
            if ch == "[" {
                if let after = indexAfterCharacterClass(content, from: index) {
                    current.append(contentsOf: content[index..<after])
                    index = after
                    continue
                }
                current.append(ch)
                index += 1
                continue
            }
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
            } else if ch == "|", depth == 0 {
                alternatives.append(current)
                current = []
                index += 1
                continue
            }
            current.append(ch)
            index += 1
        }
        alternatives.append(current)
        return alternatives
    }

    /// The whole pattern as one literal keyword, when it is a single
    /// literal (optionally wrapped in `\b` anchors); otherwise `nil`.
    private static func singleLiteralKeyword(_ chars: [Character]) -> String? {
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
    private static func literalString(from fragment: [Character]) -> String? {
        guard !fragment.isEmpty else { return nil }
        var result = ""
        var index = 0
        while index < fragment.count {
            let ch = fragment[index]
            if ch == "\\" {
                guard index + 1 < fragment.count else { return nil }
                let next = fragment[index + 1]
                guard !next.isLetter, !next.isNumber else { return nil }
                result.append(next)
                index += 2
                continue
            }
            switch ch {
            case ".", "*", "+", "?", "(", ")", "[", "]", "{", "}", "^", "$", "|", " ", "\t":
                return nil
            default:
                result.append(ch)
                index += 1
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Drops leading standalone inline-flag tokens (`(?i)`, `(?ms)`, …)
    /// and rewrites a leading scoped group (`(?i:…`) as `(?:…`.
    private static func stripLeadingInlineFlags(_ pattern: String) -> String {
        var chars = Array(pattern)
        while chars.count >= 2, chars[0] == "(", chars[1] == "?" {
            var i = 2
            while i < chars.count, chars[i].isLetter || chars[i] == "-" {
                i += 1
            }
            guard i > 2, i < chars.count else { break }
            if chars[i] == ")" {
                chars.removeFirst(i + 1)
            } else if chars[i] == ":" {
                var rewritten: [Character] = ["(", "?", ":"]
                if i + 1 < chars.count {
                    rewritten.append(contentsOf: chars[(i + 1)...])
                }
                chars = rewritten
                break
            } else {
                break
            }
        }
        return String(chars)
    }

    // MARK: - Function table contents

    private static let swiftFunctions: [String] = [
        "abs", "append", "assert", "assertionFailure", "contains", "debugPrint",
        "dropFirst", "dropLast", "dump", "fatalError", "filter", "first", "forEach",
        "last", "map", "max", "min", "precondition", "preconditionFailure", "prefix",
        "print", "readLine", "reduce", "removeAll", "reversed", "sorted", "split",
        "suffix",
    ]

    private static let pythonFunctions: [String] = [
        "abs", "all", "any", "ascii", "bin", "bool", "bytearray", "bytes", "callable",
        "chr", "classmethod", "complex", "delattr", "dict", "dir", "divmod", "enumerate",
        "Exception", "filter", "float", "format", "frozenset", "getattr", "hasattr",
        "hash", "help", "hex", "id", "IndexError", "input", "int", "isinstance", "iter",
        "KeyError", "len", "list", "map", "max", "memoryview", "min", "next", "object",
        "oct", "open", "ord", "pow", "print", "property", "range", "repr", "reversed",
        "round", "RuntimeError", "set", "setattr", "slice", "sorted", "staticmethod",
        "str", "sum", "super", "tuple", "type", "TypeError", "ValueError", "vars", "zip",
    ]

    private static let javascriptFunctions: [String] = [
        "alert", "Array", "atob", "BigInt", "Boolean", "btoa", "clearInterval",
        "clearTimeout", "Date", "debug", "decodeURI", "decodeURIComponent", "encodeURI",
        "encodeURIComponent", "error", "Error", "eval", "fetch", "Function", "info",
        "isFinite", "isNaN", "log", "Map", "Number", "Object", "parseFloat", "parseInt",
        "print", "Promise", "Proxy", "queueMicrotask", "Reflect", "RegExp", "require",
        "requestAnimationFrame", "Set", "setInterval", "setTimeout", "String",
        "structuredClone", "Symbol", "warn", "WeakMap", "WeakSet",
    ]

    private static let typescriptFunctions: [String] = javascriptFunctions + [
        "Awaited", "Exclude", "Extract", "InstanceType", "NonNullable", "Omit",
        "Parameters", "Partial", "Pick", "Record", "Readonly", "Required", "ReturnType",
    ]

    private static let cFunctions: [String] = [
        "abs", "abort", "acos", "asin", "assert", "atan", "atan2", "atexit", "atoi",
        "atof", "atol", "atoll", "bsearch", "calloc", "ceil", "cos", "exit", "exp",
        "fabs", "fclose", "fflush", "fgetc", "fgets", "floor", "fprintf", "fputc",
        "fputs", "fread", "free", "fscanf", "fseek", "ftell", "fwrite", "getchar",
        "getenv", "isalpha", "isdigit", "islower", "isspace", "isupper", "labs", "log",
        "log10", "malloc", "memchr", "memcmp", "memcpy", "memmove", "memset", "offsetof",
        "perror", "pow", "printf", "putchar", "puts", "qsort", "rand", "realloc",
        "remove", "rename", "rewind", "scanf", "sin", "sinh", "sizeof", "snprintf",
        "sprintf", "sqrt", "srand", "sscanf", "strcat", "strchr", "strcmp", "strcpy",
        "strdup", "strerror", "strlen", "strncat", "strncmp", "strncpy", "strrchr",
        "strstr", "strtok", "system", "tan", "tanh", "tolower", "toupper",
    ]

    private static let cppFunctions: [String] = cFunctions + [
        "accumulate", "all_of", "any_of", "begin", "cerr", "cin", "clog", "copy",
        "count", "count_if", "cout", "emplace_back", "end", "endl", "equal_range",
        "erase", "fill", "find", "find_if", "forward", "insert", "iota", "lower_bound",
        "make_pair", "make_shared", "make_unique", "max_element", "min_element", "move",
        "none_of", "pop_back", "push_back", "remove", "replace", "reverse", "rotate",
        "sort", "stable_sort", "stod", "stof", "stoi", "stol", "stoll", "swap",
        "to_string", "to_wstring", "transform", "unique", "upper_bound",
    ]

    private static let javaFunctions: [String] = [
        "abs", "add", "append", "ceil", "charAt", "clone", "concat", "contains", "cos",
        "currentTimeMillis", "endsWith", "equals", "equalsIgnoreCase", "floor", "format",
        "get", "hashCode", "indexOf", "isEmpty", "lastIndexOf", "length", "main", "max",
        "min", "nanoTime", "parseDouble", "parseFloat", "parseInt", "parseLong", "pow",
        "print", "printf", "println", "random", "remove", "replace", "round", "set",
        "sin", "size", "sleep", "split", "sqrt", "startsWith", "substring", "tan",
        "toLowerCase", "toString", "toUpperCase", "trim", "valueOf",
    ]

    private static let csharpFunctions: [String] = [
        "Abs", "Add", "All", "Any", "Average", "Ceil", "Clear", "Concat", "Contains",
        "Count", "EndsWith", "Equals", "First", "Floor", "Format", "GetHashCode",
        "IndexOf", "IsNullOrEmpty", "IsNullOrWhiteSpace", "Join", "Log", "Max", "Min",
        "Parse", "Pow", "Read", "ReadLine", "Remove", "Replace", "Reverse", "Round",
        "Select", "Single", "Sort", "Split", "StartsWith", "Substring", "Sum", "ToArray",
        "ToList", "ToLower", "ToString", "ToUpper", "Trim", "TryParse", "Where", "Write",
        "WriteLine",
    ]

    private static let goFunctions: [String] = [
        "append", "cap", "clear", "close", "complex", "copy", "delete", "Errorf", "Exit",
        "Fprint", "Fprintf", "Fprintln", "Fatal", "Fatalf", "Getenv", "imag", "Itoa",
        "len", "LookupEnv", "make", "max", "min", "new", "Now", "panic", "ParseFloat",
        "ParseInt", "print", "Print", "Printf", "println", "Println", "real", "recover",
        "Sprint", "Sprintf", "Sscanf",
    ]

    private static let rustFunctions: [String] = [
        "assert", "assert_eq", "assert_ne", "Box", "clone", "collect", "contains",
        "debug_assert", "debug_assert_eq", "dbg", "drop", "eprint", "eprintln",
        "enumerate", "Err", "expect", "filter", "fold", "format", "from", "get",
        "insert", "into", "into_iter", "iter", "len", "map", "new", "None", "ok",
        "Ok", "Option", "panic", "pop", "print", "println", "push", "remove", "Result",
        "Some", "String", "to_string", "todo", "unimplemented", "unreachable", "unwrap",
        "vec", "Vec",
    ]

    private static let rubyFunctions: [String] = [
        "attr_accessor", "attr_reader", "attr_writer", "block_given", "chomp", "clone",
        "count", "delete", "downto", "dup", "each", "extend", "format", "freeze",
        "gets", "include", "instance_of", "is_a", "kind_of", "lambda", "length", "loop",
        "map", "module_function", "open", "p", "prepend", "print", "proc", "puts",
        "raise", "rand", "readline", "readlines", "reject", "require", "require_relative",
        "respond_to", "select", "size", "sprintf", "step", "tap", "times", "to_a", "to_f",
        "to_h", "to_i", "to_s", "upto",
    ]

    private static let phpFunctions: [String] = [
        "abs", "array_keys", "array_merge", "array_pop", "array_push", "array_sum",
        "array_values", "count", "date", "die", "exit", "explode", "fclose", "fgets",
        "file_get_contents", "file_put_contents", "floatval", "floor", "fopen", "fprintf",
        "fread", "fwrite", "header", "htmlentities", "htmlspecialchars", "implode",
        "in_array", "intval", "is_array", "is_int", "is_null", "is_string", "json_decode",
        "json_encode", "lcfirst", "ltrim", "max", "mb_strlen", "mb_strtolower",
        "mb_strtoupper", "mb_substr", "min", "mktime", "mt_rand", "number_format", "pow",
        "preg_match", "preg_replace", "print", "printf", "print_r", "rand", "round",
        "rtrim", "serialize", "sort", "sprintf", "sqrt", "str_replace", "str_repeat",
        "str_split", "strchr", "strcmp", "strlen", "strtolower", "strpos", "strrpos",
        "strstr", "strtoupper", "strtotime", "substr", "time", "trim", "ucfirst",
        "ucwords", "unserialize", "var_dump",
    ]

    private static let sqlFunctions: [String] = [
        "ABS", "AVG", "CAST", "CEIL", "COALESCE", "CONCAT", "CONVERT", "COS", "COUNT",
        "CURRENT_DATE", "CURRENT_TIMESTAMP", "CURRENT_USER", "CURDATE", "DATE", "DAY",
        "EXP", "EXTRACT", "FLOOR", "GREATEST", "HOUR", "INITCAP", "LEAST", "LEFT", "LEN",
        "LENGTH", "LOG", "LOWER", "LTRIM", "MAX", "MIN", "MINUTE", "MOD", "MONTH", "NOW",
        "NULLIF", "POWER", "RANDOM", "REPLACE", "RIGHT", "ROUND", "RTRIM", "SECOND",
        "SIGN", "SIN", "SQRT", "SUBSTRING", "SUBSTR", "SUM", "TAN", "TIME", "TIMESTAMP",
        "TRIM", "UPPER", "USER", "YEAR",
    ]

    // MARK: - Signature table contents

    private static let swiftSignatures: [String: [FunctionSignature]] = [
        "print": [
            FunctionSignature(name: "print",
                              parameters: ["_ items: Any..."],
                              description: "Writes the textual representation of the items to standard output."),
            FunctionSignature(name: "print",
                              parameters: ["_ items: Any...",
                                           "separator: String = \" \"",
                                           "terminator: String = \"\\n\""],
                              description: "Writes the items with the given separator and terminator."),
        ],
        "abs": [
            FunctionSignature(name: "abs",
                              returnType: "T",
                              parameters: ["_ x: T"],
                              description: "Returns the absolute value of x."),
        ],
        "map": [
            FunctionSignature(name: "map",
                              returnType: "[T]",
                              parameters: ["_ transform: (Element) throws -> T"],
                              description: "Returns an array containing the results of mapping transform over the sequence."),
        ],
        "max": [
            FunctionSignature(name: "max",
                              returnType: "T?",
                              parameters: [],
                              description: "Returns the maximum element in the sequence."),
            FunctionSignature(name: "max",
                              returnType: "T",
                              parameters: ["_ x: T", "_ y: T"],
                              description: "Returns the greater of two comparable values."),
        ],
        "min": [
            FunctionSignature(name: "min",
                              returnType: "T?",
                              parameters: [],
                              description: "Returns the minimum element in the sequence."),
            FunctionSignature(name: "min",
                              returnType: "T",
                              parameters: ["_ x: T", "_ y: T"],
                              description: "Returns the lesser of two comparable values."),
        ],
    ]

    private static let pythonSignatures: [String: [FunctionSignature]] = [
        "print": [
            FunctionSignature(name: "print",
                              parameters: ["*objects", "sep=' '", "end='\\n'"],
                              description: "Prints objects to the text stream."),
        ],
        "len": [
            FunctionSignature(name: "len",
                              returnType: "int",
                              parameters: ["obj"],
                              description: "Return the number of items in a container."),
        ],
        "range": [
            FunctionSignature(name: "range",
                              returnType: "range",
                              parameters: ["stop"],
                              description: "Return an immutable sequence of integers."),
            FunctionSignature(name: "range",
                              returnType: "range",
                              parameters: ["start", "stop", "step"],
                              description: "Return an immutable sequence of integers."),
        ],
        "abs": [
            FunctionSignature(name: "abs",
                              parameters: ["x"],
                              description: "Return the absolute value of a number."),
        ],
        "open": [
            FunctionSignature(name: "open",
                              returnType: "TextIOWrapper",
                              parameters: ["file", "mode='r'", "encoding=None"],
                              description: "Open a file and return a corresponding file object."),
        ],
        "enumerate": [
            FunctionSignature(name: "enumerate",
                              returnType: "enumerate",
                              parameters: ["iterable", "start=0"],
                              description: "Return an enumerate object yielding index and value pairs."),
        ],
    ]

    private static let javascriptSignatures: [String: [FunctionSignature]] = [
        "parseInt": [
            FunctionSignature(name: "parseInt",
                              returnType: "number",
                              parameters: ["string", "radix"],
                              description: "Parses a string argument and returns an integer."),
        ],
        "parseFloat": [
            FunctionSignature(name: "parseFloat",
                              returnType: "number",
                              parameters: ["string"],
                              description: "Parses a string argument and returns a floating point number."),
        ],
        "setTimeout": [
            FunctionSignature(name: "setTimeout",
                              returnType: "number",
                              parameters: ["callback", "delay", "...args"],
                              description: "Calls a function after a delay in milliseconds."),
        ],
        "fetch": [
            FunctionSignature(name: "fetch",
                              returnType: "Promise<Response>",
                              parameters: ["input", "init"],
                              description: "Fetches a resource from the network."),
        ],
        "log": [
            FunctionSignature(name: "log",
                              parameters: ["...data"],
                              description: "Outputs a message to the console."),
        ],
    ]

    private static let cSignatures: [String: [FunctionSignature]] = [
        "printf": [
            FunctionSignature(name: "printf",
                              returnType: "int",
                              parameters: ["format", "..."],
                              description: "Prints formatted output to standard output."),
        ],
        "strlen": [
            FunctionSignature(name: "strlen",
                              returnType: "size_t",
                              parameters: ["str"],
                              description: "Returns the length of a string."),
        ],
        "snprintf": [
            FunctionSignature(name: "snprintf",
                              returnType: "int",
                              parameters: ["str", "size", "format", "..."],
                              description: "Writes formatted output to a sized buffer."),
        ],
        "malloc": [
            FunctionSignature(name: "malloc",
                              returnType: "void *",
                              parameters: ["size"],
                              description: "Allocates size bytes of uninitialized memory."),
        ],
        "memcpy": [
            FunctionSignature(name: "memcpy",
                              returnType: "void *",
                              parameters: ["dest", "src", "n"],
                              description: "Copies n bytes from src to dest."),
        ],
    ]

    private static let javaSignatures: [String: [FunctionSignature]] = [
        "println": [
            FunctionSignature(name: "println",
                              parameters: [],
                              description: "Prints a line terminator."),
            FunctionSignature(name: "println",
                              parameters: ["x"],
                              description: "Prints a value and then terminates the line."),
        ],
        "print": [
            FunctionSignature(name: "print",
                              parameters: ["x"],
                              description: "Prints a value without terminating the line."),
        ],
        "parseInt": [
            FunctionSignature(name: "parseInt",
                              returnType: "int",
                              parameters: ["s", "radix"],
                              description: "Parses a string as an integer in the given radix."),
        ],
        "length": [
            FunctionSignature(name: "length",
                              returnType: "int",
                              parameters: [],
                              description: "Returns the length of the sequence."),
        ],
        "substring": [
            FunctionSignature(name: "substring",
                              returnType: "String",
                              parameters: ["beginIndex"],
                              description: "Returns a substring from beginIndex to the end."),
            FunctionSignature(name: "substring",
                              returnType: "String",
                              parameters: ["beginIndex", "endIndex"],
                              description: "Returns a substring in the given range."),
        ],
        "format": [
            FunctionSignature(name: "format",
                              returnType: "String",
                              parameters: ["format", "args..."],
                              description: "Formats a string using a format string and arguments."),
        ],
    ]

    private static let goSignatures: [String: [FunctionSignature]] = [
        "len": [
            FunctionSignature(name: "len",
                              returnType: "int",
                              parameters: ["v"],
                              description: "Returns the length of v."),
        ],
        "append": [
            FunctionSignature(name: "append",
                              returnType: "Slice",
                              parameters: ["slice", "elems..."],
                              description: "Appends elements to the end of a slice."),
        ],
        "make": [
            FunctionSignature(name: "make",
                              returnType: "Type",
                              parameters: ["type", "len", "cap"],
                              description: "Allocates and initializes a slice, map or channel."),
        ],
        "copy": [
            FunctionSignature(name: "copy",
                              returnType: "int",
                              parameters: ["dst", "src"],
                              description: "Copies elements from src into dst."),
        ],
        "Printf": [
            FunctionSignature(name: "Printf",
                              returnType: "(n int, err error)",
                              parameters: ["format", "a..."],
                              description: "Formats according to a format specifier and writes to standard output."),
        ],
    ]

    private static let rustSignatures: [String: [FunctionSignature]] = [
        "println!": [
            FunctionSignature(name: "println!",
                              parameters: ["format: &str", "..."],
                              description: "Prints formatted text to stdout with a newline."),
        ],
        "format!": [
            FunctionSignature(name: "format!",
                              returnType: "String",
                              parameters: ["format: &str", "..."],
                              description: "Creates a String using interpolation of runtime expressions."),
        ],
        "vec!": [
            FunctionSignature(name: "vec!",
                              returnType: "Vec<T>",
                              parameters: ["elem: T; n: usize"],
                              description: "Creates a Vec containing n copies of elem."),
        ],
        "assert_eq!": [
            FunctionSignature(name: "assert_eq!",
                              parameters: ["left", "right"],
                              description: "Asserts that two expressions are equal to each other."),
        ],
        "len": [
            FunctionSignature(name: "len",
                              returnType: "usize",
                              parameters: [],
                              description: "Returns the number of elements in the collection."),
        ],
    ]

    private static let sqlSignatures: [String: [FunctionSignature]] = [
        "count": [
            FunctionSignature(name: "COUNT",
                              parameters: ["expr"],
                              description: "Returns the number of rows matching the expression."),
        ],
        "coalesce": [
            FunctionSignature(name: "COALESCE",
                              parameters: ["a", "b", "..."],
                              description: "Returns the first non-null value in the list."),
        ],
        "sum": [
            FunctionSignature(name: "SUM",
                              parameters: ["expr"],
                              description: "Returns the sum of a numeric expression."),
        ],
        "avg": [
            FunctionSignature(name: "AVG",
                              parameters: ["expr"],
                              description: "Returns the average value of an expression."),
        ],
        "substring": [
            FunctionSignature(name: "SUBSTRING",
                              returnType: "string",
                              parameters: ["str", "start", "length"],
                              description: "Returns part of a string."),
        ],
        "concat": [
            FunctionSignature(name: "CONCAT",
                              parameters: ["a", "b", "..."],
                              description: "Concatenates two or more strings."),
        ],
    ]

    private static let signatureTable: [Language: [String: [FunctionSignature]]] = [
        .swift: swiftSignatures,
        .python: pythonSignatures,
        .javascript: javascriptSignatures,
        .typescript: javascriptSignatures,
        .c: cSignatures,
        .java: javaSignatures,
        .go: goSignatures,
        .rust: rustSignatures,
        .sql: sqlSignatures,
    ]

    private static let functionTable: [Language: [String]] = [
        .swift: swiftFunctions,
        .python: pythonFunctions,
        .javascript: javascriptFunctions,
        .typescript: typescriptFunctions,
        .c: cFunctions,
        .cpp: cppFunctions,
        .java: javaFunctions,
        .csharp: csharpFunctions,
        .go: goFunctions,
        .rust: rustFunctions,
        .ruby: rubyFunctions,
        .php: phpFunctions,
        .sql: sqlFunctions,
    ]
}
