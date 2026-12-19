import XCTest
@testable import HexpadKit

extension LexerDefinitionTests {
    func testLoaderProducesEquivalentTokensToLegacyDictionaryPath() {
        let source = #"""
        {
          "name": "hexpad",
          "enabled": true,
          "count": -42.5e+3,
          "nothing": null,
          "literals": "true false null",
          "escaped": "a \"quoted\" word",
          "nested": {"items": [1, 2, 3]}
        }
        """#
        let range = NSRange(location: 0, length: (source as NSString).length)

        let legacyTokens = SyntaxTokenizer.tokenize(
            source,
            rules: LexerDefinitionLoader.compiledRules(fromLegacyTable: legacyJSONRules),
            in: range
        )
        let definitionTokens = SyntaxTokenizer.tokenize(source, language: .json)

        XCTAssertFalse(definitionTokens.isEmpty)
        XCTAssertEqual(definitionTokens.map(TokenSnapshot.init),
                       legacyTokens.map(TokenSnapshot.init))

        // Whole-document coverage: the data path must not drop or overlap text.
        XCTAssertEqual(definitionTokens.reduce(0) { $0 + $1.range.length }, range.length)

        let types = Set(definitionTokens.map(\.type))
        XCTAssertTrue(types.contains(.keyword))
        XCTAssertTrue(types.contains(.string))
        XCTAssertTrue(types.contains(.number))
        XCTAssertTrue(types.contains(.punctuation))
        XCTAssertTrue(types.contains(.whitespace))

        // A keyword inside a string must stay part of the string token.
        let literals = definitionTokens.first { $0.text.contains("true false null") }
        XCTAssertEqual(literals?.type, .string)
    }

    // MARK: - Registry wiring

    func testEveryLanguageResolvesThroughTheDataDrivenPath() {
        let definitionLanguages = Set(LexerDefinitions.dataDriven.map(\.language))
        let highlightedLanguages = Set(Language.allCases
            .filter { $0 != .plain }
            .map(\.rawValue))

        XCTAssertEqual(definitionLanguages, highlightedLanguages,
                       "every non-plain Language must have a definition")
        XCTAssertEqual(LexerDefinitions.dataDriven.count, highlightedLanguages.count)

        for language in Language.allCases {
            if language == .plain {
                XCTAssertNil(LexerDefinitions.definition(for: .plain),
                             "plain must not gain a grammar")
                continue
            }

            guard let definition = LexerDefinitions.definition(for: language) else {
                XCTFail("\(language.rawValue) does not resolve through the data-driven path")
                continue
            }
            XCTAssertEqual(definition.language, language.rawValue)
            XCTAssertFalse(definition.rules.isEmpty,
                           "\(language.rawValue) has an empty definition")
            XCTAssertFalse(SyntaxTokenizer.compiledRules(for: language).isEmpty,
                           "\(language.rawValue) compiled no rules")
        }
    }

    func testUnmappedRuleNameStaysInert() {
        // JavaScript's inert "regex" rule was
        // removed from the definition rather than mapped, because mapping it to
        // an existing token type would highlight `/` division and comment text
        // as regex literals. The loader still skips any unmapped rule name, so
        // keep that guarantee covered with a synthetic definition.
        XCTAssertNil(SyntaxTokenizer.tokenTypeByName["regex"])

        let definition = LexerDefinition(
            language: "Sample",
            rules: [
                .init(name: "regex", patterns: [#"/[^/\n]*[/igmu]*"#]),
                .init(name: "keyword", patterns: [#"\blet\b"#])
            ]
        )
        XCTAssertEqual(LexerDefinitionLoader.compiledRules(from: definition).map(\.type),
                       [.keyword],
                       "an unmapped rule name must not compile into a token rule")
    }

    // MARK: - JavaScript/TypeScript regressions

    func testJavaScriptAndTypeScriptBlockCommentPatternsHaveNoRawLiteralArtifact() throws {
        for language in [Language.javascript, .typescript] {
            let definition = try XCTUnwrap(LexerDefinitions.definition(for: language))
            let comment = try XCTUnwrap(definition.rules.first { $0.name == "comment" },
                                        "\(language.rawValue) has no comment rule")
            XCTAssertEqual(comment.patterns,
                           [#"(?m)(?:^|[^\\])\/\/[^\n]*|(?ms)/\*[\s\S]*?\*/"#],
                           "\(language.rawValue) comment rule still carries the #\" artifact")
        }
    }

    func testJavaScriptDefinitionHasNoInertRegexRule() throws {
        // The JS regex-literal rule never had
        // a token type and could not be made useful without a new TokenType, so
        // it was deleted instead of left as dead data.
        let definition = try XCTUnwrap(LexerDefinitions.definition(for: .javascript))
        XCTAssertFalse(definition.rules.contains { $0.name == "regex" })
    }

    func testCompiledRulesForLanguageComeFromTheDefinition() {
        for definition in LexerDefinitions.dataDriven {
            guard let language = Language(rawValue: definition.language) else {
                XCTFail("definition language \(definition.language) is not a Language case")
                continue
            }
            let expected = LexerDefinitionLoader.compiledRules(from: definition)
            XCTAssertEqual(SyntaxTokenizer.compiledRules(for: language).map(\.regex.pattern),
                           expected.map(\.regex.pattern),
                           "\(language.rawValue) did not resolve through its definition")
        }
    }

    func testPlainLanguageStillHasNoRules() {
        XCTAssertNil(LexerDefinitions.definition(for: .plain))
        XCTAssertTrue(SyntaxTokenizer.compiledRules(for: .plain).isEmpty)

        let source = "hello world\n"
        let tokens = SyntaxTokenizer.tokenize(source, language: .plain)
        XCTAssertEqual(tokens.count, 1)
        XCTAssertEqual(tokens.first?.type, .plain)
        XCTAssertEqual(tokens.first?.text, source)
        XCTAssertEqual(tokens.first?.range,
                       NSRange(location: 0, length: (source as NSString).length))
    }

    // MARK: - Per-language token parity

    func testPythonTokenParity() { assertTokenParity(.python) }
    func testJavaScriptTokenParity() { assertTokenParity(.javascript) }
    func testTypeScriptTokenParity() { assertTokenParity(.typescript) }
    func testHTMLTokenParity() { assertTokenParity(.html) }
    func testCSSTokenParity() { assertTokenParity(.css) }
    func testMarkdownTokenParity() { assertTokenParity(.markdown) }
    func testXMLTokenParity() { assertTokenParity(.xml) }
    func testShellTokenParity() { assertTokenParity(.shell) }
    func testSwiftTokenParity() { assertTokenParity(.swift) }

    /// Tokenizes the language's sample both ways: with the pre-migration rule
    /// table (through the legacy loader) and with the migrated definition (the
    /// production path). The snapshots must match token for token.
    func assertTokenParity(_ language: Language,
                           file: StaticString = #filePath,
                           line: UInt = #line) {
        guard let table = legacyRules[language],
              let definition = LexerDefinitions.definition(for: language),
              let source = samples[language] else {
            XCTFail("missing fixture for \(language.rawValue)", file: file, line: line)
            return
        }

        let range = NSRange(location: 0, length: (source as NSString).length)
        let before = SyntaxTokenizer.tokenize(
            source,
            rules: LexerDefinitionLoader.compiledRules(fromLegacyTable: table),
            in: range
        )
        let after = SyntaxTokenizer.tokenize(
            source,
            rules: LexerDefinitionLoader.compiledRules(from: definition),
            in: range
        )
        // The production entry point must be wired to the same rules.
        let production = SyntaxTokenizer.tokenize(
            source,
            rules: SyntaxTokenizer.compiledRules(for: language),
            in: range
        )

        XCTAssertFalse(before.isEmpty, "\(language.rawValue) sample produced no tokens",
                       file: file, line: line)
        XCTAssertEqual(after.map(TokenSnapshot.init), before.map(TokenSnapshot.init),
                       "\(language.rawValue) tokens changed after migration",
                       file: file, line: line)
        XCTAssertEqual(production.map(TokenSnapshot.init), before.map(TokenSnapshot.init),
                       "\(language.rawValue) production rules differ from its definition",
                       file: file, line: line)

        // Ranges must cover the whole sample exactly once.
        XCTAssertEqual(after.reduce(0) { $0 + $1.range.length }, range.length,
                       "\(language.rawValue) tokens do not cover the sample",
                       file: file, line: line)
        XCTAssertEqual(after.map(\.text).joined(), source, file: file, line: line)
    }
}
