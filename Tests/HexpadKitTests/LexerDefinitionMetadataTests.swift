import XCTest
@testable import HexpadKit

/// Metadata coverage for the data-driven definitions.
///
/// These tests describe the editing structure of each language (comments,
/// bracket pairs, and Markdown's heading folds) rather than its highlighting.
/// `LexerDefinitionTests` remains the guard that the regex rules are unchanged.
final class LexerDefinitionMetadataTests: XCTestCase {

    // MARK: - Fixtures

    /// Expected comment syntax per language. JSON is absent because JSON has
    /// no comment form at all and therefore keeps `comments` nil.
    let expectedComments: [Language: LexerDefinition.CommentSyntax] = [
        .python: .init(linePrefix: "#"),
        .javascript: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .typescript: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .html: .init(blockStart: "<!--", blockEnd: "-->"),
        .css: .init(blockStart: "/*", blockEnd: "*/"),
        .markdown: .init(blockStart: "<!--", blockEnd: "-->"),
        .xml: .init(blockStart: "<!--", blockEnd: "-->"),
        .shell: .init(linePrefix: "#"),
        .swift: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .cLanguage: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .cpp: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .csharp: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .java: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .kotlin: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .ruby: .init(linePrefix: "#", blockStart: "=begin", blockEnd: "=end"),
        .goLanguage: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .rust: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .php: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .sql: .init(linePrefix: "--", blockStart: "/*", blockEnd: "*/"),
        .yaml: .init(linePrefix: "#"),
        .toml: .init(linePrefix: "#"),
        .ini: .init(linePrefix: ";"),
        .lua: .init(linePrefix: "--", blockStart: "--[[", blockEnd: "]]"),
        .rLanguage: .init(linePrefix: "#"),
        .perl: .init(linePrefix: "#", blockStart: "=pod", blockEnd: "=cut"),
        .matlab: .init(linePrefix: "%", blockStart: "%{", blockEnd: "%}"),
        .haskell: .init(linePrefix: "--", blockStart: "{-", blockEnd: "-}"),
        .scala: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .clojure: .init(linePrefix: ";"),
        .dart: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .ocaml: .init(blockStart: "(*", blockEnd: "*)"),
        .erlang: .init(linePrefix: "%"),
        .racket: .init(linePrefix: ";", blockStart: "#|", blockEnd: "|#"),
        .fsharp: .init(linePrefix: "//", blockStart: "(*", blockEnd: "*)"),
        .groovy: .init(linePrefix: "//", blockStart: "/*", blockEnd: "*/"),
        .nim: .init(linePrefix: "#", blockStart: "#[", blockEnd: "]#"),
        .zig: .init(linePrefix: "//"),
        .batch: .init(linePrefix: "rem "),
        .cmake: .init(linePrefix: "#"),
        .makefile: .init(linePrefix: "#"),
        .powershell: .init(linePrefix: "#", blockStart: "<#", blockEnd: "#>"),
        .latex: .init(linePrefix: "%"),
        .mmixal: .init(linePrefix: "%")
    ]

    let curly = LexerDefinition.BracketPair(open: "{", close: "}")
    let paren = LexerDefinition.BracketPair(open: "(", close: ")")
    let square = LexerDefinition.BracketPair(open: "[", close: "]")
    let angle = LexerDefinition.BracketPair(open: "<", close: ">")

    func definition(for language: Language,
                    file: StaticString = #filePath,
                    line: UInt = #line) -> LexerDefinition? {
        guard let definition = LexerDefinitions.definition(for: language) else {
            XCTFail("\(language.rawValue) has no definition", file: file, line: line)
            return nil
        }
        return definition
    }

    func offset(of needle: String,
                in text: String,
                from start: Int = 0) -> Int {
        let nsText = text as NSString
        let found = nsText.range(of: needle,
                                 options: [],
                                 range: NSRange(location: start,
                                                length: nsText.length - start))
        XCTAssertNotEqual(found.location, NSNotFound, "missing \(needle) in fixture")
        return found.location
    }

