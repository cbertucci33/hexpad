import XCTest
@testable import HexpadKit

/// Tests for `ProjectWorkspace`: XML parsing, XML round-trip fidelity,
/// and the edit operations (rename, moveUp, remove).
final class ProjectWorkspaceTests: XCTestCase {

    // MARK: - testParseReadsContainersAndFiles

    func testParseReadsContainersAndFiles() throws {
        let xml = """
        <project name="Demo">
        <container name="src">
        <file name="/tmp/a/one.swift"/>
        <file name="/tmp/a/two.swift"/>
        </container>
        <file name="/tmp/readme.md"/>
        </project>
        """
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
        var workspace = ProjectWorkspace(name: "Proj")
        let sourceContainer = workspace.addContainer(named: "src", to: nil)
        let libraryContainer = workspace.addContainer(named: "lib", to: nil)
        _ = workspace.addFile(path: "/tmp/a/one.swift", to: sourceContainer.id)
        _ = workspace.addFile(path: "/tmp/a/two.swift", to: sourceContainer.id)
        _ = workspace.addFile(path: "/tmp/lib/main.swift", to: libraryContainer.id)

        let parsed = try ProjectWorkspace.parse(xml: workspace.xmlDocument())
        XCTAssertEqual(parsed, workspace)
    }

    // MARK: - testEditsRemoveRenameAndReorder

    func testEditsRemoveRenameAndReorder() {
        var workspace = ProjectWorkspace(name: "P")
        _ = workspace.addContainer(named: "a", to: nil)
        let secondContainer = workspace.addContainer(named: "b", to: nil)

        XCTAssertEqual(workspace.roots.map(\.name), ["a", "b"])

        XCTAssertTrue(workspace.rename(id: secondContainer.id, to: "c"))
        XCTAssertEqual(workspace.roots[1].name, "c")

        XCTAssertTrue(workspace.moveUp(id: secondContainer.id))
        XCTAssertEqual(workspace.roots.map(\.name), ["c", "a"])

        XCTAssertTrue(workspace.remove(id: secondContainer.id))
        XCTAssertEqual(workspace.roots.map(\.name), ["a"])
    }
}
