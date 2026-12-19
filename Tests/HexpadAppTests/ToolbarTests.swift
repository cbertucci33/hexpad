import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// V19t: the N++ default toolbar. The expected tables below are written out
/// independently of the production table so a reordered or mis-wired button
/// fails the test rather than silently redefining "correct".
final class ToolbarTests: XCTestCase {

    private var window: MainWindow!
    private var appDelegate: HexpadAppDelegate!
    private var previousAppDelegate: NSApplicationDelegate?

    override func setUp() {
        super.setUp()
        // Delegate-targeted toolbar items resolve through NSApp.delegate, just
        // like their menu-section counterparts. NSApplication.delegate is weak,
        // so keep a strong reference here; restore whatever the host installed.
        previousAppDelegate = NSApp.delegate
        appDelegate = HexpadAppDelegate()
        NSApp.delegate = appDelegate
        window = MainWindow()
    }

    override func tearDown() {
        NSApp.delegate = previousAppDelegate
        appDelegate = nil
        window = nil
        super.tearDown()
    }

    private var toolbar: NSToolbar { window.toolbar! }

    private func item(for identifier: NSToolbarItem.Identifier) -> NSToolbarItem? {
        window.toolbar(toolbar,
                       itemForItemIdentifier: identifier,
                       willBeInsertedIntoToolbar: false)
    }

    private struct ExpectedButton {
        let identifier: NSToolbarItem.Identifier
        let label: String
        let action: Selector
        let targetsDelegate: Bool
    }

