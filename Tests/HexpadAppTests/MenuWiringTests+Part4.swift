import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MenuWiringTests {
    func testSelectingAcrossAHiddenBlockUnhidesIt() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        doc.replaceAllText(with: "a\nb\nc\nd\n")
        textView.setSelectedRange(NSRange(location: 2, length: 4))
        controller.hideLines(nil)
        XCTAssertEqual(doc.editorState.hiddenLinesState.lineRanges, [2...3])

        // Selecting the whole buffer covers the hidden span, so the selection
        // observer treats it as "select across to unhide" (N++'s second way).
        textView.setSelectedRange(NSRange(location: 0, length: 8))
        XCTAssertTrue(doc.editorState.hiddenLinesState.isEmpty)
    }

    // MARK: - View > Tab > Colours

    func testViewTabColorItemsAreWiredToOneControllerAction() throws {
        let tabMenu = try viewTabMenu()

        for (offset, color) in (1...TabColorPalette.colorCount).enumerated() {
            let item = try XCTUnwrap(tabMenu.item(withTitle: "Apply Color \(color)"))
            XCTAssertEqual(item.tag, color)
            XCTAssertEqual(item.action, #selector(MainWindowController.applyTabColor(_:)))
            XCTAssertNil(item.target)
            XCTAssertEqual(tabMenu.items.firstIndex(of: item), tabMenu.items.count - 6 + offset)
        }

        let remove = try XCTUnwrap(tabMenu.item(withTitle: "Remove Color"))
        XCTAssertEqual(remove.action, #selector(MainWindowController.removeTabColor(_:)))
        XCTAssertNil(remove.target)
        XCTAssertTrue(tabMenu.items.last === remove)
    }

    func testTabColorApplyRemoveAndValidation() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        func item(_ action: Selector, tag: Int = 0) -> NSMenuItem {
            let created = NSMenuItem(title: "", action: action, keyEquivalent: "")
            created.tag = tag
            return created
        }
        let apply = { (tag: Int) in item(#selector(MainWindowController.applyTabColor(_:)), tag: tag) }
        let remove = item(#selector(MainWindowController.removeTabColor(_:)))

        let firstColor = apply(1)
        XCTAssertTrue(controller.validateMenuItem(firstColor), "Apply only needs a document")
        XCTAssertEqual(firstColor.state, .off)
        XCTAssertFalse(controller.validateMenuItem(remove), "no colour is set")

        let secondColor = apply(2)
        controller.applyTabColor(secondColor)
        XCTAssertEqual(doc.tabColorIndex, 2)

        let current = apply(2)
        XCTAssertTrue(controller.validateMenuItem(current))
        XCTAssertEqual(current.state, .on, "the current colour is checkmarked")
        let other = apply(1)
        XCTAssertTrue(controller.validateMenuItem(other))
        XCTAssertEqual(other.state, .off)
        XCTAssertTrue(controller.validateMenuItem(remove))

        controller.applyTabColor(apply(5))
        XCTAssertEqual(doc.tabColorIndex, 5)

        controller.removeTabColor(nil)
        XCTAssertNil(doc.tabColorIndex)
        XCTAssertFalse(controller.validateMenuItem(remove))
        let cleared = apply(5)
        _ = controller.validateMenuItem(cleared)
        XCTAssertEqual(cleared.state, .off)
    }

    // MARK: - Token styles (Search > Style ...)

    /// The six N++ Search submenus exist, in order, with nil-targeted items
    /// carrying registry identifiers 1-5 (plus All/Clear All where N++ has it).
    func testSearchMenuHasTokenStyleSubmenus() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let search = try XCTUnwrap(menu.item(withTitle: "Search")?.submenu)

        let expected: [(title: String, identifiers: [String])] = [
            ("Style All Occurrences of Token",
             TokenStyleState.styleNumbers.map { "style-all-occurrences-\($0)" }),
            ("Style One Token",
             TokenStyleState.styleNumbers.map { "style-one-token-\($0)" }),
            ("Clear Style",
             TokenStyleState.styleNumbers.map { "clear-style-\($0)" } + ["clear-style-all"]),
            ("Jump Up",
             TokenStyleState.styleNumbers.map { "jump-up-\($0)" }),
            ("Jump Down",
             TokenStyleState.styleNumbers.map { "jump-down-\($0)" }),
            ("Copy Styled Text",
             TokenStyleState.styleNumbers.map { "copy-styled-text-\($0)" } + ["copy-styled-text-all"])
        ]

        let titles = search.items.compactMap { $0.submenu?.title }
        XCTAssertEqual(Array(titles.prefix(6)), expected.map(\.title))

        for entry in expected {
            let submenu = try XCTUnwrap(search.item(withTitle: entry.title)?.submenu,
                                        entry.title)
            let items = submenu.items.filter {
                $0.action == #selector(MainWindowController.performTokenStyleCommand(withIdentifier:))
            }
            XCTAssertEqual(items.compactMap { $0.representedObject as? String },
                           entry.identifiers,
                           entry.title)
            for item in items {
                XCTAssertNil(item.target, entry.title)
            }
        }
    }

    /// Style commands need a selection or word at the caret; clear/jump/copy
    /// need the matching style to hold ranges (copy-all only needs text).
    func testTokenStyleMenuValidationTracksSelectionAndStyledRanges() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: "alpha beta alpha")
        let textView = controller.allPanes[0].editor.textView
        textView.setSelectedRange(NSRange(location: 0, length: 5))

        func item(_ identifier: String) -> NSMenuItem {
            let created = NSMenuItem(
                title: identifier,
                action: #selector(MainWindowController.performTokenStyleCommand(withIdentifier:)),
                keyEquivalent: ""
            )
            created.representedObject = identifier
            return created
        }

        XCTAssertTrue(controller.validateMenuItem(item("style-all-occurrences-1")))
        XCTAssertTrue(controller.validateMenuItem(item("style-one-token-1")))
        XCTAssertFalse(controller.validateMenuItem(item("clear-style-1")))
        XCTAssertFalse(controller.validateMenuItem(item("clear-style-all")))
        XCTAssertFalse(controller.validateMenuItem(item("jump-up-1")))
        XCTAssertFalse(controller.validateMenuItem(item("jump-down-1")))
        XCTAssertFalse(controller.validateMenuItem(item("copy-styled-text-1")))
        XCTAssertTrue(controller.validateMenuItem(item("copy-styled-text-all")))

        XCTAssertTrue(controller.performCommand(identifier: "style-all-occurrences-1"))

        XCTAssertTrue(controller.validateMenuItem(item("clear-style-1")))
        XCTAssertTrue(controller.validateMenuItem(item("clear-style-all")))
        XCTAssertTrue(controller.validateMenuItem(item("jump-up-1")))
        XCTAssertTrue(controller.validateMenuItem(item("jump-down-1")))
        XCTAssertTrue(controller.validateMenuItem(item("copy-styled-text-1")))

        XCTAssertTrue(controller.performCommand(identifier: "clear-style-all"))
        XCTAssertFalse(controller.validateMenuItem(item("clear-style-1")))
        XCTAssertFalse(controller.validateMenuItem(item("clear-style-all")))
    }

    /// A style command must leave persistent background marks on exactly the
    /// styled ranges, and those marks must not live in text storage (the syntax
    /// highlighter rewrites it).
    func testStyleCommandRendersTemporaryAttributesOnStyledRanges() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: "alpha beta alpha")
        let editor = controller.allPanes[0].editor
        let textView = editor.textView
        textView.setSelectedRange(NSRange(location: 0, length: 5))

        XCTAssertTrue(controller.performCommand(identifier: "style-all-occurrences-2"))
        XCTAssertEqual(doc.editorState.tokenStyleState.ranges(for: 2).map(\.location),
                       [0, 11])
        XCTAssertEqual(textView.tokenStyleState.ranges(for: 2).map(\.location),
                       [0, 11])

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let storage = try XCTUnwrap(textView.textStorage)

        // Simulate the highlighter's viewport rewrite and the FindBar's
        // background-only clear; the token marks use a private key.
        storage.setAttributes([.font: NSFont.systemFont(ofSize: 12)],
                              range: NSRange(location: 0, length: storage.length))
        layoutManager.removeTemporaryAttribute(.backgroundColor,
                                               forCharacterRange: NSRange(location: 0,
                                                                          length: storage.length))

        for location in [0, 11] {
            XCTAssertNotNil(layoutManager.temporaryAttribute(
                MultiCaretTextView.tokenStyleAttribute,
                atCharacterIndex: location,
                effectiveRange: nil
            ), "styled range at \(location) lost its mark")
        }
        XCTAssertNil(layoutManager.temporaryAttribute(
            MultiCaretTextView.tokenStyleAttribute,
            atCharacterIndex: 6,
            effectiveRange: nil
        ))
    }
}

