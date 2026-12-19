import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MenuWiringTests {
    func testPostItHidesChromeKeepsFrameAndRestoresExactly() throws {
        let (controller, window) = makeController()
        let pane = controller.allPanes[0]
        let status = try statusBar(of: controller)
        let originalFrame = window.frame
        let originalToolbar = try XCTUnwrap(window.toolbar)
        let originallyTransparent = window.titlebarAppearsTransparent

        XCTAssertFalse(pane.tabScrollView.isHidden)
        XCTAssertFalse(status.isHidden)

        controller.togglePostIt(nil)
        // The window's content frame settles on the next layout pass (the
        // toolbar removal resizes it first); force that pass before reading
        // frame math, exactly like a visible window's display cycle.
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .postIt)
        XCTAssertEqual(window.frame, originalFrame, "Post-It keeps the window size and position")
        XCTAssertNil(window.toolbar, "toolbar is removed while in Post-It")
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))

        XCTAssertTrue(pane.tabScrollView.isHidden)
        XCTAssertEqual(pane.tabScrollView.frame, .zero, "the tab bar reserves no layout slot")
        XCTAssertTrue(status.isHidden)
        XCTAssertEqual(status.frame, .zero)

        let bounds = controller.view.bounds
        XCTAssertEqual(pane.editor.frame.minY, 0, accuracy: 0.5, "status bar slot collapsed")
        XCTAssertEqual(pane.editor.frame.maxY, bounds.height, accuracy: 0.5, "tab bar slot collapsed")
        XCTAssertEqual(pane.editor.frame.width, bounds.width, accuracy: 0.5)

        controller.togglePostIt(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .normal)
        XCTAssertTrue(window.toolbar === originalToolbar, "the same toolbar object comes back")
        XCTAssertEqual(window.titleVisibility, .visible)
        XCTAssertEqual(window.titlebarAppearsTransparent, originallyTransparent)
        XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))
        XCTAssertFalse(pane.tabScrollView.isHidden)
        XCTAssertEqual(pane.tabScrollView.frame.height, 32, accuracy: 0.5)
        XCTAssertFalse(pane.tabBar.isHidden)
        XCTAssertFalse(status.isHidden)
        XCTAssertEqual(status.frame.height, 22, accuracy: 0.5)
        XCTAssertEqual(pane.editor.frame.minY, 22, accuracy: 0.5)
        // The restored toolbar means the content area is smaller than the
        // window frame again, so read the settled bounds rather than the
        // Post-It-mode snapshot above.
        XCTAssertEqual(pane.editor.frame.maxY,
                       controller.view.bounds.height - 32, accuracy: 0.5)
    }

    func testPostItEscapeExitsTheMode() throws {
        let (controller, window) = makeController()
        let originalToolbar = try XCTUnwrap(window.toolbar)

        controller.togglePostIt(nil)
        XCTAssertEqual(controller.chromeMode, .postIt)

        // Escape reaches the controller as cancelOperation once no inner
        // responder (find bar, incremental search, multi-caret) consumed it.
        controller.cancelOperation(nil)
        XCTAssertEqual(controller.chromeMode, .normal)
        XCTAssertTrue(window.toolbar === originalToolbar)
    }

    func testDistractionFreeHidesChromeAndWidensMargins() throws {
        let (controller, _) = makeController()
        let pane = controller.allPanes[0]
        let status = try statusBar(of: controller)

        controller.toggleDistractionFreeMode(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .distractionFree)

        let bounds = controller.view.bounds
        let inset = floor(bounds.width * 0.15)
        XCTAssertTrue(pane.tabScrollView.isHidden)
        XCTAssertEqual(pane.tabScrollView.frame, .zero)
        XCTAssertTrue(status.isHidden)
        XCTAssertEqual(status.frame, .zero)
        XCTAssertEqual(pane.editor.frame.minX, inset, accuracy: 0.5)
        XCTAssertEqual(pane.editor.frame.width, bounds.width - inset * 2, accuracy: 0.5)
        XCTAssertEqual(pane.editor.frame.minY, 0, accuracy: 0.5)
        XCTAssertEqual(pane.editor.frame.maxY, bounds.height, accuracy: 0.5)

        controller.toggleDistractionFreeMode(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .normal)
        XCTAssertFalse(pane.tabScrollView.isHidden)
        XCTAssertFalse(status.isHidden)
        XCTAssertEqual(pane.editor.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(pane.editor.frame.width, bounds.width, accuracy: 0.5)
    }

    func testWindowsModesAreMutuallyExclusive() throws {
        let (controller, window) = makeController()
        let pane = controller.allPanes[0]
        let originalToolbar = try XCTUnwrap(window.toolbar)
        let originallyTransparent = window.titlebarAppearsTransparent

        controller.togglePostIt(nil)
        XCTAssertEqual(controller.chromeMode, .postIt)

        // Entering Distraction Free leaves Post-It first and restores its chrome.
        controller.toggleDistractionFreeMode(nil)
        XCTAssertEqual(controller.chromeMode, .distractionFree)
        XCTAssertTrue(window.toolbar === originalToolbar, "Post-It chrome was restored on exit")
        XCTAssertEqual(window.titleVisibility, .visible)
        XCTAssertEqual(window.titlebarAppearsTransparent, originallyTransparent)
        XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))

        // Entering Post-It from Distraction Free leaves full screen first.
        controller.togglePostIt(nil)
        XCTAssertEqual(controller.chromeMode, .postIt)
        XCTAssertNil(window.toolbar)
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertTrue(pane.tabScrollView.isHidden)
    }

    func testWindowModeValidationCheckmarksReflectMode() throws {
        let (controller, _) = makeController()
        let always = modeValidationItem(#selector(MainWindowController.toggleAlwaysOnTop(_:)))
        let postIt = modeValidationItem(#selector(MainWindowController.togglePostIt(_:)))
        let distractionFree = modeValidationItem(#selector(MainWindowController.toggleDistractionFreeMode(_:)))

        for item in [always, postIt, distractionFree] {
            XCTAssertTrue(controller.validateMenuItem(item))
            XCTAssertEqual(item.state, .off)
        }

        controller.toggleAlwaysOnTop(nil)
        XCTAssertTrue(controller.validateMenuItem(always))
        XCTAssertEqual(always.state, .on)

        controller.togglePostIt(nil)
        XCTAssertTrue(controller.validateMenuItem(postIt))
        XCTAssertEqual(postIt.state, .on)
        XCTAssertTrue(controller.validateMenuItem(distractionFree))
        XCTAssertEqual(distractionFree.state, .off)

        controller.toggleDistractionFreeMode(nil)
        XCTAssertTrue(controller.validateMenuItem(distractionFree))
        XCTAssertEqual(distractionFree.state, .on)
        XCTAssertTrue(controller.validateMenuItem(postIt))
        XCTAssertEqual(postIt.state, .off, "entering one mode clears the other's checkmark")
    }
}

// MARK: - V19b: Fold Current Level / Fold Level 1...8

extension MenuWiringTests {

    func foldCommandMenu() throws -> NSMenu {
        let menu = HexpadAppDelegate().buildMainMenu()
        let viewMenu = try XCTUnwrap(menu.item(withTitle: "View")?.submenu)
        return viewMenu
    }

    func testViewMenuHasFoldCurrentLevelItems() throws {
        let viewMenu = try foldCommandMenu()

        let foldCurrent = try XCTUnwrap(viewMenu.item(withTitle: "Fold Current Level"))
        XCTAssertEqual(foldCurrent.representedObject as? String, "fold-current-level")
        XCTAssertEqual(foldCurrent.action, #selector(MainWindowController.foldCurrentLevel(_:)))
        XCTAssertNil(foldCurrent.target, "validation reaches the controller through the responder chain")

        let unfoldCurrent = try XCTUnwrap(viewMenu.item(withTitle: "Unfold Current Level"))
        XCTAssertEqual(unfoldCurrent.representedObject as? String, "unfold-current-level")
        XCTAssertEqual(unfoldCurrent.action, #selector(MainWindowController.unfoldCurrentLevel(_:)))
        XCTAssertNil(unfoldCurrent.target)
    }

    func testViewMenuHasFoldAndUnfoldLevelSubmenusWithAllEightLevels() throws {
        let viewMenu = try foldCommandMenu()

        let foldLevel = try XCTUnwrap(viewMenu.item(withTitle: "Fold Level"))
        let foldMenu = try XCTUnwrap(foldLevel.submenu)
        XCTAssertEqual(foldMenu.items.map(\.title), (1...8).map { "Fold Level \($0)" })
        for (offset, level) in (1...8).enumerated() {
            let item = foldMenu.items[offset]
            XCTAssertEqual(item.tag, level)
            XCTAssertEqual(item.representedObject as? String, "fold-level-\(level)")
            XCTAssertEqual(item.action, #selector(MainWindowController.foldLevel(_:)))
            XCTAssertNil(item.target)
            XCTAssertEqual(item.keyEquivalent, "", "level commands are menu-only by default")
        }

        let unfoldLevel = try XCTUnwrap(viewMenu.item(withTitle: "Unfold Level"))
        let unfoldMenu = try XCTUnwrap(unfoldLevel.submenu)
        XCTAssertEqual(unfoldMenu.items.map(\.title), (1...8).map { "Unfold Level \($0)" })
        for (offset, level) in (1...8).enumerated() {
            let item = unfoldMenu.items[offset]
            XCTAssertEqual(item.tag, level)
            XCTAssertEqual(item.representedObject as? String, "unfold-level-\(level)")
            XCTAssertEqual(item.action, #selector(MainWindowController.unfoldLevel(_:)))
            XCTAssertNil(item.target)
        }
    }

    /// All 18 new identifiers are registry commands, so menus, macros and the
    /// validation path agree on their names.
    func testFoldLevelMenuIdentifiersAreRegisteredCommands() throws {
        let registry = CommandRegistry.default
        let identifiers = ["fold-current-level", "unfold-current-level"]
            + (1...8).map { "fold-level-\($0)" }
            + (1...8).map { "unfold-level-\($0)" }

        XCTAssertEqual(identifiers.count, 18)
        for identifier in identifiers {
            XCTAssertNotNil(registry.command(for: identifier), identifier)
        }

        let viewMenu = try foldCommandMenu()
        let represented = viewMenu.items.compactMap { $0.representedObject as? String }
            + viewMenu.items.flatMap { $0.submenu?.items.compactMap { $0.representedObject as? String } ?? [] }
        for identifier in identifiers {
            XCTAssertTrue(represented.contains(identifier), identifier)
        }
    }

    /// Fold-level commands follow Fold All's validation: enabled only with an
    /// open document that has at least one foldable range.
    func testFoldLevelCommandsValidateLikeFoldAll() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        func item(_ action: Selector, tag: Int = 0) -> NSMenuItem {
            let created = NSMenuItem(title: "", action: action, keyEquivalent: "")
            created.tag = tag
            return created
        }

        let current = item(#selector(MainWindowController.foldCurrentLevel(_:)))
        let unfoldCurrent = item(#selector(MainWindowController.unfoldCurrentLevel(_:)))
        let level2 = item(#selector(MainWindowController.foldLevel(_:)), tag: 2)
        let unfold4 = item(#selector(MainWindowController.unfoldLevel(_:)), tag: 4)

        doc.setLanguage(Language.swift.rawValue)
        doc.replaceAllText(with: "outer {\n    inner {\n        x\n    }\n}\n")
        controller.updateEditor()

        XCTAssertTrue(controller.validateMenuItem(current))
        XCTAssertTrue(controller.validateMenuItem(unfoldCurrent))
        XCTAssertTrue(controller.validateMenuItem(level2))
        XCTAssertTrue(controller.validateMenuItem(unfold4))

        doc.replaceAllText(with: "plain text")
        XCTAssertFalse(controller.validateMenuItem(current), "no foldable ranges")
        XCTAssertFalse(controller.validateMenuItem(level2))

        // No document at all disables every fold-level item.
        doc.replaceAllText(with: "outer {\n    x\n}\n")
        controller.tabStore.documents.removeAll()
        XCTAssertFalse(controller.validateMenuItem(current))
        XCTAssertFalse(controller.validateMenuItem(level2))
    }

    /// The selector routes the item tag to the matching registry identifier
    /// and folds only that nesting level.
}