    // MARK: - Comment metadata

    /// Every language that has comment syntax must declare it; `plain` has no
    /// definition, and JSON is the one highlighted language with no comment
    /// form.
    func testEveryLanguageExceptJSONHasNonEmptyCommentMetadata() {
        let highlighted = Set(Language.allCases.filter { $0 != .plain })
        XCTAssertEqual(Set(LexerDefinitions.dataDriven.map(\.language)),
                       Set(highlighted.map(\.rawValue)))

        for definition in LexerDefinitions.dataDriven {
            // JSON and Diff have no comment syntax; declaring one would be
            // wrong (unified diffs carry no comment construct at all).
            if definition.language == Language.json.rawValue
                || definition.language == Language.diff.rawValue {
                XCTAssertNil(definition.comments,
                             "\(definition.language) has no comment syntax; declaring one would be wrong")
                continue
            }

            guard let comments = definition.comments else {
                XCTFail("\(definition.language) has no comment metadata")
                continue
            }
            let hasLine = !(comments.linePrefix ?? "").isEmpty
            let hasBlock = !(comments.blockStart ?? "").isEmpty
                && !(comments.blockEnd ?? "").isEmpty
            XCTAssertTrue(hasLine || hasBlock,
                          "\(definition.language) declares no usable comment form")
            if hasBlock {
                // Smalltalk opens and closes a block comment with the same
                // double quote, so identical delimiters are correct there.
                if definition.language == Language.smalltalk.rawValue {
                    XCTAssertEqual(comments.blockStart, "\"")
                    XCTAssertEqual(comments.blockEnd, "\"")
                } else {
                    XCTAssertNotEqual(comments.blockStart, comments.blockEnd,
                                      "\(definition.language) block delimiters are identical")
                }
            }
        }
    }

    /// A block-comment start without an end (or the reverse) would make the
    /// fold model ignore the pair silently, so definitions must set both or
    /// neither.
    func testBlockCommentDelimitersAreAlwaysPaired() {
        for definition in LexerDefinitions.dataDriven {
            guard let comments = definition.comments else { continue }
            XCTAssertEqual(comments.blockStart == nil,
                           comments.blockEnd == nil,
                           "\(definition.language) has a half-declared block comment")
        }
    }

    func testCommentMetadataMatchesEachLanguage() {
        XCTAssertNil(LexerDefinition.json.comments)

        for (language, expected) in expectedComments {
            guard let definition = definition(for: language) else { continue }
            XCTAssertEqual(definition.comments, expected,
                           "\(language.rawValue) comment metadata is wrong")
        }
    }

    // MARK: - Bracket metadata

