import AppKit
import HexpadKit
import Sparkle

@main
class HexpadAppDelegate: NSObject, NSApplicationDelegate {
    
    /// Command-line options parsed from the launch arguments. Set for real
    /// in `main()` before the app starts; the default covers delegates that
    /// AppKit (or a test host) creates without going through `main()`.
    static var launchOptions: CommandLineOptions =
        CommandLineOptions.parse(CommandLine.arguments)

    /// Instance view of the shared ``launchOptions`` above, so a delegate
    /// instance can be handed a specific set of options.
    var launchOptions: CommandLineOptions {
        get { Self.launchOptions }
        set { Self.launchOptions = newValue }
    }

    // No MainMenu.nib exists, so the @main synthesis would never connect a delegate.
    // Bootstrap manually: create the app, attach the delegate, run.
    static func main() {
        launchOptions = CommandLineOptions.parse(CommandLine.arguments)
        if launchOptions.help {
            FileHandle.standardOutput.write(
                Data((CommandLineOptions.usage + "\n").utf8))
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = HexpadAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps: true)
        app.run()
    }
    
    private var mainWindow: MainWindow?
    private var windowController: MainWindowController?

    /// Launch-ordering guard for files handed to us by Launch Services.
    /// On a cold launch (`open -a Hexpad file.txt`, Finder Open With), AppKit
    /// can deliver `application(_:open urls:)` BEFORE `applicationDidFinishLaunching`.
    /// Opening at that moment builds a temporary window for the file, then the
    /// normal launch path creates another "Untitled" window and orders it in
    /// front, so the file window ends up buried and the user sees no file.
    /// Queue early arrivals and drain them once the real launch window exists.
    private var pendingExternalURLs: [URL] = []
    private var didFinishLaunching = false
    /// Windows opened with File > New Window. Retained here so their editors and
    /// watchers stay alive; removed when the window closes.
    private var extraWindowControllers: [MainWindowController] = []

    /// Test seam (ShortcutMapper/NewInstance tests): the extra windows opened
    /// via File > New Window, primary excluded.
    var additionalWindowControllersForTest: [MainWindowController] {
        extraWindowControllers
    }

    /// Test seam: closes every additional window (headless tests have no
    /// window-server lifecycle to lean on).
    private var isClosingAdditionalWindowsForTest = false
    func closeAllAdditionalWindowsForTest() {
        isClosingAdditionalWindowsForTest = true
        defer { isClosingAdditionalWindowsForTest = false }
        for controller in extraWindowControllers {
            controller.mainWindow?.close()
        }
        extraWindowControllers.removeAll()
    }

    /// Test seam: count of live windows the delegate owns (primary + extras).
    var numberOfWindows: Int {
        (windowController != nil ? 1 : 0) + extraWindowControllers.count
    }
    private var preferencesWindowController: PreferencesWindowController?
    private var shortcutMapperWindowController: ShortcutMapperWindowController?
    private var styleConfiguratorWindowController: StyleConfiguratorWindowController?
    private var udlDefinitionWindowController: UDLDefinitionWindowController?
    private var characterPanelController: CharacterPanelWindowController?
    private(set) var updaterController: SPUStandardUpdaterController?
    /// First-launch welcome splash. Retained for the session after it is shown.
    private var welcomeWindowController: WelcomeWindowController?

