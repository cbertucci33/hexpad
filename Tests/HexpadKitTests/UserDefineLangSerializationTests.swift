import XCTest
@testable import HexpadKit

/// Round-trip coverage for the UDL XML serialization (`xmlEntry()` /
/// `parse(xml:)`) and the store save/remove/import/export path.
final class UserDefineLangSerializationTests: XCTestCase {

    private var testDir: URL!

    override func setUpWithError() throws {
        testDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("HexpadUserDefineLangSerializationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: testDir,
                                                withIntermediateDirectories: true)
        UserDefineLangStore.overrideDirectory = testDir
        UserDefineLangStore.invalidateCache()
    }

    override func tearDownWithError() throws {
        UserDefineLangStore.overrideDirectory = nil
        UserDefineLangStore.invalidateCache()
        try? FileManager.default.removeItem(at: testDir)
    }

    /// A language covering every serialized section: extensions,
    /// case-insensitive flag, one prefix-mode keyword group, line/block
    /// comments, number syntax, operators, a delimiter pair and an escape.
    private func makeLang(name: String, keywords: [String]) -> UserDefineLang {
        UserDefineLang(
            name: name,
            extensions: ["xyz"],
            caseInsensitive: true,
            keywordGroups: [UserDefineLang.KeywordGroup(name: "Keywords1",
                                                          keywords: keywords,
                                                          prefixMode: true)],
            lineComments: ["//"],
            blockCommentStart: "/*",
            blockCommentEnd: "*/",
            numbers: UserDefineLang.NumberStyle(prefixes: ["0x"],
                                                 suffixes: ["h"],
                                                 extras: ["_"],
                                                 range: "-"),
            operators1: ["+", "-"],
            operators2: ["=="],
            delimiters: [UserDefineLang.DelimiterPair(open: "(", close: ")")],
            escape: "\\")
    }

    func testXMLEntryRoundTripsThroughParse() throws {
        let lang = makeLang(name: "Foo", keywords: ["alpha", "beta"])
        let xml = "<NotepadPlus>\(lang.xmlEntry())</NotepadPlus>"
        let parsed = try UserDefineLang.parse(xml: xml)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0], lang)
    }

    func testStoreSaveReplacesByNameAndRemove() throws {
        let first = makeLang(name: "Foo", keywords: ["alpha", "beta"])
        try UserDefineLangStore.save(first)
        XCTAssertTrue(UserDefineLangStore.loadAll().map(\.name).contains("Foo"))

        let second = makeLang(name: "Foo", keywords: ["gamma", "delta"])
        try UserDefineLangStore.save(second)
        let foo = UserDefineLangStore.loadAll().filter { $0.name == "Foo" }
        XCTAssertEqual(foo.count, 1)
        XCTAssertEqual(foo[0].keywordGroups,
                       [UserDefineLang.KeywordGroup(name: "Keywords1",
                                                       keywords: ["gamma", "delta"],
                                                       prefixMode: true)])

        try UserDefineLangStore.remove(name: "Foo")
        XCTAssertFalse(UserDefineLangStore.loadAll().contains(where: { $0.name == "Foo" }))
    }

    func testImportAndExportXML() throws {
        let lang = makeLang(name: "Bar", keywords: ["alpha"])
        let url = testDir.appendingPathComponent("bar.xml")
        try UserDefineLangStore.exportXML(lang, to: url)

        let imported = try UserDefineLangStore.importXML(from: url)
        XCTAssertEqual(imported.count, 1)
        XCTAssertEqual(imported[0], lang)
        XCTAssertNotNil(UserDefineLangStore.definition(named: "Bar"))
    }

    func testPackedCommentsWithWhitespaceRoundTrip() throws {
        let lang = UserDefineLang(name: "SpaceComments",
                                  extensions: ["xyz"],
                                  lineComments: ["// 12:34"],
                                  blockCommentStart: "<!-- -->",
                                  blockCommentEnd: "-->")
        let xml = "<NotepadPlus>\(lang.xmlEntry())</NotepadPlus>"
        let parsed = try UserDefineLang.parse(xml: xml)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0], lang)
    }
}