    /// (identifier, label, action, targetsDelegate) in N++ default order.
    private var expectedButtons: [ExpectedButton] {
        [
            ExpectedButton(identifier: .toolbarNew, label: "New",
                           action: #selector(HexpadAppDelegate.newTab), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarOpen, label: "Open",
                           action: #selector(HexpadAppDelegate.openFile), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarSave, label: "Save",
                           action: #selector(HexpadAppDelegate.saveFile), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarSaveAll, label: "Save All",
                           action: #selector(HexpadAppDelegate.saveAllFiles), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarClose, label: "Close",
                           action: #selector(HexpadAppDelegate.closeTab), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarCloseAll, label: "Close All",
                           action: #selector(HexpadAppDelegate.closeAllTabs), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarPrint, label: "Print",
                           action: #selector(MainWindowController.printDocument(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarCut, label: "Cut",
                           action: #selector(NSText.cut(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarCopy, label: "Copy",
                           action: #selector(NSText.copy(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarPaste, label: "Paste",
                           action: #selector(NSText.paste(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarUndo, label: "Undo",
                           action: Selector(("undo:")), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarRedo, label: "Redo",
                           action: Selector(("redo:")), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarFind, label: "Find",
                           action: #selector(HexpadAppDelegate.toggleFindBar), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarReplace, label: "Replace",
                           action: #selector(HexpadAppDelegate.toggleReplaceBar), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarZoomIn, label: "Zoom In",
                           action: #selector(HexpadAppDelegate.zoomIn), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarZoomOut, label: "Zoom Out",
                           action: #selector(HexpadAppDelegate.zoomOut), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarSyncVertical, label: "Synchronize Vertical Scrolling",
                           action: #selector(MainWindowController.toggleSynchronizeScrolling(_:)),
                           targetsDelegate: false),
            ExpectedButton(identifier: .toolbarSyncHorizontal, label: "Synchronize Horizontal Scrolling",
                           action: #selector(MainWindowController.toggleSynchronizeScrolling(_:)),
                           targetsDelegate: false),
            ExpectedButton(identifier: .toolbarWordWrap, label: "Word Wrap",
                           action: #selector(HexpadAppDelegate.toggleWordWrap), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarShowAllCharacters, label: "Show All Characters",
                           action: #selector(HexpadAppDelegate.toggleShowAllCharacters), targetsDelegate: false),
            // N++ extended View/tools group, appended after the View group.
            ExpectedButton(identifier: .toolbarShowIndentGuide, label: "Show Indent Guide",
                           action: #selector(HexpadAppDelegate.toggleShowIndentGuide), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarDocumentMap, label: "Document Map",
                           action: #selector(HexpadAppDelegate.toggleDocumentMap), targetsDelegate: true),
            ExpectedButton(identifier: .toolbarDocumentList, label: "Document List",
                           action: #selector(MainWindowController.toggleDocumentList(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarFunctionList, label: "Function List",
                           action: #selector(MainWindowController.toggleFunctionList(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarFolderAsWorkspace, label: "Folder as Workspace",
                           action: #selector(MainWindowController.toggleWorkspacePanel(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarMonitoring, label: "Monitoring (tail -f)",
                           action: #selector(MainWindowController.toggleFileMonitoring(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarStartRecording, label: "Start Recording",
                           action: #selector(MainWindowController.toggleMacroRecording(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarStopRecording, label: "Stop Recording",
                           action: #selector(MainWindowController.stopRecordingMacro(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarPlayback, label: "Playback",
                           action: #selector(MainWindowController.playLastMacro(_:)), targetsDelegate: false),
            ExpectedButton(identifier: .toolbarRunMacroMultipleTimes,
                           label: "Run a Macro Multiple Times…",
                           action: #selector(MainWindowController.showRunMacroMultipleTimesDialog(_:)),
                           targetsDelegate: false),
            ExpectedButton(identifier: .toolbarSaveMacro, label: "Save Current Recorded Macro…",
                           action: #selector(MainWindowController.saveRecordingAs(_:)), targetsDelegate: false)
        ]
    }

    private var expectedDefaultIdentifiers: [NSToolbarItem.Identifier] {
        [
            .toolbarNew, .toolbarOpen, .toolbarSave, .toolbarSaveAll,
            .toolbarClose, .toolbarCloseAll, .toolbarPrint,
            .toolbarCut, .toolbarCopy, .toolbarPaste,
            .toolbarUndo, .toolbarRedo,
            .toolbarFind, .toolbarReplace,
            .toolbarZoomIn, .toolbarZoomOut,
            .toolbarSyncVertical, .toolbarSyncHorizontal,
            .toolbarWordWrap, .toolbarShowAllCharacters,
            .toolbarShowIndentGuide, .toolbarDocumentMap, .toolbarDocumentList,
            .toolbarFunctionList, .toolbarFolderAsWorkspace,
            .toolbarMonitoring,
            .toolbarStartRecording, .toolbarStopRecording,
            .toolbarPlayback, .toolbarRunMacroMultipleTimes, .toolbarSaveMacro
        ]
    }

    // MARK: - Ordering / customization

    func testDefaultItemsAreTheThirtyOneNPlusButtonsInOrder() {
        let defaults = window.toolbarDefaultItemIdentifiers(toolbar)
        XCTAssertEqual(defaults, expectedDefaultIdentifiers)
        XCTAssertEqual(defaults.count, 31,
                       "31 buttons, no separator items: every spacing representation draws chrome on macOS 26")
        XCTAssertEqual(Set(expectedButtons.map(\.identifier)).count, 31, "31 distinct buttons")
    }

    func testAllowedItemsAreASupersetOfDefaultsAndIncludeFlexibleSpace() {
        let allowed = window.toolbarAllowedItemIdentifiers(toolbar)
        let defaults = window.toolbarDefaultItemIdentifiers(toolbar)
        XCTAssertTrue(Set(allowed).isSuperset(of: Set(defaults)))
        XCTAssertTrue(allowed.contains(.flexibleSpace))
    }

    func testDelegateReturnsAnItemForEveryAllowedButtonIdentifier() {
        for identifier in window.toolbarAllowedItemIdentifiers(toolbar) {
            // `.space`/`.flexibleSpace` are standard identifiers built by
            // AppKit; returning an item for them would create custom chrome.
            if identifier == .space || identifier == .flexibleSpace { continue }
            guard let built = item(for: identifier) else {
                XCTFail("no item for \(identifier.rawValue)")
                continue
            }
            XCTAssertEqual(built.itemIdentifier, identifier)
        }
    }

    // MARK: - Button presentation

    func testButtonsHaveExpectedLabelsToolTipsAndSFSymbolImages() {
        for button in expectedButtons {
            let built = item(for: button.identifier)
            XCTAssertEqual(built?.label, button.label, button.identifier.rawValue)
            XCTAssertFalse((built?.toolTip ?? "").isEmpty, "missing toolTip for \(button.identifier.rawValue)")
            XCTAssertNotNil(built?.image, "SF Symbol missing for \(button.identifier.rawValue)")
            XCTAssertFalse(built?.isNavigational ?? true, "buttons must be clickable")
        }
    }

    /// Keep zero visible lines around toolbar icons. On macOS 26 every
    /// spacing representation draws chrome: custom-view items get glass
    /// capsules, and even AppKit's native `.space` renders a circular glass
    /// knob in unified compact toolbars. The groups therefore flow with
    /// AppKit's natural inter-item spacing — no separator items at all — and
    /// every button stays borderless.
    func testGroupSpacingAndButtonsDrawNoCustomChrome() {
        let defaults = window.toolbarDefaultItemIdentifiers(toolbar)
        XCTAssertEqual(defaults.filter { $0 == .space }.count, 0,
                       "no separator items: every spacing representation draws chrome on macOS 26")

        for identifier in window.toolbarAllowedItemIdentifiers(toolbar) {
            if identifier == .space || identifier == .flexibleSpace { continue }
            let built = item(for: identifier)
            XCTAssertNil(built?.view,
                         "\(identifier.rawValue) must not use a custom view")
            if expectedButtons.contains(where: { $0.identifier == identifier }) {
                XCTAssertFalse(built?.isBordered ?? true,
                               "\(identifier.rawValue) must render without a button border")
            }
        }
    }

    /// macOS 26 ignores `.none` on its own, so the titlebar must also be
    /// transparent or the 1pt hairline under the icons comes back.
    func testTitlebarDrawsNoSeparatorHairline() {
        XCTAssertEqual(window.titlebarSeparatorStyle, .none)
        XCTAssertTrue(window.titlebarAppearsTransparent)
    }

    // MARK: - Action / target wiring (mirrors the menu sections)

    func testEachButtonActionAndTargetMatchesItsMenuConvention() {
        for button in expectedButtons {
            let built = try? XCTUnwrap(item(for: button.identifier))
            XCTAssertEqual(built?.action, button.action, "wrong action for \(button.identifier.rawValue)")
            if button.targetsDelegate {
                XCTAssertTrue(built?.target === appDelegate,
                              "\(button.identifier.rawValue) must target the app delegate")
            } else {
                XCTAssertNil(built?.target,
                             "\(button.identifier.rawValue) must resolve through the first responder chain")
            }
        }
    }

    // MARK: - Find vs Replace

    /// Find and Replace must open distinct bars. Previously both search icons
    /// must open query-only; Replace must open with the replacement field.
    func testFindAndReplaceOpenDistinctFindBarModes() throws {
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view
        let bar = try XCTUnwrap(controller.findBar)

        controller.toggleFindBar()
        XCTAssertTrue(bar.isVisible)
        XCTAssertFalse(bar.isReplaceMode, "Find must open find-only mode")
        XCTAssertTrue(bar.replaceField.isHidden, "Find must hide the replace field")

        controller.toggleFindBar()
        XCTAssertFalse(bar.isVisible, "a second Find click closes find-only mode")

        controller.toggleReplaceBar()
        XCTAssertTrue(bar.isVisible)
        XCTAssertTrue(bar.isReplaceMode, "Replace must open replace mode")
        XCTAssertFalse(bar.replaceField.isHidden, "Replace must reveal the replace field")

        controller.toggleReplaceBar()
        XCTAssertFalse(bar.isVisible, "a second Replace click closes replace mode")
    }

    /// The two search buttons must not share a selector again.
    func testFindAndReplaceToolbarActionsAreDistinct() {
        let findAction = item(for: .toolbarFind)?.action
        let replaceAction = item(for: .toolbarReplace)?.action
        XCTAssertEqual(findAction, #selector(HexpadAppDelegate.toggleFindBar))
        XCTAssertEqual(replaceAction, #selector(HexpadAppDelegate.toggleReplaceBar))
        XCTAssertNotEqual(findAction, replaceAction)
    }

    /// The clipboard/undo buttons must use the exact selectors the Edit menu
    /// installs (including the raw ObjC undo:/redo: names).
    func testTextAndUndoButtonsReuseEditMenuSelectors() {
        let editMenu = appDelegate.buildMainMenu().item(withTitle: "Edit")?.submenu
        let menuSelectors = editMenu?.items.compactMap(\.action).map(\.description) ?? []
        for identifier in [NSToolbarItem.Identifier.toolbarCut,
                           .toolbarCopy, .toolbarPaste, .toolbarUndo, .toolbarRedo] {
            let action = item(for: identifier)?.action
            XCTAssertNotNil(action, identifier.rawValue)
            XCTAssertTrue(menuSelectors.contains(action?.description ?? ""),
                          "\(identifier.rawValue) action is not installed by the Edit menu")
        }
    }

    // MARK: - Native window tabbing

    /// Hexpad tabs documents in its own TabBarView. A MainWindow that kept the
    /// automatic default would let macOS merge Cmd+N windows into a native tab
    /// group and draw tab tiles in the titlebar leading edge.
    func testWindowDisallowsNativeWindowTabbing() {
        XCTAssertEqual(window.tabbingMode, .disallowed)
        XCTAssertEqual(MainWindow().tabbingMode, .disallowed,
                       "every MainWindow, not just the test fixture, opts out")
    }

    /// P-18: the app-wide opt-out is set in `applicationWillFinishLaunching`,
    /// before AppKit restores window state, not after launch. Calling the
    /// delegate's real lifecycle hook pins both the flag and the call site.
    func testWindowTabbingPolicyIsAppliedBeforeLaunchCompletes() {
        NSWindow.allowsAutomaticWindowTabbing = true
        appDelegate.applicationWillFinishLaunching(
            Notification(name: NSApplication.willFinishLaunchingNotification)
        )
        XCTAssertFalse(NSWindow.allowsAutomaticWindowTabbing,
                       "native tabbing must be off before restored windows can join a group")
    }

    // MARK: - Saved chrome restore

    /// The Post-It path captures `window.toolbar` and restores the same instance.
    /// A populated toolbar must survive that round trip unchanged.
    func testPostItChromeRestoreKeepsTheSameToolbarInstance() {
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view
        let original = window.toolbar
        XCTAssertNotNil(original)

        controller.togglePostIt(nil)
        XCTAssertNil(window.toolbar, "Post-It hides the toolbar")
        controller.togglePostIt(nil)
        XCTAssertTrue(window.toolbar === original, "restore must reinstall the original toolbar")
    }
}