    /// Test seam: the splash created by the launch path, if any.
    var welcomeSplashForTest: WelcomeWindowController? { welcomeWindowController }
    private let recentFilesManager = RecentFilesManager()
    var openRecentMenu: NSMenu?
    var appearanceMenu: NSMenu?
    var playMacroMenu: NSMenu?
    var deleteMacroMenu: NSMenu?
    /// Edit > Read-Only items, retained so the controller's tab-switch path can
    /// refresh their checkmarks without waiting for the menu to open again.
    var readOnlyMenuItem: NSMenuItem?
    var readOnlyAllMenuItem: NSMenuItem?
    
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Hexpad has one tab system (TabBarView). Native window tabbing is off
        // app-wide so helper windows created outside MainWindow (function list,
        // find in files, preferences) cannot join a document window's tab
        // group. Set before AppKit restores window state: a restored window
        // could otherwise join a native group before the policy took effect.
        Self.applyWindowTabbingPolicy()
        // Finder → Services → Open in Hexpad. The provider must be in place
        // before AppKit assembles the Services menu, and it must implement the
        // selector the NSServices entry names (project.yml → Info.plist).
        NSApp.servicesProvider = self
    }

    /// Applies the app-wide native-tabbing opt-out. Extracted so a headless
    /// test can pin the flag without running the whole launch sequence.
    static func applyWindowTabbingPolicy() {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        restoreAppearance()
        updaterController = SPUStandardUpdaterController(startingUpdater: true,
                                                         updaterDelegate: nil,
                                                         userDriverDelegate: nil)
        // Keybinding edits rebuild the whole menu: one code path applies the
        // overrides, and the rebuilt Keybindings submenu shows the new chords.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keybindingsDidChange(_:)),
                                               name: .keybindingsDidChange,
                                               object: nil)
        // Define Your Language edits change the Language menu's UDL entries;
        // rebuild the menu through the same path.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(udlListDidChange(_:)),
                                               name: .hexpadUDLListDidChange,
                                               object: nil)
        NSApplication.shared.mainMenu = buildMainMenu()
        
        let window = MainWindow()
        mainWindow = window
        
        let controller = MainWindowController(window: window)
        windowController = controller
        
        window.contentViewController = controller
        // The primary needs the same close lifecycle as an extra window.
        // Without this, closing it skips windowShouldClose/windowWillClose and
        // strands its buffers in a controller nothing can reach again.
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        
        controller.recentFilesManager = recentFilesManager
        let didRestoreSession = restoreLaunchSession()
        // Persisted font/wrap/theme preferences are the startup defaults. The
        // restore path binds a tab and would otherwise leave a fresh install on
        // the built-in defaults until the first tab switch.
        controller.applyPreferences()
        // After restore: the first-launch rule decides whether it appears, and
        // a restored editor keeps key status.
        showWelcomeSplashIfNeeded(restoredSession: didRestoreSession)

        // Drain any files AppKit delivered before the launch window existed.
        // Must be last: the primary window is now key and the restored session
        // is in place, so these tabs land in the window the user actually sees.
        didFinishLaunching = true
        drainPendingExternalURLs()
        // Command-line files last: if Launch Services delivered the same
        // paths, `openFile(atPath:)` dedupes to the open tab, and applying
        // `-ro`/`-l`/`-c` afterwards keeps the final caret where the
        // invocation asked for it.
        openCommandLineFiles()
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
    
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Quit confirmation for unsaved changes: matches the close-tab alert
        // style (Save All / Don't Save / Cancel). Save All writes every dirty
        // document before proceeding; Don't Save discards; Cancel aborts.
        let dirtyDocs = allWindowControllers.flatMap { $0.allPanes.flatMap { $0.tabStore.documents } }
            .filter { $0.unsavedChanges }
        if !dirtyDocs.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Do you want to save the changes you made to your documents?"
            alert.informativeText = "Your changes will be lost if you don't save them."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save All")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            let response = alert.runModal()
            let resolution = Self.quitResolution(dirtyCount: dirtyDocs.count,
                                                 response: response,
                                                 saveSucceeded: true)
            if resolution == .terminateCancel {
                return .terminateCancel
            }
            if response == .alertFirstButtonReturn {
                // Save All: write every dirty document in every open window.
                // A cancelled untitled Save panel or a failed write aborts the
                // quit instead of dropping the remaining buffers. The sweep
                // itself is dialog-free; surface any write failures here.
                var saveAllSucceeded = true
                var saveAllFailures: [String] = []
                for controller in allWindowControllers {
                    if !controller.saveAllDocuments(quitting: true, failures: &saveAllFailures) {
                        saveAllSucceeded = false
                        break
                    }
                }
                if !saveAllSucceeded {
                    showSaveAllFailures(saveAllFailures)
                    return .terminateCancel
                }
            }
        }
        // Dirty documents stay dirty on quit; the session store preserves dirty
        // buffers. saveMergedSession writes immediately (superseding the
        // debounced write), so the quit path never waits for a pending timer.
        // The prompt above governs whether unsaved EDITS are preserved; the
        // snapshot behavior is unchanged.
        saveMergedSession()
        return .terminateNow
    }

    /// Surfaces Save All write failures from an interactive sweep. The
    /// controller's sweep is dialog-free so headless tests can drive it; only
    /// the menu and quit callers show this alert.
    private func showSaveAllFailures(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = "Failed to save file:\n" + failures.joined(separator: "\n")
        alert.alertStyle = .critical
        alert.runModal()
    }

    /// Testable quit decision. With no dirty documents termination proceeds
    /// immediately. Otherwise the modal response maps as follows, matching the
    /// alert button order (Save All / Don't Save / Cancel):
    ///   .alertFirstButtonReturn  (Save All)  -> .terminateNow
    ///   .alertSecondButtonReturn (Don't Save) -> .terminateNow
    ///   .alertThirdButtonReturn  (Cancel)     -> .terminateCancel
    static func quitResolution(dirtyCount: Int, response: NSApplication.ModalResponse, saveSucceeded: Bool) -> NSApplication.TerminateReply {
        guard dirtyCount > 0 else { return .terminateNow }
        switch response {
        case .alertFirstButtonReturn:  // Save All
            return saveSucceeded ? .terminateNow : .terminateCancel
        case .alertSecondButtonReturn: // Don't Save
            return .terminateNow
        case .alertThirdButtonReturn:  // Cancel
            return .terminateCancel
        default:
            return .terminateCancel
        }
    }

    // MARK: - Window close

    /// Testable window-close decision. With no dirty documents the close proceeds
    /// immediately. Otherwise the modal response maps as follows, matching the
    /// tab-close alert button order (Save / Don't Save / Cancel):
    ///   .alertFirstButtonReturn  (Save)       -> close only if the save succeeded
    ///   .alertSecondButtonReturn (Don't Save) -> close
    ///   .alertThirdButtonReturn  (Cancel)     -> abort close
    static func windowShouldCloseResolution(dirtyCount: Int, response: NSApplication.ModalResponse, saveSucceeded: Bool) -> Bool {
        guard dirtyCount > 0 else { return true }
        switch response {
        case .alertFirstButtonReturn:  // Save
            return saveSucceeded
        case .alertSecondButtonReturn: // Don't Save
            return true
        case .alertThirdButtonReturn:  // Cancel
            return false
        default:
            return false
        }
    }

    /// Every open window's controller, primary first. Menu actions that are
    /// targeted at this delegate resolve against the key window instead.
    private var allWindowControllers: [MainWindowController] {
        ([windowController].compactMap { $0 }) + extraWindowControllers
    }

    /// Test seam for headless menu validation: AppKit does not establish a key
    /// window inside the unit-test host, so tests inject the controller they
    /// want the delegate to act on. Production never sets this.
    var activeControllerOverride: MainWindowController?

    /// The controller for the key window, so File/Edit actions follow the window
    /// the user is working in. Falls back to the primary window (also the case
    /// while a sheet or panel owns key status).
    var activeController: MainWindowController? {
        if let override = activeControllerOverride { return override }
        if let controller = NSApp.keyWindow?.contentViewController as? MainWindowController {
            return controller
        }
        return windowController
    }

    /// Writes one session containing every open window's tabs.
    ///
    /// Snapshots are built here, on the main thread, and handed to
    /// `SessionStore` as finished dictionaries. Additional windows skip their
    /// own scheduled writes (`isAdditionalWindow`), so this is the only path
    /// that can persist their buffers.
    private func saveMergedSession() {
        // A `-nosession` launch must not overwrite the saved session on
        // quit/close: drop every pending debounced build/write, then keep
        // this launch's tabs out of session.json entirely.
        if Self.launchOptions.noSession {
            for controller in allWindowControllers {
                controller.cancelPendingSessionSnapshot()
            }
            SessionStore.cancelScheduledSave()
            return
        }
        // The Backup preference can turn session snapshots off entirely: quitting
        // then leaves the previous file untouched and the next launch starts
        // empty instead of restoring stale tabs.
        guard PreferencesStore.load().sessionSnapshotEnabled else { return }
        let controllers = allWindowControllers
        guard !controllers.isEmpty else { return }
        // An immediate merged write supersedes every controller's debounced
        // build; drop those trailing-edge items so they cannot land later with
        // a single-window snapshot and replace this one.
        for controller in controllers {
            controller.cancelPendingSessionSnapshot()
        }
        for controller in controllers {
            controller.captureSessionState()
        }
        let snapshots = controllers.map { $0.sessionSnapshot() }
        let primary = snapshots.first
        var windows: [[String: Any]] = []
        if snapshots.count > 1 {
            windows = snapshots.map { snap in
                var dict: [String: Any] = [
                    "tabs": snap.tabs,
                    "selectedIndex": snap.selectedIndex
                ]
                if !snap.secondaryTabs.isEmpty {
                    dict["secondaryTabs"] = snap.secondaryTabs
                }
                if let secondarySelectedIndex = snap.secondarySelectedIndex {
                    dict["secondarySelectedIndex"] = secondarySelectedIndex
                }
                return dict
            }
        }
        let merged = SessionStore.Snapshot(tabs: primary?.tabs ?? [],
                                           selectedIndex: primary?.selectedIndex ?? 0,
                                           secondaryTabs: primary?.secondaryTabs ?? [],
                                           secondarySelectedIndex: primary?.secondarySelectedIndex,
                                           windows: windows)
        try? SessionStore.save(merged)
    }
    
    // MARK: - Session
    
    /// Restores saved tabs into the primary window. Returns whether any
    /// document survived the restore filter, which the welcome splash uses to
    /// decide whether it may take key status.
    @discardableResult
    private func restoreSession() -> Bool {
        guard PreferencesStore.load().sessionSnapshotEnabled else { return false }
        guard let snapshot = SessionStore.restoreSnapshot() else { return false }
        let tabs = TabStore.fromSessionData(snapshot.tabs)
        let restoredPrimary = applyRestoredTabs(tabs,
                                                selectedIndex: snapshot.selectedIndex,
                                                secondaryTabsData: snapshot.secondaryTabs,
                                                secondarySelectedIndex: snapshot.secondarySelectedIndex)
        restoreExtraWindows(from: snapshot)
        return restoredPrimary
    }

    /// The session a launch starts from, following the command-line flags:
    /// `-openSession <path>` loads that file instead of the saved session
    /// (an explicit request, so it applies even with `-nosession`, which
    /// still suppresses the save on quit), `-nosession` alone restores
    /// nothing, and a bad explicit file reports an alert and falls back to
    /// the normal launch path.
    private func restoreLaunchSession() -> Bool {
        let options = Self.launchOptions
        if let path = options.openSessionPath {
            if let restored = restoreSessionFromFile(atPath: path) {
                return restored
            }
            // Bad file: fall back to the normal launch.
            return options.noSession ? false : restoreSession()
        }
        return options.noSession ? false : restoreSession()
    }

    /// Restores extra windows described by a per-window session snapshot.
    /// The primary window (index 0) is restored by the caller; entries from
    /// index 1 onward each become a new extra window.
    private func restoreExtraWindows(from snapshot: SessionStore.Snapshot) {
        guard snapshot.windows.count > 1 else { return }
        for entry in snapshot.windows.dropFirst() {
            let tabsData = entry["tabs"] as? [[String: Any]] ?? []
            let selectedIndex = entry["selectedIndex"] as? Int ?? 0
            let secondaryTabsData = entry["secondaryTabs"] as? [[String: Any]] ?? []
            let secondarySelectedIndex = entry["secondarySelectedIndex"] as? Int
            let tabs = TabStore.fromSessionData(tabsData)
            let controller = newWindow()
            let applied = applyRestoredTabs(tabs,
                                            selectedIndex: selectedIndex,
                                            secondaryTabsData: secondaryTabsData,
                                            secondarySelectedIndex: secondarySelectedIndex,
                                            to: controller)
            if !applied {
                closeExtraWindow(controller)
            }
        }
    }

    /// Closes an extra window created during restore that ended up empty.
    /// Removes it from the controller registry before closing so the normal
    /// close delegate path does not prompt or re-save.
    private func closeExtraWindow(_ controller: MainWindowController) {
        guard let idx = extraWindowControllers.firstIndex(where: { $0 === controller }) else { return }
        let closing = extraWindowControllers.remove(at: idx)
        // Close before dropping the controller's window reference: closing
        // through `mainWindow` after `releaseWindowReference()` is a no-op and
        // leaves the empty restored window on screen. The controller is already
        // out of the registry, so windowWillClose does not prompt or re-save.
        closing.mainWindow?.close()
        closing.releaseWindowReference()
    }

    /// Loads an explicit session file (`-openSession`) through the same
    /// throwing decoder as File > Load Session…. Returns nil (after showing
    /// an alert) when the file cannot be read, so the caller can fall back
    /// to a normal launch with the workspace intact.
    private func restoreSessionFromFile(atPath path: String) -> Bool? {
        do {
            let snapshot = try SessionStore.loadSnapshot(from: URL(fileURLWithPath: path))
            let tabs = TabStore.fromSessionData(snapshot.tabs)
            let restoredPrimary = applyRestoredTabs(tabs,
                                                    selectedIndex: snapshot.selectedIndex,
                                                    secondaryTabsData: snapshot.secondaryTabs,
                                                    secondarySelectedIndex: snapshot.secondarySelectedIndex)
            restoreExtraWindows(from: snapshot)
            return restoredPrimary
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could Not Open Session"
            if (error as? SessionFileError) == .invalidFormat {
                alert.informativeText = "The session file \u{201C}\(path)\u{201D} is not a valid Hexpad session."
            } else {
                alert.informativeText = "Failed to load the session file \u{201C}\(path)\u{201D}: \(error.localizedDescription)"
            }
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return nil
        }
    }

    /// Applies restored tabs to a window: the restorable filter and
    /// selection resolution shared by the saved session and an explicit
    /// `-openSession` file. Returns whether any document survived.
    @discardableResult
    private func applyRestoredTabs(_ tabs: TabStore,
                                   selectedIndex index: Int,
                                   secondaryTabsData: [[String: Any]] = [],
                                   secondarySelectedIndex: Int? = nil,
                                   to controller: MainWindowController? = nil) -> Bool {
        let target = controller ?? windowController
        // Resolve the saved selection by identity in the pre-filter array.
        // Restored documents get fresh UUIDs, so the persisted id cannot be
        // used; filtering can also drop tabs before the selection, which is
        // why the saved index itself cannot be reused.
        let selectedDocument = tabs.documents.indices.contains(index)
            ? tabs.documents[index]
            : nil

        // Keep all tabs, including file-backed tabs whose file has disappeared.
        // Missing files are restored as placeholders (marked fileMissing) so the
        // buffer is not silently dropped. This reads metadata only: restored
        // DocumentModels hold their text lazily.
        let validDocs = Self.restorableDocuments(from: tabs.documents)
        Self.markMissingFilePlaceholders(in: validDocs)

        // Restore tab store with filtered documents
        let restoredTabs = TabStore()
        for doc in validDocs {
            restoredTabs.addDocument(doc)
        }

        // Follow the selected document to its post-filter index; a dropped
        // selection (or an empty session) falls back to the first tab.
        let restoredIndex = selectedDocument.flatMap { selected in
            validDocs.firstIndex { $0 === selected }
        } ?? 0
        restoredTabs.selectedIndex = restoredIndex

        target?.tabStore.documents = restoredTabs.documents
        target?.tabStore.selectedIndex = restoredIndex
        target?.refreshTabBar()
        // Binding the selected tab is what materializes its buffer; the other
        // restored tabs stay as metadata until the user first displays them.
        target?.updateEditor()

        var restoredSecondary = false
        if !secondaryTabsData.isEmpty {
            let secondaryStore = TabStore.fromSessionData(secondaryTabsData)
            let secondaryIndex = secondarySelectedIndex ?? 0
            let secondarySelectedDocument = secondaryStore.documents.indices.contains(secondaryIndex)
                ? secondaryStore.documents[secondaryIndex]
                : nil
            let validSecondary = Self.restorableDocuments(from: secondaryStore.documents)
            Self.markMissingFilePlaceholders(in: validSecondary)
            if !validSecondary.isEmpty {
                let restoredSecondaryIndex = secondarySelectedDocument.flatMap { selected in
                    validSecondary.firstIndex { $0 === selected }
                } ?? 0
                target?.restoreSecondaryGroup(documents: validSecondary,
                                              selectedIndex: restoredSecondaryIndex)
                restoredSecondary = true
            }
        }
        return !validDocs.isEmpty || restoredSecondary
    }

    /// Marks restored file-backed documents whose backing file is missing.
    /// The flag is not persisted; it is recomputed from disk at restore time.
    private static func markMissingFilePlaceholders(in documents: [DocumentModel]) {
        for doc in documents {
            guard let path = doc.filePath?.path else { continue }
            doc.fileMissing = !FileManager.default.fileExists(atPath: path)
        }
    }

    /// Shows the first-launch welcome splash after session restore. The
    /// controller owns the defaults rule; `restoredSession` only decides
    /// whether the splash may become key (it must not steal focus from a
    /// restored document window, so it is ordered front instead).
    func showWelcomeSplashIfNeeded(restoredSession: Bool) {
        guard welcomeWindowController == nil else { return }
        let splash = WelcomeWindowController()
        guard splash.presentIfNeeded(makeKey: !restoredSession) else { return }
        welcomeWindowController = splash
    }

    /// Test seam: runs the same launch restore path against an already-built
    /// controller so a headless test can observe which restored tabs were
    /// materialized eagerly. Production calls `restoreSession()` from
    /// `applicationDidFinishLaunching`.
    func restoreSessionForTest(into controller: MainWindowController) {
        windowController = controller
        restoreSession()
    }

    /// Test seam: files queued before launch, exposed so cold-launch tests can
    /// assert what was held back without waiting for a real launch.
    var pendingExternalURLsForTest: [URL] { pendingExternalURLs }

    /// Test seam: completes the launch phase against an already-built
    /// controller, then replays any queued external files. Production runs the
    /// same ordering at the end of `applicationDidFinishLaunching`.
    func completeLaunchForTest(into controller: MainWindowController) {
        windowController = controller
        didFinishLaunching = true
        drainPendingExternalURLs()
    }

    /// Test seam: replays queued external files without completing launch, to
    /// pin that draining stays gated on `didFinishLaunching` and is one-shot.
    func drainPendingExternalURLsForTest() {
        drainPendingExternalURLs()
    }

    /// Chooses which documents from a saved session are worth restoring.
    ///
    /// File-backed tabs are kept even when their file has disappeared; the
    /// restore path marks them as missing placeholders so the buffer is not
    /// silently dropped. Untitled buffers are always kept.
    static func restorableDocuments(from documents: [DocumentModel]) -> [DocumentModel] {
        documents
    }
    
    // MARK: - Menu
    
    func buildMainMenu() -> NSMenu {
        let menu = NSMenu()

        let appItem = NSMenuItem()
        appItem.submenu = makeAppMenu()
        menu.addItem(appItem)

        menu.addItem(topLevelMenuItem(title: "File", submenu: makeFileMenu()))
        menu.addItem(topLevelMenuItem(title: "Edit", submenu: makeEditMenu()))
        menu.addItem(topLevelMenuItem(title: "Format", submenu: makeFormatMenu()))
        menu.addItem(topLevelMenuItem(title: "Text", submenu: makeTextMenu()))
        menu.addItem(topLevelMenuItem(title: "Search", submenu: makeSearchMenu()))
        menu.addItem(topLevelMenuItem(title: "View", submenu: makeViewMenu()))
        menu.addItem(topLevelMenuItem(title: "Encoding", submenu: makeEncodingMenu()))
        menu.addItem(topLevelMenuItem(title: "Line Ops", submenu: makeLineOpsMenu()))
        menu.addItem(topLevelMenuItem(title: "Language", submenu: makeLanguageMenu()))
        menu.addItem(topLevelMenuItem(title: "Macro", submenu: makeMacroMenu()))
        menu.addItem(topLevelMenuItem(title: "Run", submenu: makeRunMenu()))
        menu.addItem(topLevelMenuItem(title: "Tools", submenu: makeToolsMenu()))
        menu.addItem(topLevelMenuItem(title: "Window", submenu: makeWindowMenu()))
        let helpMenu = makeHelpMenu()
        menu.addItem(topLevelMenuItem(title: "Help", submenu: helpMenu))
        NSApp.helpMenu = helpMenu

        NSApplication.shared.menu = menu
        return menu
    }

    /// Wraps a section's submenu in the untitled, actionless top-level item
    /// AppKit expects, under the title the menu bar shows.
    private func topLevelMenuItem(title: String, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }
    
    // MARK: - Copy to Clipboard

    /// Edit > Copy to Clipboard. All five entries share this action; the item
    /// tag picks the variant. "All" spans both split groups, because every
    /// file-backed tab in the window is fair game regardless of focus.
    @objc func copyPathToClipboard(_ sender: NSMenuItem) {
        guard let controller = activeController,
              let variant = CopyPathVariant(rawValue: sender.tag) else { return }
        let documents = controller.allPanes.flatMap { $0.tabStore.documents }
        guard let text = CopyPathCollector.text(for: variant,
                                                selected: controller.tabStore.selectedDocument,
                                                documents: documents) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
    
    // MARK: - Appearance
    
    @objc func setAppearanceSystem() {
        NSApp.appearance = nil
        UserDefaults.standard.set("system", forKey: "appearanceMode")
        updateAppearanceCheckmarks()
    }
    
    @objc func setAppearanceLight() {
        NSApp.appearance = NSAppearance(named: .aqua)
        UserDefaults.standard.set("light", forKey: "appearanceMode")
        updateAppearanceCheckmarks()
    }
    
    @objc func setAppearanceDark() {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        UserDefaults.standard.set("dark", forKey: "appearanceMode")
        updateAppearanceCheckmarks()
    }
    
    private func restoreAppearance() {
        let mode = UserDefaults.standard.string(forKey: "appearanceMode") ?? "system"
        switch mode {
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
    }
    
    func updateAppearanceCheckmarks() {
        guard let menu = appearanceMenu else { return }
        let mode = UserDefaults.standard.string(forKey: "appearanceMode") ?? "system"
        for item in menu.items {
            switch item.tag {
            case 0: item.state = (mode == "system") ? .on : .off
            case 1: item.state = (mode == "light") ? .on : .off
            case 2: item.state = (mode == "dark") ? .on : .off
            default: item.state = .off
            }
        }
    }
    
    // MARK: - Menu Actions
    
    @objc func newTab() {
        activeController?.addNewTab()
    }
    
    @discardableResult
    @objc func newWindow() -> MainWindowController {
        // A real second window (Notepad++ File > New Window), not another tab.
        // It owns its own tab groups, editors and watchers; the primary
        // controller keeps the session writes and the quit path merges all
        // windows into one snapshot.
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        controller.isAdditionalWindow = true
        controller.recentFilesManager = recentFilesManager
        window.contentViewController = controller
        window.delegate = self
        extraWindowControllers.append(controller)
        window.makeKeyAndOrderFront(nil)
        controller.applyPreferences()
        return controller
    }
    
    @objc func openFile() {
        activeController?.openFile()
    }
    
    @objc func saveFile() {
        activeController?.saveFile()
    }
    
    @objc func saveAsFile() {
        activeController?.saveAsFile()
    }

    /// P16c: writes a copy of the focused buffer to a user-chosen destination
    /// without retargeting the document (no path change, no dirty reset).
    @objc func saveACopyAs(_ sender: Any?) {
        activeController?.saveACopyAs()
    }

    /// P16c: renames the focused document's backing file, or performs a Save As
    /// for an untitled buffer. The tab is never closed.
    @objc func renameFile(_ sender: Any?) {
        activeController?.renameFile()
    }

    /// P16c-1: one-click print, same document/canvas as Print… but without the
    /// print panel.
    @objc func printNow(_ sender: Any?) {
        activeController?.printDocumentNow(sender)
    }
    
    @objc func saveAllFiles() {
        guard let controller = activeController else { return }
        var failures: [String] = []
        controller.saveAllDocuments(quitting: false, failures: &failures)
        showSaveAllFailures(failures)
    }

    /// P16d-2: File > Save Session… / Load Session…. The panels live on the
    /// controller; the delegate only forwards to the active window.
    @objc func saveSessionAs(_ sender: Any?) {
        activeController?.saveSessionAs()
    }

    @objc func loadSession(_ sender: Any?) {
        activeController?.loadSession()
    }
    
    @objc func openFolderAsWorkspace() {
        activeController?.openFolderAsWorkspace()
    }

    @objc func openProjectWorkspace() {
        activeController?.openProjectWorkspace()
    }

    @objc func saveProjectWorkspace() {
        activeController?.saveProjectWorkspace()
    }
    
    @objc func closeTab() {
        activeController?.closeSelectedTab()
    }
    
    /// P16d-1: File > Move to Trash. Closes the focused tab and moves its
    /// backing file to the macOS Trash, with the same dirty-save prompt Close
    /// Tab uses. Untitled documents are disabled by menu validation.
    @objc func moveToTrash(_ sender: Any?) {
        activeController?.trashSelectedDocument()
    }
    
    @objc func closeAllTabs() {
        activeController?.closeAllTabs()
    }

    // MARK: - Close Multiple Documents

    @objc func closeAllButActiveDocument() {
        activeController?.closeMultipleDocuments(.allButActive)
    }

    @objc func closeAllButPinnedDocuments() {
        // No pinning yet: with nothing pinned this closes every tab but the
        // active one, exactly like Close All but Active Document.
        activeController?.closeMultipleDocuments(.allButPinned)
    }

    @objc func closeAllDocumentsToLeft() {
        activeController?.closeMultipleDocuments(.toLeftOfActive)
    }

    @objc func closeAllDocumentsToRight() {
        activeController?.closeMultipleDocuments(.toRightOfActive)
    }

    @objc func closeAllUnchangedDocuments() {
        activeController?.closeMultipleDocuments(.unchanged)
    }
    
    @objc func toggleFindBar() {
        activeController?.toggleFindBar()
    }

    /// Toolbar Replace. Same bar as Find but opens in replace mode so the
    /// replacement field is visible and focused; the menu's Find item keeps
    /// its existing toggleFindBar wiring.
    @objc func toggleReplaceBar() {
        activeController?.toggleReplaceBar()
    }
    
    @objc func findNext() {
        activeController?.findNext()
    }
    
    @objc func findPrevious() {
        activeController?.findPrevious()
    }
    
    @objc func toggleWordWrap() {
        activeController?.toggleWordWrap()
    }

    // MARK: - Read-Only (P16d-3)

    /// Edit > Read-Only. Flips just the focused document; the controller owns
    /// the flag mutation and the checkmark refresh.
    @objc func toggleReadOnly() {
        activeController?.toggleReadOnly()
    }

    /// Edit > Read-Only for All Documents. Uses the focused document's NEW
    /// state as the value applied to every open tab.
    @objc func toggleReadOnlyForAll() {
        activeController?.toggleReadOnlyForAll()
    }

    @objc func toggleDocumentMap() {
        activeController?.toggleDocumentMap()
    }

    // MARK: - Show Symbol

    @objc func toggleShowWhitespace() {
        activeController?.toggleShowWhitespace()
    }

    @objc func toggleShowEOL() {
        activeController?.toggleShowEOL()
    }

    @objc func toggleShowAllCharacters() {
        activeController?.toggleShowAllCharacters()
    }

    @objc func toggleShowIndentGuide() {
        activeController?.toggleShowIndentGuide()
    }

    /// Checkmark for a View > Show Symbol toggle, or nil for any other action.
    /// Split out from validation so the on/off mapping is testable without a
    /// key window; `validateMenuItem` supplies the live preferences.
    static func showSymbolCheckmark(for action: Selector?,
                                    preferences: Preferences) -> NSControl.StateValue? {
        guard let action else { return nil }
        if action == #selector(HexpadAppDelegate.toggleShowWhitespace) {
            return preferences.showWhitespace ? .on : .off
        }
        if action == #selector(HexpadAppDelegate.toggleShowEOL) {
            return preferences.showEOL ? .on : .off
        }
        if action == #selector(HexpadAppDelegate.toggleShowAllCharacters) {
            // Notepad++'s Show All Characters is checked only when both glyph
            // families are on.
            return preferences.showWhitespace && preferences.showEOL ? .on : .off
        }
        if action == #selector(HexpadAppDelegate.toggleShowIndentGuide) {
            return preferences.showIndentGuide ? .on : .off
        }
        return nil
    }
    
    @objc func viewCurrentFileInBrowser(_ sender: NSMenuItem) {
        guard let controller = activeController,
              let url = controller.tabStore.selectedDocument?.filePath else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Open Containing Folder / Default Viewer

    /// File-backed focused document, or nil for an untitled buffer. Shared by
    /// the File-menu commands that hand the document to another application.
    func selectedFileURL() -> URL? {
        activeController?.tabStore.selectedDocument?.filePath
    }

    /// File > Open in Default Viewer. Same Launch Services hand-off as
    /// View > View Current File In, but the handler is left to the file type.
    @objc func openInDefaultViewer(_ sender: NSMenuItem) {
        guard let url = selectedFileURL() else { return }
        NSWorkspace.shared.open(url)
    }

    /// File > Open Containing Folder > Finder. Notepad++ opens the folder;
    /// revealing the file with it selected keeps the user oriented and is the
    /// macOS convention for "show me this file".
    @objc func openContainingFolderInFinder(_ sender: NSMenuItem) {
        guard let url = selectedFileURL() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// File > Open Containing Folder > Terminal. Handing the directory to
    /// NSWorkspace only starts a shell in $HOME; `open -a Terminal <dir>` makes
    /// Terminal itself chdir into the folder.
    @objc func openContainingFolderInTerminal(_ sender: NSMenuItem) {
        guard let url = selectedFileURL() else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Terminal", url.deletingLastPathComponent().path]
        try? process.run()
    }

    /// Notepad++ grays out Open in Default Viewer when the file's handler is
    /// the editor itself, since re-opening the already-focused buffer is a
    /// no-op. Split out from the menu validation (and given an explicit
    /// self-application) so the policy is testable without Launch Services. A
    /// nil handler keeps the item enabled so the system can report the failure.
    static func canOpenInDefaultViewer(fileURL: URL?,
                                       defaultApplication: URL?,
                                       selfApplication: URL) -> Bool {
        guard fileURL != nil else { return false }
        guard let defaultApplication else { return true }
        return defaultApplication.resolvingSymlinksInPath().standardizedFileURL.path
            != selfApplication.resolvingSymlinksInPath().standardizedFileURL.path
    }
    
    @objc func zoomIn() {
        activeController?.zoomIn()
    }
    
    @objc func zoomOut() {
        activeController?.zoomOut()
    }
    
    @objc func resetZoom() {
        activeController?.resetZoom()
    }

    // MARK: - Help

    /// Help menu browser links. The URL travels in `representedObject`; the
    /// menu builder only creates an item for a URL that parsed.
    @objc func openHelpLink(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Preferences

    /// Standard Cmd+, entry point. The delegate owns the controller, so the
    /// same window is reused for the lifetime of the app instead of stacking
    /// up duplicate preferences windows.
    @objc func showPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController()
        }
        preferencesWindowController?.targetController = activeController
        preferencesWindowController?.showWindow(nil)
        preferencesWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Style Configurator

    /// Settings > Style Configurator… (N++ Settings > Style Configurator).
    /// Reuses one window for the app's lifetime, like Preferences. After it
    /// comes forward, nudge the editors to repaint so a theme saved in a
    /// previous session is reflected even if no preference change occurred.
    @objc func showStyleConfigurator() {
        if styleConfiguratorWindowController == nil {
            styleConfiguratorWindowController = StyleConfiguratorWindowController()
        }
        styleConfiguratorWindowController?.showWindow(nil)
        styleConfiguratorWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .hexpadThemeDidChange, object: nil)
    }

    // MARK: - Shortcut Mapper

    /// Settings > Shortcut Mapper… (N++ Settings > Shortcut Mapper, read-only
    /// basics in v1). Reuses one window for the app's lifetime, like
    /// Preferences. The table walks the real menu tree so displayed chords
    /// always reflect the live menus (KeybindingStore overrides included).
    @objc func showShortcutMapper() {
        if shortcutMapperWindowController == nil {
            shortcutMapperWindowController = ShortcutMapperWindowController()
        }
        shortcutMapperWindowController?.reloadData(from: NSApp.mainMenu)
        shortcutMapperWindowController?.showWindow(nil)
        shortcutMapperWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Define Your Language

    /// Language > Define Your Language…. Reuses one window for the app's
    /// lifetime and re-reads the UDL files whenever it is reopened, so edits
    /// made to `userDefineLang.xml` outside the app are picked up.
    @objc func showUDLDefinition() {
        if udlDefinitionWindowController == nil {
            udlDefinitionWindowController = UDLDefinitionWindowController()
        }
        if udlDefinitionWindowController?.window?.isVisible != true {
            udlDefinitionWindowController?.reload()
        }
        udlDefinitionWindowController?.showWindow(nil)
        udlDefinitionWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Character Panel

    /// Edit > Character Panel… floating character map. Reuses one panel for
    /// the lifetime of the app, like the Find in Files window.
    @objc func toggleCharacterPanel() {
        if let controller = characterPanelController,
           controller.window?.isVisible == true {
            controller.window?.close()
            return
        }
        if characterPanelController == nil {
            characterPanelController = CharacterPanelWindowController()
        }
        if let font = CharacterPanelWindowController.fontFromFocusedEditor() {
            characterPanelController?.setFont(font)
        }
        characterPanelController?.showWindow(nil)
        characterPanelController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showCharacterPanel() {
        toggleCharacterPanel()
    }

    // MARK: - Help

    @objc func showDebugInfo() {
        DebugInfoWindowController.showDebugInfo(activeController: activeController)
    }

    @objc func showCommandLineArguments() {
        DebugInfoWindowController.showCommandLineArguments()
    }

    /// Testable report generator (H25a). Delegates to the window controller so
    /// both call sites share one implementation.
    static func debugReport(activeController: MainWindowController?) -> String {
        DebugInfoWindowController.debugReport(activeController: activeController)
    }
    static func debugInfoReport(activeController: MainWindowController?) -> String {
        DebugInfoWindowController.debugReport(activeController: activeController)
    }

    static func commandLineArgumentsText() -> String {
        DebugInfoWindowController.commandLineArgumentsText()
    }
    static func commandLineArguments() -> String {
        DebugInfoWindowController.commandLineArgumentsText()
    }

    @objc func setEOLLF() { activeController?.setEOL("LF") }
    @objc func setEOLCRLF() { activeController?.setEOL("CRLF") }
    @objc func setEOLCR() { activeController?.setEOL("CR") }

    @objc private func sortLinesAscending() { activeController?.sortLinesAscending() }
    @objc private func sortLinesDescending() { activeController?.sortLinesDescending() }
    @objc private func removeDuplicateLines() { activeController?.removeDuplicateLines() }
    @objc private func removeBlankLines() { activeController?.removeBlankLines() }

    // MARK: - Keybindings

    /// Rebuilding the entire menu is the single path that applies persisted
    /// overrides to both the Text menu and the Keybindings submenu.
    @objc private func keybindingsDidChange(_ notification: Notification) {
        NSApplication.shared.mainMenu = buildMainMenu()
    }

    /// Define Your Language edits change the Language menu's UDL entries, so
    /// the menu is rebuilt from the store rather than patched in place.
    @objc private func udlListDidChange(_ notification: Notification) {
        NSApplication.shared.mainMenu = buildMainMenu()
    }

    @objc func editKeybinding(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String,
              let command = CommandRegistry.default.command(for: identifier) else {
            return
        }

        let current = KeybindingStore.resolvedBinding(for: identifier)
        guard let captured = KeybindingCapture.run(commandTitle: command.title, current: current) else {
            return
        }

        let binding = EditorCommandBinding(identifier: identifier,
                                           keyEquivalent: captured.keyEquivalent,
                                           modifierMask: captured.modifierMask)
        do {
            try KeybindingStore.setOverride(binding)
        } catch {
            showKeybindingError(error)
        }
    }

    @objc func resetKeybindings() {
        do {
            try KeybindingStore.resetToDefaults()
        } catch {
            showKeybindingError(error)
        }
    }

    private func showKeybindingError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could Not Save Shortcut"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: - Find in Files

    private var findInFilesController: FindInFilesWindowController?
    /// Test-visible so app tests can drive the dialog's OK path through the
    /// same instance the menu action creates.
    var goToLineController: GoToLineWindowController?
    var findCharactersInRangeController: FindCharactersInRangeWindowController?
    /// The last editor window to gain key status. The range dialog becomes key
    /// itself, so `NSApp.keyWindow` cannot identify the window the user was
    /// working in when Apply runs.
    private weak var lastRangeDialogController: MainWindowController?
    private var rangeDialogKeyObserver: NSObjectProtocol?

    /// Resolves the range dialog's target when Apply runs, not when the dialog
    /// was opened: the key window first, then the most recent editor window,
    /// then the documented primary/active fallback.
    private func rangeDialogTargetController() -> MainWindowController? {
        if let controller = NSApp.keyWindow?.contentViewController as? MainWindowController {
            return controller
        }
        return lastRangeDialogController ?? activeController
    }

    /// Search > Find Characters in Range… (N++ parity). Selects every char
    /// whose code point falls in the typed range, via the editor's standard
    /// multi-caret state.
    @objc func findCharactersInRange(_ sender: Any?) {
        guard let controller = activeController,
              controller.tabStore.selectedDocument != nil,
              controller.editorTextView != nil else { return }

        if rangeDialogKeyObserver == nil {
            rangeDialogKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
            ) { [weak self] notification in
                guard let window = notification.object as? NSWindow,
                      let controller = window.contentViewController as? MainWindowController
                else { return }
                self?.lastRangeDialogController = controller
            }
        }
        // Seed with the window the dialog is opening over; later key-window
        // changes update it, so Apply follows the user's current window.
        lastRangeDialogController = controller

        let dialog = findCharactersInRangeController ?? {
            let made = FindCharactersInRangeWindowController()
            // The dialog is reused across windows. Resolve both the buffer and
            // the receiving editor at Apply time, so a dialog opened from one
            // window never applies to that window after another gains focus.
            made.textProvider = { [weak self] in
                self?.rangeDialogTargetController()?.editorTextView?.string ?? ""
            }
            made.onApply = { [weak self] ranges in
                guard let self, let controller = self.rangeDialogTargetController(),
                      !ranges.isEmpty else { return }
                controller.editorContainer?.setMultiCaretState(MultiCaretState(carets: ranges),
                                                                scrollPrimary: true)
            }
            findCharactersInRangeController = made
            return made
        }()
        dialog.showWindow(nil)
        dialog.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func findInFiles() {
        if findInFilesController == nil {
            let controller = FindInFilesWindowController()
            controller.onOpenMatch = { [weak self] url, range in
                self?.activeController?.openFileAt(url: url, revealing: range)
            }
            findInFilesController = controller
        }
        findInFilesController?.showWindow(nil)
        findInFilesController?.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Go to Line

    /// Search > Go to.... Opens (or reuses) the small line-number dialog for
    /// the focused document, seeded with the caret's current line and column.
    /// The dialog only collects the number; `revealLine` performs the jump.
    @objc func goToLine(_ sender: Any?) {
        guard let controller = activeController,
              let document = controller.tabStore.selectedDocument,
              let editor = controller.editorTextView else { return }

        let dialog = goToLineController ?? {
            let made = GoToLineWindowController()
            made.onGoToLine = { [weak self] line in self?.revealLine(line) }
            goToLineController = made
            return made
        }()
        dialog.show(for: document, at: editor.selectedRange.location)
    }

    /// Moves the focused editor's caret to the start of 1-based `line` and
    /// scrolls it into view. Shared by the Go to Line dialog's OK path and
    /// exposed for app tests. Mirrors `openFileAt(url:revealing:)`'s selection
    /// seam so the caret/status-bar sync chain sees the same change.
    func revealLine(_ line: Int) {
        guard let controller = activeController,
              let document = controller.tabStore.selectedDocument,
              let editor = controller.editorTextView else { return }
        let range = GoToLineWindowController.lineStartRange(forLine: line, in: document.text)
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        controller.view.window?.makeFirstResponder(editor)
    }
    
    @objc func setLanguage(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String {
            activeController?.setLanguage(named: name)
            return
        }
        let langs = Language.allCases
        guard sender.tag >= 0, sender.tag < langs.count else { return }
        activeController?.setLanguage(langs[sender.tag])
    }
    
    // MARK: - Open Recent
    
    @objc private func openRecentFile(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        activeController?.openFile(atPath: path)
    }

    /// Reopen the newest recent entry that is not currently open.
    @objc func restoreRecentClosedFile() {
        guard let controller = activeController else { return }
        let openPaths = Set(controller.tabStore.documents.compactMap { $0.filePath?.path })
        guard let url = recentFilesManager.mostRecentClosedFile(openPaths: openPaths) else { return }
        controller.openFile(atPath: url.path)
    }

    /// Reopen every recent file. The controller's dedupe-on-reopen behavior
    /// focuses an already-open tab instead of opening a second one.
    @objc func openAllRecentFiles() {
        guard let controller = activeController else { return }
        for path in recentFilesManager.recents {
            controller.openFile(atPath: path)
        }
    }

    /// Clear the list and rebuild the submenu in place. The submenu is on
    /// screen while this runs, so menuNeedsUpdate will not fire again for it.
    @objc func emptyRecentFilesList() {
        recentFilesManager.removeAll()
        if let openRecentMenu {
            menuNeedsUpdate(openRecentMenu)
        }
    }

    // MARK: - External open (Finder, `open`, drag onto dock icon)

    /// Files handed to us by Launch Services. Without this the bundle has no
    /// open handler, so `open -a Hexpad file.txt` fails with "cannot open
    /// files in the ... format" before our code ever runs.
    func application(_ application: NSApplication, open urls: [URL]) {
        openExternalFiles(urls)
    }

    /// Legacy single-file entry point. AppKit delivers files passed on the
    /// command line (including Launch Services cold launches) through this
    /// selector, sometimes before `applicationDidFinishLaunching` has built the
    /// launch window. Keep it distinct from `application(_:open urls:)`: AppKit
    /// may call both for one open, and the controller deduplicates reopens.
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        openExternalFiles([URL(fileURLWithPath: filename)])
        return true
    }

    /// The one path for files arriving from outside the app: Launch Services
    /// (Finder double-click, Open With, `open -a`) and the Services handler
    /// below both land here, then hand every path to the controller's standard
    /// `openFile(atPath:)` (dedupe, encoding detection, recents, tab creation).
    /// Adding a second door must never mean a second document-open mechanism.
    private func openExternalFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !didFinishLaunching {
            pendingExternalURLs.append(contentsOf: urls)
            return
        }
        // Ensure at least one window exists so a cold `open -a Hexpad x.py`
        // lands the file in a real editor rather than nowhere (app can launch
        // without windows when launched directly with files and no session).
        if windowController == nil {
            if extraWindowControllers.isEmpty {
                let window = MainWindow()
                mainWindow = window
                let controller = MainWindowController(window: window)
                window.contentViewController = controller
                window.delegate = self
                controller.recentFilesManager = recentFilesManager
                controller.applyPreferences()
                window.makeKeyAndOrderFront(nil)
                windowController = controller
            } else {
                // The primary closed while extras remain. Open into a window
                // that skips its own snapshots, so a revived primary cannot
                // overwrite the merged session with only its own tabs.
                newWindow()
            }
        }
        for url in urls {
            activeController?.openFile(atPath: url.path)
        }
        // The file tabs were added to the launch window; make sure that window
        // is frontmost so the opened document is what the user sees.
        activeController?.view.window?.makeKeyAndOrderFront(nil)
    }

    /// Replays files that arrived before `applicationDidFinishLaunching`.
    private func drainPendingExternalURLs() {
        let urls = pendingExternalURLs
        pendingExternalURLs.removeAll()
        openExternalFiles(urls)
    }

    /// Opens the files named on the command line in the launch window,
    /// through the standard `openFile(atPath:)` path (dedupe, encoding
    /// detection, recents). After each file opens, `-ro` is applied to its
    /// document and `-l`/`-c` move the caret, clamped to the document.
    private func openCommandLineFiles() {
        let options = Self.launchOptions
        guard !options.files.isEmpty, let controller = windowController else { return }
        for path in options.files {
            controller.openFile(atPath: path)
            guard let document = Self.commandLineDocument(in: controller, forPath: path) else { continue }
            if options.readOnly {
                document.setReadOnly(true)
            }
            if let line = options.line {
                revealCommandLinePosition(line: line, column: options.column,
                                           in: controller, document: document)
            }
        }
    }

    /// The open tab for a command-line path, matched on the standardized
    /// file URL so relative spellings resolve the way `openFile(atPath:)`
    /// resolved them. Searches both split groups, like the controller's
    /// own dedupe.
    private static func commandLineDocument(in controller: MainWindowController,
                                            forPath path: String) -> DocumentModel? {
        let documents = controller.allPanes.flatMap { $0.tabStore.documents }
        let requested = URL(fileURLWithPath: path).standardizedFileURL.path
        if let match = documents.first(where: { $0.filePath?.standardizedFileURL.path == requested }) {
            return match
        }
        // A relative path the URL layer did not absolutize: retry against
        // the process working directory before giving up.
        let expanded: String
        if path.hasPrefix("/") {
            expanded = path
        } else {
            expanded = (FileManager.default.currentDirectoryPath as NSString)
                .appendingPathComponent(path)
        }
        let expandedPath = URL(fileURLWithPath: expanded).standardizedFileURL.path
        return documents.first(where: { $0.filePath?.standardizedFileURL.path == expandedPath })
    }

    /// Moves the caret to the 1-based `line`/`column` in `document` and
    /// scrolls it into view, clamped to the document. Mirrors `revealLine`:
    /// the line clamps to the last line, the column to that line's length.
    /// Only runs when `document` is the controller's selected tab, since
    /// that is the buffer the editor is bound to.
    private func revealCommandLinePosition(line: Int, column: Int?,
                                           in controller: MainWindowController,
                                           document: DocumentModel) {
        guard controller.tabStore.selectedDocument === document,
              let editor = controller.editorTextView else { return }
        let text = editor.string
        let index = LineIndex(text)
        let clampedLine = min(max(line, 1), max(index.count, 1))
        let lineStart = GoToLineWindowController.lineStartRange(forLine: clampedLine, in: text).location
        // The line's own length excludes its trailing LF: the next line
        // starts one past it, and the last line runs to the end of the text.
        let lineEnd: Int
        if clampedLine < index.lineStarts.count {
            lineEnd = max(lineStart, index.lineStarts[clampedLine] - 1)
        } else {
            lineEnd = index.textLength
        }
        let columnOffset = max((column ?? 1) - 1, 0)
        let location = min(lineStart + columnOffset, lineEnd)
        let range = NSRange(location: location, length: 0)
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        controller.view.window?.makeFirstResponder(editor)
    }

    // MARK: - Services (Finder → Services → Open in Hexpad)

    /// NSServices provider entry point. The Info.plist entry generated from
    /// project.yml names `openInHexpad` in NSMessage, so AppKit calls this
    /// selector with the selected files on the pasteboard. The files take the
    /// same `openExternalFiles` path as Launch Services opens.
    @objc func openInHexpad(_ pasteboard: NSPasteboard,
                            userData: String,
                            error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let urls = Self.fileURLs(fromServicePasteboard: pasteboard)
        guard !urls.isEmpty else {
            error?.pointee = "No files to open." as NSString
            return
        }
        // A Services request can arrive while another app is frontmost; bring
        // the window that receives the new tabs forward.
        NSApp.activate(ignoringOtherApps: true)
        openExternalFiles(urls)
    }

    /// File URLs carried by a Services request. NSSendFileTypes normally
    /// delivers file URLs, but older senders put only the legacy
    /// NSFilenamesPboardType path list on the board.
    static func fileURLs(fromServicePasteboard pasteboard: NSPasteboard) -> [URL] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [NSURL],
           !urls.isEmpty {
            return urls.map { $0 as URL }
        }
        let legacyType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths = pasteboard.propertyList(forType: legacyType) as? [String] {
            return paths.map { URL(fileURLWithPath: $0) }
        }
        return []
    }
}

// MARK: - NSWindowDelegate

extension HexpadAppDelegate: NSWindowDelegate {
    /// Identifies the controller that owns `window`, if any.
    private func controller(for window: NSWindow) -> MainWindowController? {
        if window === mainWindow { return windowController }
        return extraWindowControllers.first { $0.mainWindow === window }
               ?? extraWindowControllers.first { $0.view.window === window }
    }

    /// Per-document Save / Don't Save / Cancel flow, matching the tab-close
    /// alert. Returns false when the user cancels or a write fails, aborting
    /// the close. Shared by an extra window's close and the primary's close
    /// while other windows remain: both strand their buffers if the close goes
    /// through unguarded.
    private func confirmClose(of controller: MainWindowController) -> Bool {
        let dirtyDocs = controller.allPanes.flatMap { $0.tabStore.documents }
            .filter { $0.unsavedChanges }
        for doc in dirtyDocs {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            let response = alert.runModal()
            guard Self.windowShouldCloseResolution(dirtyCount: 1,
                                                   response: response,
                                                   saveSucceeded: true) else {
                return false
            }
            switch response {
            case .alertFirstButtonReturn: // Save
                if doc.isUntitled {
                    let panel = NSSavePanel()
                    panel.title = "Save As"
                    panel.nameFieldStringValue = doc.name
                    guard panel.runModal() == .OK, let url = panel.url else { return false }
                    guard controller.saveDocument(doc, to: url) else { return false }
                } else {
                    guard controller.saveDocument(doc) else { return false }
                }
            case .alertSecondButtonReturn: // Don't Save
                break
            case .alertThirdButtonReturn: // Cancel
                return false
            default:
                return false
            }
        }
        return true
    }

    /// Closing a window with dirty documents prompts per document
    /// (Save / Don't Save / Cancel), matching the tab-close alert. Cancel
    /// aborts the close; Don't Save proceeds without writing to disk (the
    /// session still preserves the buffer). Save writes through before the
    /// close. windowWillClose then snapshots the merged session.
    ///
    /// The primary window runs the same flow whenever extra windows remain:
    /// the app keeps running, so nothing else would prompt or persist its
    /// buffers. When it is the last window, the termination path already
    /// prompts across every window; return true there to avoid a double prompt.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isClosingAdditionalWindowsForTest { return true }
        guard let controller = controller(for: sender) else { return true }
        if sender === mainWindow && extraWindowControllers.isEmpty { return true }
        return confirmClose(of: controller)
    }

    /// Closing any window persists the whole app's tabs before the window leaves
    /// the controller registry, so a second window's buffers are restored on the
    /// next launch instead of being dropped. Releases the controller's strong
    /// window reference so a closed additional window can deallocate (the window
    /// retains its content view controller, which would otherwise be a cycle).
    ///
    /// The primary is dropped the same way when extra windows remain, so menu
    /// validation cannot target its closed documents. As the last window it
    /// keeps its registry entry: applicationShouldTerminate still needs the
    /// controller to prompt before the app exits.
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let isPrimary = window === mainWindow
        let extraIndex = extraWindowControllers.firstIndex { $0.view.window === window }
        guard isPrimary || extraIndex != nil else { return }

        saveMergedSession()

        if let extraIndex {
            let closing = extraWindowControllers.remove(at: extraIndex)
            closing.releaseWindowReference()
        } else if !extraWindowControllers.isEmpty {
            let closing = windowController
            windowController = nil
            mainWindow = nil
            closing?.releaseWindowReference()
        }
    }
}

