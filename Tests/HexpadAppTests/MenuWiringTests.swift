import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// Menu-wiring coverage for the command registry. These exercise the real app
/// menu tree and the controller that backs the nil-targeted first-responder
/// actions, mirroring the LayoutTests approach of instantiating app objects
/// rather than duplicating their logic in the test.
final class MenuWiringTests: XCTestCase {

    var keybindingDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        // Menu tests must not read the developer's real keybindings.json.
        keybindingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-menu-tests-\(UUID().uuidString)")
        KeybindingStore.overrideDirectory = keybindingDirectory
    }

    override func tearDownWithError() throws {
        KeybindingStore.overrideDirectory = nil
        if let keybindingDirectory {
            try? FileManager.default.removeItem(at: keybindingDirectory)
        }
        try super.tearDownWithError()
    }

    func makeController() -> (controller: MainWindowController, window: MainWindow) {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view // loadView + viewDidLoad; creates the first tab
        return (controller, window)
    }

    func commandItem(_ identifier: String, in menu: NSMenu) -> NSMenuItem? {
        menu.items.first { ($0.representedObject as? String) == identifier }
    }

    func commandValidationItem(_ identifier: String) -> NSMenuItem {
        let item = NSMenuItem(title: identifier,
                              action: #selector(MainWindowController.performCommand(withIdentifier:)),
                              keyEquivalent: "")
        item.representedObject = identifier
        return item
    }

    // MARK: - Text menu

    func testTextMenuMirrorsRegistryCommandsInOrder() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let textItem = try XCTUnwrap(menu.item(withTitle: "Text"))
        let textMenu = try XCTUnwrap(textItem.submenu)

        let commandItems = textMenu.items.filter {
            $0.action == #selector(MainWindowController.performCommand(withIdentifier:))
        }
        XCTAssertEqual(commandItems.map(\.title), CommandRegistry.default.commands.map(\.title))

        for (item, command) in zip(commandItems, CommandRegistry.default.commands) {
            XCTAssertEqual(item.representedObject as? String, command.identifier)
            XCTAssertNil(item.target, "commands must resolve through the first responder chain")
            XCTAssertEqual(item.action, #selector(MainWindowController.performCommand(withIdentifier:)))
        }
    }

    func testTextMenuUsesDefaultKeyEquivalents() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let textMenu = try XCTUnwrap(menu.item(withTitle: "Text")?.submenu)

        let expected: [String: (key: String, mask: NSEvent.ModifierFlags)] = [
            "duplicate-line": ("d", [.command]),
            "delete-line": ("d", [.command, .shift]),
            "move-line-up": (EditorCommandBinding.upArrow, [.command, .option]),
            "move-line-down": (EditorCommandBinding.downArrow, [.command, .option]),
            "toggle-line-comment": ("/", [.command]),
            "uppercase": ("u", [.command, .shift]),
            "lowercase": ("u", [.command])
        ]

        for (identifier, shortcut) in expected {
            let item = try XCTUnwrap(commandItem(identifier, in: textMenu), identifier)
            XCTAssertEqual(item.keyEquivalent, shortcut.key, identifier)
            XCTAssertEqual(item.keyEquivalentModifierMask, shortcut.mask, identifier)
        }
    }

    // MARK: - Command execution

    /// Copy to Clipboard variants: Current entries read the focused tab, All
    /// entries span every tab, and untitled buffers contribute nothing.
    func testCopyPathVariantsCoverFileBackedAndUntitledDocuments() {
        let alpha = DocumentModel(text: "a",
                                  filePath: URL(fileURLWithPath: "/tmp/hexpad-alpha.txt"))
        let untitled = DocumentModel(text: "b")
        let beta = DocumentModel(text: "c",
                                 filePath: URL(fileURLWithPath: "/Users/tester/notes/beta.md"))
        let documents = [alpha, untitled, beta]

        XCTAssertEqual(CopyPathCollector.text(for: .currentFullPath,
                                              selected: alpha,
                                              documents: documents),
                       "/tmp/hexpad-alpha.txt")
        XCTAssertEqual(CopyPathCollector.text(for: .currentFilename,
                                              selected: beta,
                                              documents: documents),
                       "beta.md")
        XCTAssertEqual(CopyPathCollector.text(for: .currentDirectory,
                                              selected: alpha,
                                              documents: documents),
                       "/tmp")
        XCTAssertNil(CopyPathCollector.text(for: .currentFullPath,
                                            selected: untitled,
                                            documents: documents))
        XCTAssertNil(CopyPathCollector.text(for: .currentFilename,
                                            selected: untitled,
                                            documents: documents))
        XCTAssertNil(CopyPathCollector.text(for: .currentDirectory,
                                            selected: untitled,
                                            documents: documents))

        XCTAssertEqual(CopyPathCollector.text(for: .allFilenames,
                                              selected: untitled,
                                              documents: documents),
                       "hexpad-alpha.txt\nbeta.md")
        XCTAssertEqual(CopyPathCollector.text(for: .allPaths,
                                              selected: untitled,
                                              documents: documents),
                       "/tmp/hexpad-alpha.txt\n/Users/tester/notes/beta.md")
        XCTAssertNil(CopyPathCollector.text(for: .allPaths,
                                            selected: untitled,
                                            documents: [untitled]))
    }

    func testPerformCommandAppliesCommandAsSingleUndoStep() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        doc.replaceAllText(with: "one\ntwo")
        doc.undoManager.removeAllActions()
        textView.setSelectedRange(NSRange(location: 4, length: 0))

        XCTAssertTrue(controller.performCommand(identifier: "duplicate-line"))
        XCTAssertEqual(doc.text, "one\ntwo\ntwo")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 8, length: 0))

        // One command = one undoable replacement.
        doc.undoManager.undo()
        XCTAssertEqual(doc.text, "one\ntwo")
    }

    func testPerformCommandPostsDocumentModifiedNotifications() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        doc.replaceAllText(with: "alpha\nbeta")
        doc.undoManager.removeAllActions()
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        var modelChanges = 0
        var modifiedChanges = 0
        let center = NotificationCenter.default
        let modelToken = center.addObserver(forName: DocumentModel.textDidChangeNotification,
                                            object: doc,
                                            queue: nil) { _ in modelChanges += 1 }
        let modifiedToken = center.addObserver(forName: NSNotification.Name("DocumentModifiedDidChange"),
                                               object: nil,
                                               queue: nil) { _ in modifiedChanges += 1 }
        defer {
            center.removeObserver(modelToken)
            center.removeObserver(modifiedToken)
        }

        XCTAssertFalse(controller.performCommand(identifier: "uppercase"),
                       "a caret-only uppercase is a no-op")

        textView.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(controller.performCommand(identifier: "uppercase"))
        XCTAssertEqual(doc.text, "ALPHA\nbeta")
        XCTAssertGreaterThanOrEqual(modelChanges, 1)
        XCTAssertGreaterThanOrEqual(modifiedChanges, 1)
    }

    // MARK: - Menu validation

    func testValidationDisablesCommandsWithoutDocument() throws {
        let (controller, _) = makeController()
        controller.tabStore.documents.removeAll()

        XCTAssertFalse(controller.canPerformCommand(identifier: "duplicate-line"))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("duplicate-line")))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("unknown-command")))
    }

    func testValidationReflectsCommandApplicability() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        let textView = try XCTUnwrap(controller.editorTextView)

        doc.replaceAllText(with: "one\ntwo")
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        // A caret on the first line can duplicate/delete, but cannot
        // move up or change case. The default document has no language
        // metadata, and since the no-fallback resolver (P17f) there is no
        // guessed token: *** must be disabled.
        XCTAssertTrue(controller.validateMenuItem(commandValidationItem("duplicate-line")))
        XCTAssertTrue(controller.validateMenuItem(commandValidationItem("delete-line")))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("toggle-line-comment")))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("move-line-up")))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("uppercase")))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("lowercase")))

        // A non-empty selection enables case changes where the transform
        // actually changes something: "one" can be uppercased but not
        // lowercased.
        textView.setSelectedRange(NSRange(location: 0, length: 3))
        XCTAssertTrue(controller.validateMenuItem(commandValidationItem("uppercase")))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("lowercase")))

        // The mirror image: already-uppercase text can only be lowercased.
        doc.replaceAllText(with: "ONE\ntwo")
        textView.setSelectedRange(NSRange(location: 0, length: 3))
        XCTAssertFalse(controller.validateMenuItem(commandValidationItem("uppercase")))
        XCTAssertTrue(controller.validateMenuItem(commandValidationItem("lowercase")))
    }

    // MARK: - Tab navigation

    func testTabNavigationWrapsAndSelectsByNumber() throws {
        let (controller, _) = makeController()
        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertEqual(controller.tabStore.selectedIndex, 0)

        controller.addNewTab()
        XCTAssertEqual(controller.tabStore.count, 2)
        XCTAssertEqual(controller.tabStore.selectedIndex, 1)

        controller.selectNextTab()
        XCTAssertEqual(controller.tabStore.selectedIndex, 0)

        controller.selectPreviousTab()
        XCTAssertEqual(controller.tabStore.selectedIndex, 1)

        controller.selectTab(at: 0)
        XCTAssertEqual(controller.tabStore.selectedIndex, 0)

        let secondTab = NSMenuItem()
        secondTab.tag = 2
        controller.selectTabByNumber(secondTab)
        XCTAssertEqual(controller.tabStore.selectedIndex, 1)

        let outOfRange = NSMenuItem()
        outOfRange.tag = 9
        controller.selectTabByNumber(outOfRange)
        XCTAssertEqual(controller.tabStore.selectedIndex, 1)
    }
}
