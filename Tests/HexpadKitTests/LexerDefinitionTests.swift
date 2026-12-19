import XCTest
@testable import HexpadKit

final class LexerDefinitionTests: XCTestCase {

    /// The pre-migration JSON table, copied verbatim from
    /// `SyntaxTokenizer.languageRules` so the data-driven path can be compared
    /// against the dictionary path it replaced.
    let legacyJSONRules: [String: [String]] = [
        "keyword": [#"true"#, #"false"#, #"null"#],
        "string": [#""[^"\\]*(?:\\.[^"\\]*)*""#],
        "number": [#"-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?"#],
        "punctuation": [#"[{}\[\],:]"#]
    ]

    /// The pre-migration Swift rule tables, copied from
    /// `SyntaxTokenizer.languageRules` before the rule cleanup removed it.
    ///
    /// These fixtures are the "before" side of the per-language token-parity
    /// checks: they are compiled and tokenized exactly the way the tokenizer
    /// used to consume them.
    ///
    /// Contract change (cards c8028c4b / 8416808d): the JavaScript and
    /// TypeScript `comment` entries no longer carry the stray `#"` literal that
    /// disabled block-comment highlighting, and the inert JavaScript `regex`
    /// entry was removed. The fixtures mirror the corrected grammars so the
    /// parity checks still describe the shipped rules.
    let legacyRules: [Language: [String: [String]]] = [
        .python: [
            "keyword": [
                #"\b(def|class|if|elif|else|while|for|in|return|import|from|as|with|try|"#
                    + #"except|finally|raise|pass|break|continue|and|or|not|is|None|True|"#
                    + #"False|lambda|yield|global|nonlocal|assert|del)\b"#],
            "string": [#"(?:'''[\s\S]*?'''|\"\"\"[\s\S]*?\"\"\"|'[^']*'|\"[^\"]*\")"#],
            "comment": [#"(?m)#[^\n]*"#],
            "number": [#"\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?j?\b"#],
            "function": [#"\b[a-zA-Z_]\w*(?=\s*\()"#],
            "type": [#"\b(bool|int|float|str|list|dict|tuple|set|None|object|Any|Optional|Union|Type)\b"#]
        ],
        .javascript: [
            "keyword": [
                #"\b(const|let|var|function|if|else|elif|while|for|do|switch|case|break|"#
                    + #"continue|return|new|this|class|extends|import|export|from|default|"#
                    + #"async|await|try|catch|finally|throw|typeof|instanceof|in|of|yield|"#
                    + #"delete|void|typeof)\b"#],
            "string": [#"(?:`[^`]*`|'[^']*'|\"[^\"]*\")"#],
            "comment": [#"(?m)(?:^|[^\\])\/\/[^\n]*|(?ms)/\*[\s\S]*?\*/"#],
            "number": [#"\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?(?:n)?\b"#],
            "function": [#"\b[a-zA-Z_$]\w*(?=\s*\()"#],
            "type": [
                #"\b(String|Number|Boolean|Object|Array|Function|Symbol|undefined|null|"#
                    + #"Promise|Map|Set|WeakMap|WeakSet|RegExp|Date|Error|JSON|Math|console)\b"#]
        ],
        .typescript: [
            "keyword": [
                #"\b(const|let|var|function|if|else|while|for|switch|case|break|"#
                    + #"continue|return|new|this|class|extends|interface|type|enum|implements|"#
                    + #"import|export|from|default|async|await|try|catch|finally|throw|typeof|"#
                    + #"instanceof|in|of|yield|declare|abstract|readonly|as|is|keyof|"#
                    + #"namespace|module|package)\b"#],
            "string": [#"(?:`[^`]*`|'[^']*'|\"[^\"]*\")"#],
            "comment": [#"(?m)(?:^|[^\\])\/\/[^\n]*|(?ms)/\*[\s\S]*?\*/"#],
            "number": [#"\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?(?:n)?\b"#],
            "function": [#"\b[a-zA-Z_$]\w*(?=\s*\()"#],
            "type": [
                #"\b(String|Number|Boolean|Object|Array|Function|Symbol|undefined|null|"#
                    + #"void|never|any|unknown|true|false|Promise|Map|Set|Partial|Required|"#
                    + #"Record|Pick|Omit|Exclude|Extract|NonNullable|ReturnType|Parameters|"#
                    + #"InstanceType)\b"#]
        ],
        .html: [
            "tag": [#"<[a-zA-Z][a-zA-Z0-9]*"#],
            "closing_tag": [#"</[a-zA-Z][a-zA-Z0-9]*>"#],
            "attribute": [#"[a-zA-Z:-][a-zA-Z0-9:-]*(?=\s*=)"#],
            "string": [#""[^"\\]*(?:\\.[^"\\]*)*""#],
            "comment": [#"(?ms)<!--[\s\S]*?-->"#],
            "entity": [#"&[a-zA-Z0-9#];"#]
        ],
        .css: [
            "comment": [#"(?ms)/\*[\s\S]*?\*/"#],
            "selector": [#"[.#]?[a-zA-Z_-][a-zA-Z0-9_-]*(?=\s*\{)"#],
            "property": [#"(?m)\s([a-zA-Z-]+)\s*:"#],
            "value": [#"(?<=:)[^;{}]+(?=;)"#],
            "number": [#"\b\d+(?:\.\d+)?(%|px|em|rem|pt|vh|vw|vmin|vmax|deg|rad|turn|s|ms)?\b"#],
            "string": [#""[^"\\]*(?:\\.[^"\\]*)*""#],
            "function": [#"\b[a-zA-Z-]+(?=\()"#]
        ],
        .markdown: [
            "heading": [#"(?m)^#{1,6}\s.*"#],
            "bold": [#"\*\*[^*]+\*\*|##[^#]+##"#],
            "italic": [#"\*[^*]+\*"#],
            "code": [#"`[^`]+`"#],
            "link": [#"\[.+?\]\(.+?\)"#],
            "image": [#"\[[^\]]*\]\([^\)]*\)"#],
            "blockquote": [#"(?m)^\s*>.*"#],
            "list": [#"(?m)^\s*[-*+]\s"#],
            "hrule": [#"(?m)^\s*[-*_]{3,}\s*"#]
        ],
        .xml: [
            "tag": [#"<[a-zA-Z][a-zA-Z0-9]*"#],
            "closing_tag": [#"</[a-zA-Z][a-zA-Z0-9]*>"#],
            "attribute": [#"[a-zA-Z:-][a-zA-Z0-9:-]*(?=\s*=)"#],
            "string": [#""[^"\\]*(?:\\.[^"\\]*)*""#],
            "comment": [#"(?ms)<!--[\s\S]*?-->"#],
            "entity": [#"&[a-zA-Z0-9#];"#]
        ],
        .shell: [
            "keyword": [
                #"\b(if|then|else|elif|fi|for|while|do|done|case|esac|function|select|"#
                    + #"until|in|time|coproc)\b"#],
            "string": [#"(?:"""[\s\S]*?"""|"[^"\\]*(?:\\.[^"\\]*)*")"#],
            "comment": [#"(?m)#[^\n]*"#],
            "number": [#"\b\d+\b"#],
            "variable": [#"\$\{?[\w@#*?!$]+\}?"#],
            "function": [#"\b[a-zA-Z_][\w]*\s*\(\)"#],
            "operator": [#"[|&;<>`=\]"#]
        ],
        .swift: [
            "keyword": [
                #"\b(func|let|var|if|else|guard|for|while|switch|case|return|class|"#
                    + #"struct|enum|protocol|extension|import|public|private|internal|static|"#
                    + #"final|override|init|deinit|self|nil|try|catch|throw|throws|async|"#
                    + #"await|defer|where|in|is|as|some|any)\b"#],
            "string": [#"(?:"""[\s\S]*?"""|"[^"\\]*(?:\\.[^"\\]*)*")"#],
            "comment": [#"(?m)(?:^|[^\\])\/\/[^\n]*|(?ms)\/\*[\s\S]*?\*\/"#],
            "number": [#"\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#],
            "type": [#"\b(Int|String|Double|Bool|Array|Dictionary|Optional)\b"#],
            "function": [#"\b[a-zA-Z_]\w*(?=\s*\()"#]
        ]
    ]

    /// Small representative source per language. HTML and XML samples include
    /// embedded `<style>`/`<script>` blocks so the parity check also exercises
    /// the rules the embedded-language pass borrows.
    let samples: [Language: String] = [
        .python: "# comment\ndef greet(name):\n    if name is None:\n        return \"hello\" + str(42)\n",
        .javascript:
            "// comment\nconst greet = (name) => {\n"
            + "    /* block */\n    return `hello ${name}` + 42;\n};\n",
        .typescript:
            "// comment\ninterface User { name: string; }\n"
            + "const greet = (user: User): string => {\n    return `hi ${user.name}`;\n};\n",
        .html:
            "<div class=\"box\">Hello &amp; welcome</div>\n"
            + "<style>.card { color: red; }</style>\n<script>const x = 1;</script>\n",
        .css: "/* comment */\n.card { color: red; margin: 0px; }\n#id { padding: 1.5em; }\n",
        .markdown: "# Title\n**bold** and *italic* and `code`\n\n- item\n> quote\n[link](https://example.com)\n",
        .xml: "<?xml version=\"1.0\"?>\n<root id=\"main\"><child>text &amp; more</child></root>\n",
        .shell: "#!/bin/bash\nif [ \"$x\" = 1 ]; then\n  echo \"hello $USER\"\nfi\n",
        .swift:
            "// comment\nfunc greet(name: String) -> Bool {\n"
            + "    let count = 42\n    return name == \"world\"\n}\n"
    ]

    struct TokenSnapshot: Equatable {
        let type: TokenType
        let range: NSRange
        let text: String

        init(_ token: Token) {
            type = token.type
            range = token.range
            text = token.text
        }
    }

    // MARK: - Decoding

    func testEmbeddedJSONDefinitionDecodes() throws {
        let decoded = try LexerDefinition(json: LexerDefinition.jsonSource)

        XCTAssertEqual(decoded.language, "JSON")
        XCTAssertEqual(decoded.rules.map(\.name), ["keyword", "number", "punctuation", "string"])
        XCTAssertEqual(decoded.rules.first?.patterns, ["true", "false", "null"])
        XCTAssertEqual(decoded, LexerDefinition.json)
    }

    func testDecodedJSONPatternsMatchLegacyTable() {
        let decoded = LexerDefinition.json
        var decodedTable: [String: [String]] = [:]
        for rule in decoded.rules {
            decodedTable[rule.name] = rule.patterns
        }
        XCTAssertEqual(decodedTable, legacyJSONRules)
    }

    /// Every embedded source must decode, and its rules must be the exact
    /// patterns and rule names the Swift dictionary held before migration.
    func testDecodedDefinitionsMatchLegacyTables() {
        for (language, table) in legacyRules {
            guard let definition = LexerDefinitions.definition(for: language) else {
                XCTFail("\(language.rawValue) has no embedded definition")
                continue
            }
            var decodedTable: [String: [String]] = [:]
            for rule in definition.rules {
                decodedTable[rule.name] = rule.patterns
            }
            XCTAssertEqual(decodedTable, table,
                           "\(language.rawValue) definition drifted from the legacy table")
        }
    }

    // MARK: - Metadata

    func testJSONMetadataRoundTrips() throws {
        let definition = LexerDefinition.json

        XCTAssertNil(definition.comments, "JSON has no line or block comment syntax")
        XCTAssertEqual(definition.brackets, [
            LexerDefinition.BracketPair(open: "{", close: "}"),
            LexerDefinition.BracketPair(open: "[", close: "]")
        ])

        let decoded = try JSONDecoder().decode(LexerDefinition.self,
                                               from: JSONEncoder().encode(definition))
        XCTAssertEqual(decoded, definition)
        XCTAssertNil(decoded.comments)
        XCTAssertEqual(decoded.brackets, definition.brackets)
        XCTAssertEqual(decoded.language, "JSON")
    }

    func testCommentMetadataRoundTrips() throws {
        let definition = LexerDefinition(
            language: "Sample",
            rules: [.init(name: "keyword", patterns: ["let"])],
            comments: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
            brackets: [.init(open: "(", close: ")")]
        )

        let decoded = try JSONDecoder().decode(LexerDefinition.self,
                                               from: JSONEncoder().encode(definition))
        XCTAssertEqual(decoded, definition)
        XCTAssertEqual(decoded.comments?.linePrefix, "//")
        XCTAssertEqual(decoded.comments?.blockStart, "/*")
        XCTAssertEqual(decoded.comments?.blockEnd, "*/")
        XCTAssertEqual(decoded.brackets, [.init(open: "(", close: ")")])
    }

    // MARK: - Loader parity

    func testLoaderCompilesDefinitionRulesInPriorityOrder() {
        let rules = LexerDefinitionLoader.compiledRules(from: LexerDefinition.json)
        let legacyRules = LexerDefinitionLoader.compiledRules(fromLegacyTable: legacyJSONRules)

        XCTAssertEqual(rules.count, legacyRules.count)
        XCTAssertEqual(rules.map(\.type), [
            .keyword, .keyword, .keyword,
            .number,
            .punctuation,
            .string
        ])
        XCTAssertEqual(rules.map(\.regex.pattern), legacyRules.map(\.regex.pattern))
    }
}