// MARK: - NSMenuDelegate (Open Recent)

extension HexpadAppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === playMacroMenu {
            populateMacroList(menu, action: #selector(MainWindowController.playSavedMacro(_:)))
            return
        }
        if menu === deleteMacroMenu {
            populateMacroList(menu, action: #selector(MainWindowController.deleteMacro(_:)))
            return
        }
        if menu.title == HexpadAppDelegate.changeHistoryTitle {
            Self.populateChangeHistoryMenu(menu, controller: activeController)
            return
        }
        guard menu === openRecentMenu else { return }
        menu.removeAllItems()
        
        if recentFilesManager.recents.isEmpty {
            let emptyItem = NSMenuItem(title: "No Recent Files", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
            for item in makeRecentFileCommandItems() {
                menu.addItem(item)
            }
            return
        }
        
        for path in recentFilesManager.recents {
            let filename = (path as NSString).lastPathComponent
            let item = NSMenuItem(title: filename, action: #selector(openRecentFile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = path
            // Grey out files that no longer exist on disk
            if !FileManager.default.fileExists(atPath: path) {
                item.isEnabled = false
            }
            menu.addItem(item)
        }
        for item in makeRecentFileCommandItems() {
            menu.addItem(item)
        }
    }
}

// MARK: - NSMenuItemValidation

extension HexpadAppDelegate: NSMenuItemValidation {
    /// Maps the Close Multiple Documents actions to the scope they operate on.
    private func closeScope(for action: Selector?) -> TabCloseScope? {
        if action == #selector(HexpadAppDelegate.closeAllButActiveDocument) { return .allButActive }
        if action == #selector(HexpadAppDelegate.closeAllButPinnedDocuments) { return .allButPinned }
        if action == #selector(HexpadAppDelegate.closeAllDocumentsToLeft) { return .toLeftOfActive }
        if action == #selector(HexpadAppDelegate.closeAllDocumentsToRight) { return .toRightOfActive }
        if action == #selector(HexpadAppDelegate.closeAllUnchangedDocuments) { return .unchanged }
        return nil
    }

    /// Document Map and the four Show Symbol toggles are delegate-owned and
    /// carry checkmarks mirroring the controller's live global preferences.
    /// Every other delegate item remains enabled, as it was before this
    /// conformance.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(HexpadAppDelegate.goToLine(_:)) {
            // Needs a focused buffer to jump in; the action also no-ops safely.
            return activeController?.tabStore.selectedDocument != nil
        }
        if menuItem.action == #selector(HexpadAppDelegate.toggleReadOnly)
            || menuItem.action == #selector(HexpadAppDelegate.toggleReadOnlyForAll) {
            // Checkmark follows the focused document; both items need a tab.
            updateReadOnlyCheckmarks()
            return activeController?.tabStore.selectedDocument != nil
        }
        if let scope = closeScope(for: menuItem.action) {
            return activeController?.canCloseMultipleDocuments(scope) ?? false
        }
        if menuItem.action == #selector(HexpadAppDelegate.openHelpLink(_:)) {
            return menuItem.representedObject is URL
        }
        if menuItem.action == #selector(HexpadAppDelegate.toggleDocumentMap) {
            menuItem.state = (activeController?.preferences.minimapVisible ?? false) ? .on : .off
        }
        if let state = Self.showSymbolCheckmark(
            for: menuItem.action,
            preferences: activeController?.preferences ?? .defaults) {
            menuItem.state = state
        }
        if menuItem.action == #selector(HexpadAppDelegate.copyPathToClipboard(_:)),
           let variant = CopyPathVariant(rawValue: menuItem.tag) {
            // Current variants need a file-backed focused tab; All variants
            // stay enabled (they may still find files in the other split group).
            if variant.isCurrent {
                return activeController?.tabStore.selectedDocument?.filePath != nil
            }
        }
        if menuItem.action == #selector(HexpadAppDelegate.moveToTrash(_:)) {
            // N++ grays out Move to Recycle Bin for untitled documents: there
            // is no backing file to move to the Trash.
            return activeController?.tabStore.selectedDocument?.filePath != nil
        }
        if menuItem.action == #selector(HexpadAppDelegate.viewCurrentFileInBrowser(_:)) {
            // Untitled buffers have no file to hand to the browser.
            return activeController?.tabStore.selectedDocument?.filePath != nil
        }
        if menuItem.action == #selector(HexpadAppDelegate.openContainingFolderInFinder(_:))
            || menuItem.action == #selector(HexpadAppDelegate.openContainingFolderInTerminal(_:)) {
            // Untitled buffers have no folder to reveal or cd into.
            return selectedFileURL() != nil
        }
        if menuItem.action == #selector(HexpadAppDelegate.openInDefaultViewer(_:)) {
            guard let url = selectedFileURL() else { return false }
            return Self.canOpenInDefaultViewer(
                fileURL: url,
                // Synchronous Launch Services lookup: returns nil when no app
                // (or no file) is found, in which case the item stays enabled.
                defaultApplication: NSWorkspace.shared.urlForApplication(toOpen: url),
                selfApplication: Bundle.main.bundleURL)
        }
        if menuItem.action == #selector(HexpadAppDelegate.printNow(_:)) {
            // Same requirement as File > Print…: a focused document to print.
            return activeController?.canPrintDocument() ?? false
        }
        if menuItem.action == #selector(HexpadAppDelegate.saveACopyAs(_:))
            || menuItem.action == #selector(HexpadAppDelegate.renameFile(_:)) {
            // Both commands operate on the focused buffer; untitled documents
            // are allowed (Rename… falls back to Save As for them).
            return activeController?.tabStore.selectedDocument != nil
        }
        if menuItem.action == #selector(HexpadAppDelegate.saveSessionAs(_:)) {
            // Saving an empty workspace would produce a session with no tabs.
            return (activeController?.tabStore.count ?? 0) > 0
        }
        if menuItem.action == #selector(HexpadAppDelegate.loadSession(_:)) {
            // Load replaces the workspace, so it is meaningful even when the
            // current window has no tabs.
            return true
        }
        if menuItem.action == #selector(HexpadAppDelegate.performDateInsertCommand(_:)) {
            // The date inserts need an editor to land in, exactly like the
            // controller-owned Tools items.
            return activeController?.tabStore.selectedDocument != nil
        }
        if menuItem.action == #selector(HexpadAppDelegate.restoreRecentClosedFile)
            || menuItem.action == #selector(HexpadAppDelegate.openAllRecentFiles)
            || menuItem.action == #selector(HexpadAppDelegate.emptyRecentFilesList) {
            return !recentFilesManager.recents.isEmpty
        }
        return true
    }
}
