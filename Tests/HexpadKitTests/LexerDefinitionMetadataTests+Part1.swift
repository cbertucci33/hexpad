import XCTest
@testable import HexpadKit

extension LexerDefinitionMetadataTests {
    func testMarkdownFoldableRangeRuleDescribesHeadingSections() throws {
        let rules = LexerDefinition.markdown.foldableRangeRules
        XCTAssertEqual(rules.count, 1)

        let rule = try XCTUnwrap(rules.first)
        XCTAssertEqual(rule.kind, .headingSection)

        // The fold rule must stay in lockstep with the highlighting rule.
        let headingPattern = try XCTUnwrap(
            LexerDefinition.markdown.rules.first { $0.name == "heading" }?.patterns.first
        )
        XCTAssertEqual(rule.startPattern, headingPattern)

        let regex = try NSRegularExpression(pattern: rule.startPattern, options: [])
        func firstMatch(in text: String) -> String? {
            let full = NSRange(location: 0, length: (text as NSString).length)
            guard let match = regex.firstMatch(in: text, options: [], range: full) else {
                return nil
            }
            return (text as NSString).substring(with: match.range)
        }

        XCTAssertEqual(firstMatch(in: "# Title\nbody"), "# Title")
        XCTAssertEqual(firstMatch(in: "\n### Section\n"), "### Section")
        for nonHeading in ["Title", "####### seven", "#nospace", "  ## indented"] {
            XCTAssertNil(firstMatch(in: nonHeading),
                         "\(nonHeading.debugDescription) must not open a heading fold")
        }
    }

    func testFoldableRangeRulesRoundTripAndDefaultToEmpty() throws {
        let decoded = try JSONDecoder().decode(
            LexerDefinition.self,
            from: JSONEncoder().encode(LexerDefinition.markdown)
        )
        XCTAssertEqual(decoded, LexerDefinition.markdown)
        XCTAssertEqual(decoded.foldableRangeRules, LexerDefinition.markdown.foldableRangeRules)

        let minimal = try LexerDefinition(json: #"{"language":"Minimal","rules":[]}"#)
        XCTAssertTrue(minimal.foldableRangeRules.isEmpty)
        XCTAssertNil(minimal.comments)
        XCTAssertTrue(minimal.brackets.isEmpty)
    }

    // MARK: - FoldModel integration

    /// The JSON definition declares `{}` and `[]`; a real document must fold
    /// through those pairs. Square brackets stay opt-in, and single-line pairs
    /// never fold by default.
    func testJSONDocumentFoldsThroughRealBraceMetadata() {
        let text = """
        {
          "items": [
            {
              "id": 1
            }
          ]
        }
        """
        guard let json = definition(for: .json) else { return }

        let defaultModel = FoldModel(text: text, definition: json)
        XCTAssertEqual(defaultModel.foldableRanges.map(\.kind), [.braces, .braces])

        let documentEnd = (text as NSString).range(of: "}", options: .backwards).location + 1
        XCTAssertEqual(defaultModel.foldableRanges[0].range,
                       NSRange(location: 0, length: documentEnd))
        XCTAssertEqual(defaultModel.foldableRanges[0].kind, .braces)

        let objectStart = offset(of: "{", in: text, from: offset(of: "[", in: text))
        let objectEnd = offset(of: "}", in: text, from: objectStart) + 1
        XCTAssertEqual(defaultModel.foldableRanges[1].range,
                       NSRange(location: objectStart,
                               length: objectEnd - objectStart))

        let arrayModel = FoldModel(
            text: text,
            definition: json,
            configuration: FoldConfiguration(foldsSquareBrackets: true)
        )
        XCTAssertEqual(arrayModel.foldableRanges.map(\.kind),
                       [.braces, .brackets, .braces])

        let arrayStart = offset(of: "[", in: text)
        let arrayEnd = offset(of: "]", in: text, from: arrayStart) + 1
        XCTAssertEqual(arrayModel.foldableRanges[1].range,
                       NSRange(location: arrayStart,
                               length: arrayEnd - arrayStart))

        // The array fold nests inside the document fold.
        XCTAssertTrue(NSLocationInRange(arrayStart,
                                        arrayModel.foldableRanges[0].range))
    }

    /// Swift's real comment metadata must drive folding: the block comment is
    /// its own fold, and braces inside it are not matched.
    func testSwiftBlockCommentMetadataDrivesCommentFolding() {
        let text = """
        func outer() {
            /* note
               } not a brace
            */
            work()
        }
        """
        guard let swift = definition(for: .swift) else { return }

        let model = FoldModel(text: text, definition: swift)
        XCTAssertEqual(model.foldableRanges.map(\.kind), [.braces, .blockComment])

        let commentStart = offset(of: "/*", in: text)
        let commentEnd = offset(of: "*/", in: text, from: commentStart) + 2
        XCTAssertEqual(model.foldableRanges[1].range,
                       NSRange(location: commentStart,
                               length: commentEnd - commentStart))

        let lastBrace = offset(of: "}", in: text, from: commentEnd)
        XCTAssertEqual(model.foldableRanges[0].upperBound, lastBrace + 1)
        XCTAssertTrue(NSLocationInRange(commentStart, model.foldableRanges[0].range))
    }

    /// Python declares `#` and no block comment, so a docstring-looking block
    /// must not be treated as a comment fold.
    func testPythonCommentMetadataDoesNotCreateBlockFolds() {
        guard let python = definition(for: .python) else { return }
        XCTAssertEqual(python.comments?.linePrefix, "#")
        XCTAssertNil(python.comments?.blockStart)
        XCTAssertNil(python.comments?.blockEnd)

        let text = """
        def f():
            \"\"\"doc
            # not a fold
            \"\"\"
            return 1
        """
        let model = FoldModel(text: text, definition: python)
        XCTAssertTrue(model.foldableRanges.allSatisfy { $0.kind != .blockComment })
    }

    /// HTML comment metadata is real even though tag pairs are not foldable.
    func testHTMLCommentMetadataProducesCommentFoldsOnly() {
        let text = """
        <body>
          <!--
            <div>commented out</div>
          -->
          <p>text</p>
        </body>
        """
        guard let html = definition(for: .html) else { return }

        let model = FoldModel(text: text, definition: html)
        XCTAssertEqual(model.foldableRanges.map(\.kind), [.blockComment])

        let start = offset(of: "<!--", in: text)
        let end = offset(of: "-->", in: text, from: start) + 3
        XCTAssertEqual(model.foldableRanges[0].range,
                       NSRange(location: start, length: end - start))
    }
}