    private func expectedBracketMetadata() -> [Language: [LexerDefinition.BracketPair]] {
        let allThree = [curly, paren, square]
        return [
            .json: [curly, square], .python: allThree, .javascript: allThree, .typescript: allThree,
            .html: [], .css: allThree, .markdown: [], .xml: [], .shell: allThree, .swift: allThree,
            .cLanguage: allThree, .cpp: allThree, .csharp: allThree, .java: allThree, .kotlin: allThree,
            .ruby: allThree, .goLanguage: allThree, .rust: allThree, .php: allThree, .sql: [paren],
            .yaml: [curly, square], .toml: [curly, square], .ini: [square], .lua: allThree,
            .rLanguage: allThree, .perl: allThree, .matlab: allThree, .haskell: allThree, .scala: allThree,
            .clojure: allThree, .dart: allThree, .ocaml: allThree, .erlang: allThree, .racket: allThree,
            .fsharp: allThree, .groovy: allThree, .nim: allThree, .zig: allThree, .batch: [],
            .cmake: [paren, curly], .makefile: [paren, curly], .powershell: allThree, .latex: [curly],
            .objectivec: [paren, square, curly, angle], .pascal: [paren, square], .ada: [paren],
            .diff: [], .properties: [], .dLanguage: allThree, .fortran: [paren, square], .lisp: [paren, square],
            .scheme: [paren, square], .verilog: allThree, .vhdl: [paren], .mssql: allThree,
            .tcl: allThree, .innosetup: allThree,
            .actionscript: allThree, .gdscript: allThree,
            .autoit: allThree, .purebasic: allThree,
            .blitzbasic: allThree, .visualbasic: allThree,
            .coffeescript: allThree, .asp: allThree,
            .asn1: allThree, .assembly: allThree,
            .avisynth: allThree, .baanc: allThree,
            .cobol: allThree, .csound: allThree,
            .errorlist: allThree, .escript: allThree,
            .escapeSequenceANSI: allThree, .freebasic: allThree,
            .forth: allThree, .gui4cli: allThree,
            .hollywood: allThree, .intelhex: allThree,
            .json5: allThree, .jsp: allThree,
            .kixtart: allThree, .msdosstyle: allThree,
            .mmixal: allThree, .nsis: allThree,
            .nncrontab: allThree, .oscript: allThree,
            .postscript: allThree, .rebol: allThree,
            .raku: allThree, .registry: allThree,
            .resourcefile: allThree, .srecord: allThree,
            .sas: allThree, .spice: allThree,
            .smalltalk: allThree, .tex: allThree,
            .structuredtext: allThree, .tektronixhex: allThree,
            .visualprolog: allThree, .txt2tags: allThree
        ]
    }

    func testBracketMetadataMatchesEachLanguage() {
        let expected = expectedBracketMetadata()
        XCTAssertEqual(Set(expected.keys), Set(Language.allCases.filter { $0 != .plain }))
        for (language, pairs) in expected {
            guard let definition = definition(for: language) else { continue }
            XCTAssertEqual(definition.brackets, pairs,
                           "\(language.rawValue) bracket metadata is wrong")
        }
    }

    func testDeclaredBracketPairsAreWellFormedAndUnique() {
        for definition in LexerDefinitions.dataDriven {
            var opens = Set<String>()
            for pair in definition.brackets {
                XCTAssertFalse(pair.open.isEmpty,
                               "\(definition.language) has an empty opening delimiter")
                XCTAssertFalse(pair.close.isEmpty,
                               "\(definition.language) has an empty closing delimiter")
                XCTAssertNotEqual(pair.open, pair.close,
                                  "\(definition.language) pair opens and closes with the same text")
                XCTAssertTrue(opens.insert(pair.open).inserted,
                              "\(definition.language) declares \(pair.open) twice")
            }
        }
    }

    /// HTML and XML cannot express tag-pair folding as a `BracketPair`: the
    /// closing delimiter repeats the tag name (`<div>` / `</div>`), and a bare
    /// `<`/`>` pair would fold unrelated text spans. The definitions leave
    /// `brackets` empty rather than forcing an inaccurate pair.
    func testHTMLAndXMLLeaveBracketsEmptyBecauseTagPairsAreNotBracketPairs() {
        for language in [Language.html, .xml] {
            guard let definition = definition(for: language) else { continue }
            XCTAssertTrue(definition.brackets.isEmpty,
                          "\(language.rawValue) must not fake tag pairs as brackets")
            XCTAssertEqual(definition.comments,
                           .init(blockStart: "<!--", blockEnd: "-->"))
        }
    }

    // MARK: - Markdown foldable ranges

    func testOnlyMarkdownDeclaresFoldableRangeRules() {
        XCTAssertEqual(LexerDefinition.markdown.foldableRangeRules.count, 1)

        for definition in LexerDefinitions.dataDriven
        where definition.language != Language.markdown.rawValue {
            XCTAssertTrue(definition.foldableRangeRules.isEmpty,
                          "\(definition.language) must not declare line-fold rules")
        }
    }
}
