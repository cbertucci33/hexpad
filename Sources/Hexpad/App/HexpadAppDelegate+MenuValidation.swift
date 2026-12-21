import AppKit
import HexpadKit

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
        if menu.title == "Language" {
            updateLanguageMenuCurrent(menu)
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

    /// Marks the current document's language with a leading dot, N++-style:
    /// the matching Language / UDL item shows as "• Name". Titles are
    /// recomputed from their base every time the menu opens.
    private func updateLanguageMenuCurrent(_ menu: NSMenu) {
        let current = activeController?.tabStore.selectedDocument?.language
        for item in menu.items where item.action == #selector(setLanguage(_:)) {
            guard let base = languageMenuBaseTitle(for: item) else { continue }
            item.title = base == current ? "• " + base : base
        }
    }

    private func languageMenuBaseTitle(for item: NSMenuItem) -> String? {
        if let name = item.representedObject as? String { return name }
        let cases = Language.allCases
        guard item.tag >= 0, item.tag < cases.count else { return nil }
        return cases[item.tag].rawValue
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
        if let decision = validateGoToLineItem(menuItem) { return decision }
        if let decision = validateReadOnlyItem(menuItem) { return decision }
        if let decision = validateCloseScopeItem(menuItem) { return decision }
        if let decision = validateHelpLinkItem(menuItem) { return decision }
        updateDocumentMapCheckmark(menuItem)
        updateShowSymbolCheckmark(menuItem)
        if let decision = validateCopyPathItem(menuItem) { return decision }
        if let decision = validateFileBackedItem(menuItem) { return decision }
        if let decision = validateDefaultViewerItem(menuItem) { return decision }
        if let decision = validateSaveAndPrintItem(menuItem) { return decision }
        if let decision = validateRecentFilesItem(menuItem) { return decision }
        return true
    }

    private func validateGoToLineItem(_ menuItem: NSMenuItem) -> Bool? {
        guard menuItem.action == #selector(HexpadAppDelegate.goToLine(_:)) else { return nil }
        // Needs a focused buffer to jump in; the action also no-ops safely.
        return activeController?.tabStore.selectedDocument != nil
    }

    private func validateReadOnlyItem(_ menuItem: NSMenuItem) -> Bool? {
        guard menuItem.action == #selector(HexpadAppDelegate.toggleReadOnly)
                || menuItem.action == #selector(HexpadAppDelegate.toggleReadOnlyForAll) else { return nil }
        // Checkmark follows the focused document; both items need a tab.
        updateReadOnlyCheckmarks()
        return activeController?.tabStore.selectedDocument != nil
    }

    private func validateCloseScopeItem(_ menuItem: NSMenuItem) -> Bool? {
        guard let scope = closeScope(for: menuItem.action) else { return nil }
        return activeController?.canCloseMultipleDocuments(scope) ?? false
    }

    private func validateHelpLinkItem(_ menuItem: NSMenuItem) -> Bool? {
        guard menuItem.action == #selector(HexpadAppDelegate.openHelpLink(_:)) else { return nil }
        return menuItem.representedObject is URL
    }

    private func updateDocumentMapCheckmark(_ menuItem: NSMenuItem) {
        guard menuItem.action == #selector(HexpadAppDelegate.toggleDocumentMap) else { return }
        menuItem.state = (activeController?.preferences.minimapVisible ?? false) ? .on : .off
    }

    private func updateShowSymbolCheckmark(_ menuItem: NSMenuItem) {
        if let state = Self.showSymbolCheckmark(
            for: menuItem.action,
            preferences: activeController?.preferences ?? .defaults) {
            menuItem.state = state
        }
    }

    private func validateCopyPathItem(_ menuItem: NSMenuItem) -> Bool? {
        guard menuItem.action == #selector(HexpadAppDelegate.copyPathToClipboard(_:)),
              let variant = CopyPathVariant(rawValue: menuItem.tag),
              variant.isCurrent else { return nil }
        // Current variants need a file-backed focused tab; All variants
        // stay enabled (they may still find files in the other split group).
        return activeController?.tabStore.selectedDocument?.filePath != nil
    }

    private func validateFileBackedItem(_ menuItem: NSMenuItem) -> Bool? {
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
        return nil
    }

    private func validateDefaultViewerItem(_ menuItem: NSMenuItem) -> Bool? {
        guard menuItem.action == #selector(HexpadAppDelegate.openInDefaultViewer(_:)) else { return nil }
        guard let url = selectedFileURL() else { return false }
        return Self.canOpenInDefaultViewer(
            fileURL: url,
            // Synchronous Launch Services lookup: returns nil when no app
            // (or no file) is found, in which case the item stays enabled.
            defaultApplication: NSWorkspace.shared.urlForApplication(toOpen: url),
            selfApplication: Bundle.main.bundleURL)
    }

    private func validateSaveAndPrintItem(_ menuItem: NSMenuItem) -> Bool? {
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
        return nil
    }

    private func validateRecentFilesItem(_ menuItem: NSMenuItem) -> Bool? {
        guard menuItem.action == #selector(HexpadAppDelegate.restoreRecentClosedFile)
                || menuItem.action == #selector(HexpadAppDelegate.openAllRecentFiles)
                || menuItem.action == #selector(HexpadAppDelegate.emptyRecentFilesList) else { return nil }
        return !recentFilesManager.recents.isEmpty
    }
}
