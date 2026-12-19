import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension FindAllTests {
    func testSearchMenuHasIncrementalSearchItem() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let searchMenu = try XCTUnwrap(menu.item(withTitle: "Search")?.submenu)
        let item = try XCTUnwrap(searchMenu.items.first {
            $0.action == #selector(MainWindowController.toggleIncrementalSearch(_:))
        })
        XCTAssertEqual(item.title, "Incremental Search")
        XCTAssertEqual(item.keyEquivalent, "i")
        XCTAssertEqual(item.keyEquivalentModifierMask, [.command])
        XCTAssertNil(item.target, "nil target routes to the focused window's controller")
    }
}
