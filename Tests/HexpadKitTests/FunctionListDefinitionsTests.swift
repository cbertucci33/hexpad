import XCTest
import Foundation
@testable import HexpadKit

/// Coverage for `FunctionListDefinitions` (XML loading, association and
/// parser parsing, malformed-XML tolerance) and the `FunctionListModel`
/// `init(text:languageName:)` path that prefers a user-defined parser
/// association for a language.
final class FunctionListDefinitionsTests: XCTestCase {

    private var testDir: URL!

    override func setUpWithError() throws {
        testDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("HexpadFunctionListDefinitionsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: testDir,
                                                withIntermediateDirectories: true)
        FunctionListDefinitions.overrideDirectory = testDir
    }

    override func tearDownWithError() throws {
        FunctionListDefinitions.overrideDirectory = nil
        try? FileManager.default.removeItem(at: testDir)
    }

    /// Notepad++-shaped functionList: a parser "p" with a `type` rule
    /// (`class\s+(\w+)`) and a `method` rule (`func\s+(\w+)`), associated
    /// with the Swift language.
    private static let functionListXML = #"""
<NotepadPlus>
<functionList>
<associationMap>
<association lang="Swift" parser="p"/>
</associationMap>
<parsers>
<parser id="p" displayName="P">
<function kind="type" regex="class\s+(\w+)"/>
<function kind="method" regex="func\s+(\w+)"/>
</parser>
</parsers>
</functionList>
</NotepadPlus>
"""#

    /// Writes `xml` to the definition file (`overrideDirectory/functionList.xml`).
    private func writeDefinitionFile(_ xml: String) throws {
        let url = FunctionListDefinitions.definitionFileURL
        try xml.write(to: url, atomically: true, encoding: .utf8)
    }

    func testXMLRulesOverrideBuiltInOutline() throws {
        try writeDefinitionFile(Self.functionListXML)

        let model = FunctionListModel(text: "class Foo {\n    func bar() {\n    }\n}\nfunc baz() {\n}",
                                       languageName: "Swift")

        // A `.type` root named "Foo" whose children include the `.method` "bar".
        let foo = try XCTUnwrap(model.roots.first { $0.name == "Foo" })
        XCTAssertEqual(foo.kind, .type)
        XCTAssertTrue(foo.children.contains { $0.name == "bar" && $0.kind == .method })
        // A top-level "baz" symbol is present in the flat symbol list.
        XCTAssertTrue(model.symbols.contains { $0.name == "baz" })

        // The XML provides exactly two rules for Swift (type + method).
        let rules = FunctionListDefinitions.load().rules(forLanguage: "Swift")
        XCTAssertEqual(rules?.count, 2)
    }

    func testMalformedXMLFallsBackToBuiltIn() throws {
        try writeDefinitionFile("<NotepadPlus><functionList><parsers>")

        // Malformed XML yields no parsers/associations.
        let defs = FunctionListDefinitions.load()
        XCTAssertNil(defs.parser(forLanguage: "Swift"))

        // The built-in Swift outline still extracts `alpha`.
        let model = FunctionListModel(text: "func alpha() {\n}", languageName: "Swift")
        XCTAssertTrue(model.symbols.map(\.name).contains("alpha"))
    }

    func testUnassociatedLanguageReturnsNilRules() throws {
        try writeDefinitionFile(Self.functionListXML)

        let defs = FunctionListDefinitions.load()
        XCTAssertNil(defs.rules(forLanguage: "Python"))
        XCTAssertNotNil(defs.rules(forLanguage: "Swift"))
    }
}
