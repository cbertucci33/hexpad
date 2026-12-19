import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MenuWiringTests {
    func testFoldLevelMenuItemRoutesDepthAndFoldsOnlyThatLevel() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)
        let text = "outer {\n    inner {\n        x\n    }\n}\n"
        doc.setLanguage(Language.swift.rawValue)
        doc.replaceAllText(with: text)
        controller.updateEditor()
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let item = NSMenuItem(title: "Fold Level 2",
                              action: #selector(MainWindowController.foldLevel(_:)),
                              keyEquivalent: "")
        item.tag = 2
        controller.foldLevel(item)

        let collapsed = doc.foldState.collapsedRanges
        XCTAssertEqual(collapsed.count, 1, "only the depth-2 fold is collapsed")
        XCTAssertEqual(collapsed.map(\.location).first,
                       ((text as NSString).range(of: "inner {").location
                        + "inner ".utf16.count),
                       "the fold range starts at the open brace")

        let unfoldItem = NSMenuItem(title: "Unfold Level 2",
                                    action: #selector(MainWindowController.unfoldLevel(_:)),
                                    keyEquivalent: "")
        unfoldItem.tag = 2
        controller.unfoldLevel(unfoldItem)
        XCTAssertTrue(doc.foldState.collapsedRanges.isEmpty)
    }
}
