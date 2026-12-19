import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MenuWiringTests {
    func testWindowMenuTabShortcuts() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let windowMenu = try XCTUnwrap(menu.item(withTitle: "Window")?.submenu)

        let next = try XCTUnwrap(windowMenu.item(withTitle: "Next Tab"))
        XCTAssertEqual(next.keyEquivalent, "]")
        XCTAssertEqual(next.keyEquivalentModifierMask, [.command, .shift])
        XCTAssertNil(next.target)
        XCTAssertEqual(next.action, #selector(MainWindowController.selectNextTab(_:)))

        let previous = try XCTUnwrap(windowMenu.item(withTitle: "Previous Tab"))
        XCTAssertEqual(previous.keyEquivalent, "[")
        XCTAssertEqual(previous.keyEquivalentModifierMask, [.command, .shift])
        XCTAssertNil(previous.target)
        XCTAssertEqual(previous.action, #selector(MainWindowController.selectPreviousTab(_:)))

        for number in 1...9 {
            let item = try XCTUnwrap(windowMenu.item(withTitle: "Tab \(number)"))
            XCTAssertEqual(item.keyEquivalent, "\(number)")
            XCTAssertEqual(item.keyEquivalentModifierMask, [.command])
            XCTAssertEqual(item.tag, number)
            XCTAssertNil(item.target)
            XCTAssertEqual(item.action, #selector(MainWindowController.selectTabByNumber(_:)))
        }
    }

    func testTabMenuValidationTracksTabCount() throws {
        let (controller, _) = makeController()

        let next = NSMenuItem(title: "Next Tab",
                              action: #selector(MainWindowController.selectNextTab(_:)),
                              keyEquivalent: "")
        let previous = NSMenuItem(title: "Previous Tab",
                                  action: #selector(MainWindowController.selectPreviousTab(_:)),
                                  keyEquivalent: "")
        XCTAssertFalse(controller.validateMenuItem(next), "one tab has nowhere to go")
        XCTAssertFalse(controller.validateMenuItem(previous))

        controller.addNewTab()
        XCTAssertTrue(controller.validateMenuItem(next))
        XCTAssertTrue(controller.validateMenuItem(previous))

        let tab2 = NSMenuItem(title: "Tab 2",
                              action: #selector(MainWindowController.selectTabByNumber(_:)),
                              keyEquivalent: "")
        tab2.tag = 2
        XCTAssertTrue(controller.validateMenuItem(tab2))

        tab2.tag = 3
        XCTAssertFalse(controller.validateMenuItem(tab2))
    }

    /// Settings > Tab Bar > Lock tab bar disables reordering: the bar already
    /// refuses drags, and the View > Tab move commands must go with it while
    /// plain selection still works.
    func testLockTabBarDisablesMoveCommandsButNotSelection() throws {
        let (controller, _) = makeController()
        controller.addNewTab()
        controller.addNewTab()
        controller.tabStore.selectDocument(at: 2)

        // Start from the unlocked state no matter what the developer's real
        // preferences.json says; this test posts preference objects, no disk.
        var base = controller.preferences
        base.lockTabBar = false
        NotificationCenter.default.post(name: .preferencesDidChange, object: base)

        let moveStart = NSMenuItem(title: "Move Tab to Start",
                                   action: #selector(MainWindowController.moveTabToStart(_:)),
                                   keyEquivalent: "")
        let moveEnd = NSMenuItem(title: "Move Tab to End",
                                 action: #selector(MainWindowController.moveTabToEnd(_:)),
                                 keyEquivalent: "")
        let firstTab = NSMenuItem(title: "First Tab",
                                  action: #selector(MainWindowController.selectFirstTab(_:)),
                                  keyEquivalent: "")

        XCTAssertTrue(controller.validateMenuItem(moveStart))
        XCTAssertTrue(controller.validateMenuItem(moveEnd))
        XCTAssertTrue(controller.validateMenuItem(firstTab))

        var locked = controller.preferences
        locked.lockTabBar = true
        NotificationCenter.default.post(name: .preferencesDidChange, object: locked)

        XCTAssertTrue(controller.allPanes[0].tabBar.lockTabBar,
                      "the live notification pushes lock into the bar")
        XCTAssertFalse(controller.validateMenuItem(moveStart),
                       "lock disables the move commands")
        XCTAssertFalse(controller.validateMenuItem(moveEnd))
        XCTAssertTrue(controller.validateMenuItem(firstTab),
                      "clicking/selecting still works while locked")

        let orderBefore = controller.tabStore.documents.map(\.id)
        controller.moveTabToStart(nil)
        XCTAssertEqual(controller.tabStore.selectedIndex, 2,
                       "a direct move command is a no-op while locked")
        XCTAssertEqual(controller.tabStore.documents.map(\.id), orderBefore)

        var unlocked = locked
        unlocked.lockTabBar = false
        NotificationCenter.default.post(name: .preferencesDidChange, object: unlocked)

        XCTAssertFalse(controller.allPanes[0].tabBar.lockTabBar)
        XCTAssertTrue(controller.validateMenuItem(moveStart))
        controller.moveTabToStart(nil)
        XCTAssertEqual(controller.tabStore.selectedIndex, 0)
    }

    // MARK: - File > Close Multiple Documents

    /// Bulk-close menu wiring plus the clean-document sweep. Dirty-document
    /// prompting runs through NSAlert sheets and is not exercised here; the
    /// sweep itself is shared with Close All Tabs.
    func testCloseMultipleDocumentsMenuWiringAndCleanSweep() throws {
        let delegate = HexpadAppDelegate()
        let menu = delegate.buildMainMenu()
        let fileMenu = try XCTUnwrap(menu.item(withTitle: "File")?.submenu)
        let bulkItem = try XCTUnwrap(fileMenu.item(withTitle: "Close Multiple Documents"))
        let bulkMenu = try XCTUnwrap(bulkItem.submenu)

        let expected: [(title: String, action: Selector)] = [
            ("Close All but Active Document", #selector(HexpadAppDelegate.closeAllButActiveDocument)),
            ("Close All but Pinned Documents", #selector(HexpadAppDelegate.closeAllButPinnedDocuments)),
            ("Close All to the Left", #selector(HexpadAppDelegate.closeAllDocumentsToLeft)),
            ("Close All to the Right", #selector(HexpadAppDelegate.closeAllDocumentsToRight)),
            ("Close All Unchanged", #selector(HexpadAppDelegate.closeAllUnchangedDocuments))
        ]
        XCTAssertEqual(bulkMenu.items.map(\.title), expected.map(\.title))
        for (item, entry) in zip(bulkMenu.items, expected) {
            XCTAssertEqual(item.action, entry.action, entry.title)
            XCTAssertTrue(item.target === delegate, entry.title)
        }

        let (controller, _) = makeController()
        XCTAssertFalse(controller.canCloseMultipleDocuments(.allButActive),
                       "one tab has nothing else to close")

        controller.tabStore.addDocument(DocumentModel(text: "b"))
        controller.tabStore.addDocument(DocumentModel(text: "c"))
        controller.selectTab(at: 1)
        XCTAssertTrue(controller.canCloseMultipleDocuments(.allButActive))
        XCTAssertTrue(controller.canCloseMultipleDocuments(.toLeftOfActive))
        XCTAssertTrue(controller.canCloseMultipleDocuments(.toRightOfActive))

        controller.closeMultipleDocuments(.allButActive)
        XCTAssertEqual(controller.tabStore.documents.map(\.text), ["b"])
        XCTAssertEqual(controller.tabStore.selectedDocument?.text, "b")

        // Unchanged closes clean tabs and leaves dirty ones open.
        let dirty = DocumentModel(text: "dirty")
        dirty.setModified(true)
        controller.tabStore.addDocument(dirty)
        controller.tabStore.addDocument(DocumentModel(text: "clean"))
        controller.selectTab(at: 1)
        XCTAssertTrue(controller.canCloseMultipleDocuments(.unchanged))
        controller.closeMultipleDocuments(.unchanged)
        XCTAssertEqual(controller.tabStore.documents.map(\.text), ["dirty"])
    }

    // MARK: - Encoding menu (Encode in / Convert to)

    func encodingItem(_ name: String,
                      action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: name, action: action, keyEquivalent: "")
        item.representedObject = name
        return item
    }

    func testEncodingMenuHasEncodeInAndConvertToSections() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let encodingMenu = try XCTUnwrap(menu.item(withTitle: "Encoding")?.submenu)

        let sections = encodingMenu.items.filter { !$0.isSeparatorItem }
        XCTAssertEqual(Array(sections.prefix(2).map(\.title)), ["Encode in", "Convert to"])

        let encodeIn = try XCTUnwrap(sections.first { $0.title == "Encode in" }?.submenu)
        let convertTo = try XCTUnwrap(sections.first { $0.title == "Convert to" }?.submenu)
        let expectedNames = MainWindowController.encodingOptions.map(\.name)

        XCTAssertEqual(encodeIn.items.map { $0.representedObject as? String }, expectedNames)
        XCTAssertEqual(convertTo.items.map { $0.representedObject as? String }, expectedNames)

        for item in encodeIn.items {
            XCTAssertNil(item.target, "validation reaches the controller through the responder chain")
            XCTAssertEqual(item.action, #selector(MainWindowController.encodeIn(_:)))
        }
        for item in convertTo.items {
            XCTAssertNil(item.target)
            XCTAssertEqual(item.action, #selector(MainWindowController.convertToEncoding(_:)))
        }
    }

    func testEncodingCheckmarksTrackDecodeAndSaveEncodingsSeparately() throws {
        let (controller, _) = makeController()

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-menu-encoding-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Data("hello".utf8).write(to: tmp)

        let doc = DocumentModel(text: "hello", filePath: tmp, encoding: "UTF-8")
        controller.tabStore.documents = [doc]
        controller.tabStore.selectedIndex = 0
        controller.updateEditor()

        let encodeUTF8 = encodingItem("UTF-8", action: #selector(MainWindowController.encodeIn(_:)))
        let encodeUTF16 = encodingItem("UTF-16LE", action: #selector(MainWindowController.encodeIn(_:)))
        let convertUTF8 = encodingItem("UTF-8", action: #selector(MainWindowController.convertToEncoding(_:)))
        let convertUTF16 = encodingItem("UTF-16LE", action: #selector(MainWindowController.convertToEncoding(_:)))

        // Both sections initially mark the document's only encoding.
        XCTAssertTrue(controller.validateMenuItem(encodeUTF8))
        XCTAssertEqual(encodeUTF8.state, .on)
        XCTAssertTrue(controller.validateMenuItem(convertUTF8))
        XCTAssertEqual(convertUTF8.state, .on)

        // "Convert to" retargets the save; the decode checkmark must not move.
        controller.convertToEncoding("UTF-16LE")
        XCTAssertEqual(doc.encoding, "UTF-8")
        XCTAssertEqual(doc.saveEncoding, "UTF-16LE")
        XCTAssertTrue(doc.isModified)

        XCTAssertTrue(controller.validateMenuItem(encodeUTF8))
        XCTAssertEqual(encodeUTF8.state, .on, "Encode in still marks the decode encoding")
        XCTAssertTrue(controller.validateMenuItem(convertUTF8), "a valid target stays selectable")
        XCTAssertEqual(convertUTF8.state, .off)
        XCTAssertTrue(controller.validateMenuItem(convertUTF16))
        XCTAssertEqual(convertUTF16.state, .on, "Convert to marks the next save's encoding")
        XCTAssertTrue(controller.validateMenuItem(encodeUTF16), "a file-backed doc can reinterpret as any encoding")
        XCTAssertEqual(encodeUTF16.state, .off)
    }

    func testEncodingValidationNeedsAnOpenDocumentWithRawBytes() throws {
        let (controller, _) = makeController()

        let encodeUTF8 = encodingItem("UTF-8", action: #selector(MainWindowController.encodeIn(_:)))
        let convertUTF8 = encodingItem("UTF-8", action: #selector(MainWindowController.convertToEncoding(_:)))

        // The default tab is untitled: no raw bytes to reinterpret.
        XCTAssertFalse(controller.validateMenuItem(encodeUTF8))
        XCTAssertTrue(controller.validateMenuItem(convertUTF8))

        // Unsupported targets are disabled for the current content.
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.replaceAllText(with: "😀")
        let convertASCII = encodingItem("ASCII", action: #selector(MainWindowController.convertToEncoding(_:)))
        XCTAssertFalse(controller.validateMenuItem(convertASCII))

        // No document at all: every encoding item is disabled.
        controller.tabStore.documents.removeAll()
        XCTAssertFalse(controller.validateMenuItem(encodeUTF8))
        XCTAssertFalse(controller.validateMenuItem(convertUTF8))
    }
}
