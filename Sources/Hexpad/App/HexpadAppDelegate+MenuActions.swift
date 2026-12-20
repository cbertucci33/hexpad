import AppKit
import HexpadKit

// MARK: - Menu Actions

extension HexpadAppDelegate {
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

    func restoreAppearance() {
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

}
