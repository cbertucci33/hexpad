import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MenuWiringTests {
    func testTabDragPreviewCommitsOnceAcrossSlots() {
        let store = TabStore()
        for text in ["a", "b", "c", "d"] {
            store.addDocument(DocumentModel(text: text))
        }
        let bar = TabBarView(tabStore: store)
        bar.frame = NSRect(x: 0, y: 0, width: 600, height: 32)
        bar.reloadTabs()

        var changes = 0
        bar.onChange = { changes += 1 }

        bar.beginDragPreview(from: 0)
        bar.previewDrag(to: 1)
        bar.previewDrag(to: 2)
        bar.previewDrag(to: 3)
        XCTAssertEqual(changes, 0, "previewing must not mutate or notify")

        bar.commitDragPreview()
        XCTAssertEqual(changes, 1, "one commit on mouseUp, not one per slot")
        XCTAssertEqual(store.documents.map(\.text), ["b", "c", "d", "a"])
    }

    // MARK: - R4: Find Next after the bar closed

    func testFindNextAfterClosingFindBarClampsToCurrentBuffer() throws {
        let (controller, _) = makeController()
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)
        doc.text = "alpha alpha alpha"

        controller.toggleFindBar()
        let bar = try XCTUnwrap(controller.findBar)
        XCTAssertTrue(bar.isVisible)
        bar.searchField.stringValue = "alpha"
        bar.performFind()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 3")

        // Close the bar while it holds three matches, then delete them all.
        controller.toggleFindBar()
        XCTAssertFalse(bar.isVisible)
        doc.text = "zzz"
        let textView = try XCTUnwrap(controller.editorTextView)
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        // Used to hand NSTextView a 5-character range inside a 3-character
        // buffer, raising NSRangeException.
        controller.findNext()

        let length = (doc.text as NSString).length
        let selection = try XCTUnwrap(controller.editorTextView?.selectedRange)
        XCTAssertLessThanOrEqual(NSMaxRange(selection), length,
                                 "Find Next must never select past the buffer")
        XCTAssertEqual(bar.matchCountLabel.stringValue, "No matches",
                       "the stale match list must be discarded, not reused")
    }

    // MARK: - R5: programmatic tab switches refresh the find bar

    func testSelectTabRefreshesFindBarCounts() throws {
        let (controller, _) = makeController()
        let first = try XCTUnwrap(controller.tabStore.selectedDocument)
        first.text = "needle needle"

        controller.addNewTab()
        let second = try XCTUnwrap(controller.tabStore.selectedDocument)
        second.text = "haystack"

        controller.selectTab(at: 0)
        controller.toggleFindBar()
        let bar = try XCTUnwrap(controller.findBar)
        bar.searchField.stringValue = "needle"
        bar.performFind()
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")

        // Cmd+1-9 / Cmd+Shift+] / doc-switcher path: only the controller's
        // selectTab runs, and it must post the tab-selection notice.
        controller.selectTab(at: 1)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "No matches",
                       "the find bar must re-search the newly selected document")

        controller.selectTab(at: 0)
        XCTAssertEqual(bar.matchCountLabel.stringValue, "1 of 2")
    }

    // MARK: - View > View Current File In

    func testViewMenuHasViewCurrentFileInDefaultBrowser() throws {
        let delegate = HexpadAppDelegate()
        let menu = delegate.buildMainMenu()
        let viewMenu = try XCTUnwrap(menu.item(withTitle: "View")?.submenu)
        let viewCurrentItem = try XCTUnwrap(viewMenu.item(withTitle: "View Current File In"))
        let viewCurrentMenu = try XCTUnwrap(viewCurrentItem.submenu)

        let defaultBrowser = try XCTUnwrap(viewCurrentMenu.items.first { $0.title == "Default Browser" })
        XCTAssertEqual(defaultBrowser.action, #selector(HexpadAppDelegate.viewCurrentFileInBrowser(_:)))
        XCTAssertNil(defaultBrowser.target, "validation reaches the delegate through the responder chain")
        XCTAssertEqual(defaultBrowser.keyEquivalent, "")
    }

    // MARK: - Help menu

    /// Help carries the two N++-parity links after About, and each item holds a
    /// real URL for the shared browser action. No NSWorkspace call here: the
    /// test only inspects wiring, never opens a browser.
    func testHelpMenuHasManualAndProjectLinks() throws {
        let delegate = HexpadAppDelegate()
        let helpMenu = delegate.makeHelpMenu()

        XCTAssertEqual(helpMenu.items.first?.title, "About Hexpad")

        let manual = try XCTUnwrap(helpMenu.item(withTitle: "Hexpad Online Manual"))
        let project = try XCTUnwrap(helpMenu.item(withTitle: "Hexpad Project Page"))

        let manualURL = try XCTUnwrap(manual.representedObject as? URL)
        let projectURL = try XCTUnwrap(project.representedObject as? URL)
        XCTAssertEqual(manualURL.absoluteString, HexpadAppDelegate.onlineManualURL)
        XCTAssertEqual(projectURL.absoluteString, HexpadAppDelegate.projectPageURL)
        XCTAssertEqual(manualURL.scheme, "https")
        XCTAssertEqual(projectURL.scheme, "https")

        for item in [manual, project] {
            XCTAssertEqual(item.action, #selector(HexpadAppDelegate.openHelpLink(_:)))
            XCTAssertTrue(item.target is HexpadAppDelegate)
            XCTAssertTrue(item.isEnabled, "a parsed URL keeps the link enabled")
        }
    }

    // MARK: - File > Open Recent commands

    /// Points SessionStore at a throwaway directory so recents tests never read
    /// or write the real session file, then hands back a fresh manager.
    func withIsolatedRecents(_ body: (RecentFilesManager) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-recents-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        SessionStore.overrideDirectory = directory
        defer {
            SessionStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: directory)
        }
        try body(RecentFilesManager())
    }

    /// The submenu carries N++'s three commands after the file list; the
    /// initial build must include them, since only menuNeedsUpdate adds files.
    func testOpenRecentSubmenuHasTheThreeRecentFileCommands() throws {
        let delegate = HexpadAppDelegate()
        let openRecent = try XCTUnwrap(delegate.makeFileMenu().item(withTitle: "Open Recent")?.submenu)

        XCTAssertEqual(Array(openRecent.items.map(\.title).suffix(3)),
                       ["Restore Recent Closed File", "Open All Recent Files", "Empty Recent Files List"])

        let restore = try XCTUnwrap(openRecent.item(withTitle: "Restore Recent Closed File"))
        XCTAssertEqual(restore.action, #selector(HexpadAppDelegate.restoreRecentClosedFile))
        XCTAssertTrue(restore.target is HexpadAppDelegate)

        let openAll = try XCTUnwrap(openRecent.item(withTitle: "Open All Recent Files"))
        XCTAssertEqual(openAll.action, #selector(HexpadAppDelegate.openAllRecentFiles))
        XCTAssertTrue(openAll.target is HexpadAppDelegate)

        let empty = try XCTUnwrap(openRecent.item(withTitle: "Empty Recent Files List"))
        XCTAssertEqual(empty.action, #selector(HexpadAppDelegate.emptyRecentFilesList))
        XCTAssertTrue(empty.target is HexpadAppDelegate)
    }

    /// Rebuilding for display keeps the three commands, and with no recents
    /// they validate as disabled.
    func testOpenRecentCommandsSurviveMenuRebuildAndValidateOnEmptyList() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-recents-menu-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        SessionStore.overrideDirectory = directory
        defer {
            SessionStore.overrideDirectory = nil
            try? FileManager.default.removeItem(at: directory)
        }

        let delegate = HexpadAppDelegate()
        let openRecent = try XCTUnwrap(delegate.makeFileMenu().item(withTitle: "Open Recent")?.submenu)
        delegate.menuNeedsUpdate(openRecent)

        let restore = try XCTUnwrap(openRecent.item(withTitle: "Restore Recent Closed File"))
        let openAll = try XCTUnwrap(openRecent.item(withTitle: "Open All Recent Files"))
        let empty = try XCTUnwrap(openRecent.item(withTitle: "Empty Recent Files List"))
        XCTAssertEqual(openRecent.items.map(\.title),
                       ["No Recent Files", "", "Restore Recent Closed File",
                        "Open All Recent Files", "Empty Recent Files List"])
        XCTAssertFalse(delegate.validateMenuItem(restore))
        XCTAssertFalse(delegate.validateMenuItem(openAll))
        XCTAssertFalse(delegate.validateMenuItem(empty))
    }

    func testRecentFilesManagerRemoveAllClearsList() throws {
        try withIsolatedRecents { manager in
            manager.addRecent("/tmp/hexpad-recents-a.txt")
            manager.addRecent("/tmp/hexpad-recents-b.txt")
            XCTAssertFalse(manager.recents.isEmpty)

            manager.removeAll()

            XCTAssertTrue(manager.recents.isEmpty)
            XCTAssertNil(manager.mostRecentClosedFile())
        }
    }

    /// "Most recent closed" is the newest entry not currently open: the manager
    /// has no separate closed history, so open tabs are the exclusion signal.
    func testMostRecentClosedFileSkipsCurrentlyOpenEntries() throws {
        try withIsolatedRecents { manager in
            manager.addRecent("/tmp/hexpad-recents-b.txt")
            manager.addRecent("/tmp/hexpad-recents-a.txt") // newest

            XCTAssertEqual(manager.mostRecentClosedFile()?.path, "/tmp/hexpad-recents-a.txt")
            XCTAssertEqual(manager.mostRecentClosedFile(openPaths: ["/tmp/hexpad-recents-a.txt"])?.path,
                           "/tmp/hexpad-recents-b.txt")
            XCTAssertNil(manager.mostRecentClosedFile(openPaths: Set(manager.recents)))
        }
    }

    // MARK: - File > Open Containing Folder / Open in Default Viewer

    /// Both hand-offs are nil-targeted delegate actions placed in N++'s order:
    /// the submenu right after Open..., the viewer item at the end of the open
    /// group, ahead of Save.
    func testFileMenuHasOpenContainingFolderAndDefaultViewerItems() throws {
        let delegate = HexpadAppDelegate()
        let fileMenu = delegate.makeFileMenu()

        XCTAssertEqual(Array(fileMenu.items.prefix(12).map(\.title)),
                       ["New Window", "New Tab", "Open...", "Open Containing Folder",
                        "Open Recent", "Open Folder as Workspace…",
                        "Open Project Workspace…", "Save Project Workspace…",
                        "Open in Default Viewer",
                        "Save", "Save As...", "Save All"])

        let containingItem = try XCTUnwrap(fileMenu.item(withTitle: "Open Containing Folder"))
        let containingMenu = try XCTUnwrap(containingItem.submenu)

        XCTAssertEqual(containingMenu.items.map(\.title), ["Finder", "Terminal"])

        let finder = try XCTUnwrap(containingMenu.item(withTitle: "Finder"))
        XCTAssertEqual(finder.action, #selector(HexpadAppDelegate.openContainingFolderInFinder(_:)))
        XCTAssertNil(finder.target, "validation reaches the delegate through the responder chain")
        XCTAssertEqual(finder.keyEquivalent, "")

        let terminal = try XCTUnwrap(containingMenu.item(withTitle: "Terminal"))
        XCTAssertEqual(terminal.action, #selector(HexpadAppDelegate.openContainingFolderInTerminal(_:)))
        XCTAssertNil(terminal.target)
        XCTAssertEqual(terminal.keyEquivalent, "")

        let viewer = try XCTUnwrap(fileMenu.item(withTitle: "Open in Default Viewer"))
        XCTAssertEqual(viewer.action, #selector(HexpadAppDelegate.openInDefaultViewer(_:)))
        XCTAssertNil(viewer.target)
        XCTAssertNil(viewer.submenu)
        XCTAssertEqual(viewer.keyEquivalent, "")
    }

    /// The shared gate behind all three commands: no file, no menu item. With
    /// no window at all (no focused document) both containing-folder leaves
    /// validate as disabled, exactly like the untitled case.
}
