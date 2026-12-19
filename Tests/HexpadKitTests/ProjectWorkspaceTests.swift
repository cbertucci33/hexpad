import XCTest
@testable import HexpadKit

/// Tests for `ProjectWorkspace`: XML parsing, XML round-trip fidelity,
/// and the edit operations (rename, moveUp, remove).
final class ProjectWorkspaceTests: XCTestCase {

    // MARK: - testParseReadsContainersAndFiles

    func testParseReadsContainersAndFiles() throws {
        let xml = "<project name=\"Demo\"><container name=\"src\"><file name=\"/tmp/a/one.swift\"/><file name=\"/tmp/a/two.swift\"/></container><file name=\"/tmp/readme.md\"/></project>"
        let workspace = try ProjectWorkspace.parse(xml: xml)

        XCTAssertEqual(workspace.name, "Demo")
        XCTAssertEqual(workspace.roots.count, 2)

        XCTAssertTrue(workspace.roots[0].isContainer)
        XCTAssertEqual(workspace.roots[0].name, "src")
        XCTAssertEqual(workspace.roots[0].children.count, 2)
        XCTAssertEqual(workspace.roots[0].children[0].path, "/tmp/a/one.swift")
        XCTAssertEqual(workspace.roots[0].children[0].name, "one.swift")

        XCTAssertFalse(workspace.roots[1].isContainer)
        XCTAssertEqual(workspace.roots[1].path, "/tmp/readme.md")

        XCTAssertEqual(workspace.allFilePaths,
                       ["/tmp/a/one.swift", "/tmp/a/two.swift", "/tmp/readme.md"])
    }

    // MARK: - testXMLRoundTripPreservesTree

    func testXMLRoundTripPreservesTree() throws {
        var ws = ProjectWorkspace(name: "Proj")
        let src = ws.addContainer(named: "src", to: nil)
        let lib = ws.addContainer(named: "lib", to: nil)
        _ = ws.addFile(path: "/tmp/a/one.swift", to: src.id)
        _ = ws.addFile(path: "/tmp/a/two.swift", to: src.id)
        _ = ws.addFile(path: "/tmp/lib/main.swift", to: lib.id)

        let parsed = try ProjectWorkspace.parse(xml: ws.xmlDocument())
        XCTAssertEqual(parsed, ws)
    }

    // MARK: - testEditsRemoveRenameAndReorder

    func testEditsRemoveRenameAndReorder() {
        var ws = ProjectWorkspace(name: "P")
        _ = ws.addContainer(named: "a", to: nil)
        let b = ws.addContainer(named: "b", to: nil)

        XCTAssertEqual(ws.roots.map(\.name), ["a", "b"])

        XCTAssertTrue(ws.rename(id: b.id, to: "c"))
        XCTAssertEqual(ws.roots[1].name, "c")

        XCTAssertTrue(ws.moveUp(id: b.id))
        XCTAssertEqual(ws.roots.map(\.name), ["c", "a"])

        XCTAssertTrue(ws.remove(id: b.id))
        XCTAssertEqual(ws.roots.map(\.name), ["a"])
    }
}
