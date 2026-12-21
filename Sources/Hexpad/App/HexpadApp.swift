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

    var mainWindow: MainWindow?
    var windowController: MainWindowController?

    /// Launch-ordering guard for files handed to us by Launch Services.
    /// On a cold launch (`open -a Hexpad file.txt`, Finder Open With), AppKit
    /// can deliver `application(_:open urls:)` BEFORE `applicationDidFinishLaunching`.
    /// Opening at that moment builds a temporary window for the file, then the
    /// normal launch path creates another "Untitled" window and orders it in
    /// front, so the file window ends up buried and the user sees no file.
    /// Queue early arrivals and drain them once the real launch window exists.
    var pendingExternalURLs: [URL] = []
    var didFinishLaunching = false
    /// Set when the last window's close was already confirmed (Save / Don't
    /// Save) in windowShouldClose. applicationShouldTerminate consumes it so
    /// the app-via-last-window-closed path does not prompt a second time.
    var closeConfirmedForLastWindow = false
    /// Windows opened with File > New Window. Retained here so their editors and
    /// watchers stay alive; removed when the window closes.
    var extraWindowControllers: [MainWindowController] = []

    /// Test seam (ShortcutMapper/NewInstance tests): the extra windows opened
    /// via File > New Window, primary excluded.
    var additionalWindowControllersForTest: [MainWindowController] {
        extraWindowControllers
    }

    /// Test seam: closes every additional window (headless tests have no
    /// window-server lifecycle to lean on).
    var isClosingAdditionalWindowsForTest = false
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
    var preferencesWindowController: PreferencesWindowController?
    var shortcutMapperWindowController: ShortcutMapperWindowController?
    var styleConfiguratorWindowController: StyleConfiguratorWindowController?
    var udlDefinitionWindowController: UDLDefinitionWindowController?
    var characterPanelController: CharacterPanelWindowController?
    private(set) var updaterController: SPUStandardUpdaterController?
    /// First-launch welcome splash. Retained for the session after it is shown.
    var welcomeWindowController: WelcomeWindowController?

    /// Test seam: the splash created by the launch path, if any.
    var welcomeSplashForTest: WelcomeWindowController? { welcomeWindowController }
    let recentFilesManager = RecentFilesManager()
    var openRecentMenu: NSMenu?
    var appearanceMenu: NSMenu?
    var playMacroMenu: NSMenu?
    var deleteMacroMenu: NSMenu?
    /// Edit > Read-Only items, retained so the controller's tab-switch path can
    /// refresh their checkmarks without waiting for the menu to open again.
    var readOnlyMenuItem: NSMenuItem?
    var readOnlyAllMenuItem: NSMenuItem?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // UI-test isolation: when HEXPAD_TEST_SUPPORT_DIR is set, every
        // on-disk store writes under that directory instead of the user's
        // real Application Support. Never set in production.
        if let supportRoot = ProcessInfo.processInfo.environment["HEXPAD_TEST_SUPPORT_DIR"],
           !supportRoot.isEmpty {
            let base = URL(fileURLWithPath: supportRoot, isDirectory: true)
            SessionStore.overrideDirectory = base.appendingPathComponent("Session", isDirectory: true)
            ThemeStore.overrideDirectory = base.appendingPathComponent("Themes", isDirectory: true)
            UserDefineLangStore.overrideDirectory =
                base.appendingPathComponent("UserDefineLang", isDirectory: true)
            BackupManager.overrideDirectory = base.appendingPathComponent("Backups", isDirectory: true)
            PreferencesStore.overrideDirectory = base.appendingPathComponent("Preferences", isDirectory: true)
        }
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
        // The last window's close already ran the per-document Save / Don't
        // Save / Cancel prompt before the window closed; do not ask again.
        if closeConfirmedForLastWindow {
            closeConfirmedForLastWindow = false
            saveMergedSession()
            return .terminateNow
        }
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
                    guard controller.saveAllDocuments(quitting: true, failures: &saveAllFailures) else {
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
    func showSaveAllFailures(_ failures: [String]) {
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
    static func quitResolution(dirtyCount: Int,
                               response: NSApplication.ModalResponse,
                               saveSucceeded: Bool) -> NSApplication.TerminateReply {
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
    static func windowShouldCloseResolution(dirtyCount: Int,
                                            response: NSApplication.ModalResponse,
                                            saveSucceeded: Bool) -> Bool {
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
    var allWindowControllers: [MainWindowController] {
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

    // MARK: - Menu

    func buildMainMenu() -> NSMenu {
        let menu = NSMenu()

        let appItem = NSMenuItem()
        appItem.submenu = makeAppMenu()
        menu.addItem(appItem)

        menu.addItem(topLevelMenuItem(title: "File", submenu: makeFileMenu()))
        menu.addItem(topLevelMenuItem(title: "Edit", submenu: makeEditMenu()))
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

    // MARK: - Find in Files

    var findInFilesController: FindInFilesWindowController?
    /// Test-visible so app tests can drive the dialog's OK path through the
    /// same instance the menu action creates.
    var goToLineController: GoToLineWindowController?
    var findCharactersInRangeController: FindCharactersInRangeWindowController?
    /// The last editor window to gain key status. The range dialog becomes key
    /// itself, so `NSApp.keyWindow` cannot identify the window the user was
    /// working in when Apply runs.
    weak var lastRangeDialogController: MainWindowController?
    var rangeDialogKeyObserver: NSObjectProtocol?

}