// MARK: - V19e: Always on Top / Post-It / Distraction Free

/// Window-mode wiring. Frame math, checkmarks and mutual exclusion are covered
/// here. The actual NSWindow full-screen transition and the on-screen floating
/// level are window-server behaviours and are deliberately not asserted beyond
/// the level property; they need a visible window.
extension MenuWiringTests {

    func modeValidationItem(_ action: Selector) -> NSMenuItem {
        NSMenuItem(title: "mode", action: action, keyEquivalent: "")
    }

    func statusBar(of controller: MainWindowController) throws -> StatusBar {
        try XCTUnwrap(controller.statusBar)
    }

    func testViewMenuHasWindowModeItems() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let viewMenu = try XCTUnwrap(menu.item(withTitle: "View")?.submenu)

        let expected: [(title: String, action: Selector)] = [
            ("Always on Top", #selector(MainWindowController.toggleAlwaysOnTop(_:))),
            ("Post-It", #selector(MainWindowController.togglePostIt(_:))),
            ("Distraction Free Mode", #selector(MainWindowController.toggleDistractionFreeMode(_:)))
        ]

        for entry in expected {
            let item = try XCTUnwrap(viewMenu.item(withTitle: entry.title), entry.title)
            XCTAssertEqual(item.action, entry.action, entry.title)
            XCTAssertNil(item.target, "validation reaches the controller through the responder chain")
            XCTAssertEqual(item.keyEquivalent, "", "menu-only: no Windows-only or F-key chord")
            XCTAssertNil(item.submenu)
        }

        // The block sits after the zoom group, before split view.
        let titles = viewMenu.items.map(\.title)
        let resetZoom = try XCTUnwrap(titles.firstIndex(of: "Reset Zoom"))
        XCTAssertEqual(Array(titles[(resetZoom + 1)...(resetZoom + 4)]),
                       ["", "Always on Top", "Post-It", "Distraction Free Mode"])
    }

    func testAlwaysOnTopTogglesWindowLevelAndCheckmark() throws {
        let (controller, window) = makeController()
        let item = modeValidationItem(#selector(MainWindowController.toggleAlwaysOnTop(_:)))

        XCTAssertFalse(controller.isAlwaysOnTop)
        XCTAssertEqual(window.level, .normal)
        XCTAssertTrue(controller.validateMenuItem(item))
        XCTAssertEqual(item.state, .off)

        controller.toggleAlwaysOnTop(nil)
        XCTAssertTrue(controller.isAlwaysOnTop)
        XCTAssertEqual(window.level, .floating)
        XCTAssertTrue(controller.validateMenuItem(item))
        XCTAssertEqual(item.state, .on)

        controller.toggleAlwaysOnTop(nil)
        XCTAssertFalse(controller.isAlwaysOnTop)
        XCTAssertEqual(window.level, .normal)
        XCTAssertTrue(controller.validateMenuItem(item))
        XCTAssertEqual(item.state, .off)
    }
}
