import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    /// The history for `document`, created on first use. Kept here rather than
    /// on `DocumentModel` so the Kit model stays a pure, app-agnostic type.

    /// Appends a save point holding the buffer text at the instant the write
    /// succeeded, then rebaselines the external-change watcher onto the file
    /// we just wrote. Every successful `save()` / `saveAs(to:)` call site below
    /// calls this; Save a Copy deliberately does not (it retargets nothing).

    /// Moves the external-change watcher's baseline to the file's current
    /// modification date. Internal so app tests can drive it directly: it is
    /// the one seam that keeps a successful write from being mistaken for
    /// another program's edit. A missing/unreadable file (or an untitled
    /// buffer) leaves the baseline untouched.

    /// The single text-mutation capture hook. Typing republishes the model's
    /// notice from `textDidChange`, and programmatic edits post it directly,
    /// so both bursts arrive here; the model's 2s window coalesces them into
    /// menu rows while the since-save log keeps every edit.

    /// Edit > Change History > "Saved on …". Reverts the focused buffer to the
    /// exact snapshot and leaves it dirty: the reverted text is an older save
    /// that was never written back to disk, so the tab must still prompt to save
    /// on Close/quit and persist its modified state in the session. Comparing
    /// against the file here is not cheaply available, so dirty is the honest
    /// signal. Notifies chrome so the tab and status bar reflect the change.
    @objc func revertToHistoryEntry(_ sender: NSMenuItem) {
        guard let doc = tabStore.selectedDocument,
              let entry = sender.representedObject as? ChangeHistoryEntry,
              entry.isSaved,
              !doc.isReadOnly,
              let snapshot = history(for: doc).snapshot(for: entry) else { return }

        isRevertingHistory = true
        defer { isRevertingHistory = false }
        // replaceAllText routes through replaceCharacters, which already marks
        // the buffer dirty. Do NOT clear it: no write happened, so the tab
        // differs from its file and Close/quit must still offer to save.
        doc.replaceAllText(with: snapshot)
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: doc)
        refreshTabBar()
        updateStatusBar()
    }
    /// File > Open Folder as Workspace…. Picks a folder and shows a flat,
    /// recursively built list of text-ish files. Double-clicking a row opens
    /// it in the focused group's editor through the normal open path.

    /// Ensures a workspace panel exists, reusing the existing one.

    /// File > Open Project Workspace…. Picks a .wkspc file and shows it in the
    /// workspace panel. Malformed XML shows an alert and leaves the current tree intact.
    @objc func openProjectWorkspace() {
        let panel = NSOpenPanel()
        panel.title = "Open Project Workspace"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedFileTypes = ["wkspc"]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let loaded = try ProjectWorkspace.load(from: url)
            let workspace = ensureWorkspacePanel()
            // Replacing the tree throws away unsaved project edits: ask first.
            guard workspace.confirmReplacingWorkspace() else { return }
            workspace.show(workspace: loaded, url: url)
            workspace.showWindow(nil)
            workspace.window?.makeKeyAndOrderFront(nil)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not open project workspace"
            alert.informativeText = "The file is not a valid .wkspc workspace.\n\n\(error.localizedDescription)"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
    /// File > Save Project Workspace…. Writes the current project workspace to a picked .wkspc.
    @objc func saveProjectWorkspace() {
        guard let panelController = workspacePanelController, panelController.hasProjectWorkspace else {
            NSSound.beep()
            return
        }
        let savePanel = NSSavePanel()
        savePanel.title = "Save Project Workspace"
        savePanel.allowedFileTypes = ["wkspc"]
        savePanel.nameFieldStringValue = panelController.suggestedWorkspaceFileName
        guard savePanel.runModal() == .OK, let url = savePanel.url else { return }
        do {
            try panelController.saveWorkspace(to: url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not save project workspace"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
    /// View > Folder as Workspace. Toggles the existing workspace panel:
    /// hides it when visible, otherwise opens the picker and shows it (the
    /// openFolderAsWorkspace path). No panel yet + cancel = no-op.
    @objc func toggleWorkspacePanel(_ sender: Any?) {
        if let panel = workspacePanelController, panel.window?.isVisible == true {
            panel.close()
            return
        }
        openFolderAsWorkspace()
    }
    /// File > Reload from Disk. Reuses the external-change reload path. A clean
    /// buffer reloads silently; a dirty one asks before discarding edits.
    /// Validation disables the item when the focused tab has no file.
    @objc func reloadActiveDocument(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }

        if doc.unsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Discard unsaved changes to \(doc.name)?"
            alert.informativeText = "The file will be reloaded from disk and your unsaved edits will be lost."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Reload")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        // The shared body surfaces a read/decode failure and leaves the buffer
        // (and its dirty flag) untouched, so a failed reload never discards the
        // edits the user just agreed to drop.
        reloadDocumentFromDisk(doc)
    }
    /// File > Print… (Cmd+P). Prints the focused group's current document
    /// using a custom paginated view so headers, footers and line numbers line
    /// up with the printed text.
    ///
    /// Notepad++ behaviour: if the editor has a non-empty selection, printing
    /// is selection-only. There is deliberately no prompt; the selection's
    /// presence is the choice.
    @objc func printDocument(_ sender: Any?) {
        printCurrentDocument(showsPrintPanel: true)
    }
    /// P16c-1: File > Print Now. Same paginated document/canvas as Print…, but
    /// the print panel is skipped so the focused document goes straight to the
    /// configured printer (Notepad++ semantics).
    @objc func printDocumentNow(_ sender: Any?) {
        printCurrentDocument(showsPrintPanel: false)
    }
    @objc func selectNextTab(_ sender: Any?) {
        selectNextTab()
    }
    @objc func selectPreviousTab(_ sender: Any?) {
        selectPreviousTab()
    }
    /// Handles the Cmd+1..9 menu items; the item tag holds the 1-based tab
    /// number so one action covers all nine shortcuts.
    @objc func selectTabByNumber(_ sender: NSMenuItem) {
        selectTab(at: sender.tag - 1)
    }
    /// Selects the tab at a zero-based index and moves first responder into the
    /// focused group's editor. Unlike ``selectTab(at:)`` this also focuses the
    /// editor when the requested tab is already selected, because the View > Tab
    /// items are also used to return to the buffer being edited.

    /// Handles View > Tab > 1st..9th Tab. The item tag holds the 1-based tab
    /// number, matching the Window menu's Tab 1..9 items. Named apart from the
    /// index-taking overload so the selector stays unambiguous.
    @objc func selectNthTabFromMenu(_ sender: NSMenuItem) {
        selectNthTab(sender.tag - 1)
    }
    @objc func selectFirstTab(_ sender: Any?) {
        selectNthTab(0)
    }
    @objc func selectLastTab(_ sender: Any?) {
        selectNthTab(tabStore.count - 1)
    }
    /// View > Tab > Move Tab to Start. Tab order is window chrome, not buffer
    /// state, so this deliberately skips the undo stack and the session's
    /// document payload; only the on-screen order changes.
    @objc func moveTabToStart(_ sender: Any?) {
        moveSelectedTab(to: 0)
    }
    /// View > Tab > Move Tab to End.
    @objc func moveTabToEnd(_ sender: Any?) {
        moveSelectedTab(to: tabStore.count - 1)
    }
    /// Reorders the focused group's tabs, keeping the moved document selected.
    /// Delegates to the bar's single reorder path (the same one drag-reorder
    /// and Option+wheel use), which follows the selected document to its new
    /// slot, reloads the bar, posts the selection notice and calls `onChange`
    /// for the editor rebind. The bar owns the `lockTabBar` guard, so a locked
    /// bar refuses this direct/keyboard invocation too.

    /// Window > Sort By. The menu item's `representedObject` is the sort key's
    /// raw value (`name|path|type|length|modified`) and its tag is 1 for
    /// ascending, 0 for descending. Reordering tabs is window chrome, so this
    /// deliberately skips the undo stack just like `moveSelectedTab`.
    @objc func sortDocumentsBy(_ sender: NSMenuItem) {
        guard let key = TabSortKey(rawValue: sender.representedObject as? String ?? "") else { return }
        tabStore.sortDocuments(by: key, ascending: sender.tag == 1)
        refreshTabBar()
        // Sorting changes every tab's index, including the selected document's,
        // so the FindBar and both tab bars need the same notice a move posts.
        postTabSelectionDidChange()
    }
    /// View > Document Switcher… (Cmd+Tab). Lists every tab in both groups.
    @objc func showDocumentSwitcher(_ sender: Any?) {
        guard canShowDocumentSwitcher(), let parent = view.window else { return }

        let switcher = docSwitcherController ?? DocSwitcherWindowController()
        docSwitcherController = switcher
        switcher.onChoose = { [weak self] item in
            self?.switchToDocument(item)
        }
        switcher.onCancel = { [weak self] in
            self?.returnFocusAfterSwitcher()
        }
        switcher.show(over: parent,
                      items: documentSwitcherItems(),
                      selectedDocumentID: activePane.tabStore.selectedDocument?.id)
    }
    /// View > Always on Top. A window-level toggle: floating above other apps
    /// when on, ordinary level when off. Per-window and not persisted, exactly
    /// like Notepad++ (each new window starts normal).
    @objc func toggleAlwaysOnTop(_ sender: Any?) {
        isAlwaysOnTop.toggle()
        windowForModes?.level = isAlwaysOnTop ? .floating : .normal
    }
    /// View > Post-It. Hides the title/toolbar/tab bar/status bar and keeps the
    /// window frame untouched, leaving only the editor. The menu bar stays (so
    /// this same item, or Escape, can leave the mode), and tab switching still
    /// works through the Window menu shortcuts.
    @objc func togglePostIt(_ sender: Any?) {
        applyChromeMode(chromeMode == .postIt ? .normal : .postIt)
    }
    /// View > Distraction Free Mode. Full screen plus hidden chrome plus wide
    /// text margins. Reuses the system full-screen transition behind the
    /// existing Window > Enter Full Screen item rather than reimplementing it.
    @objc func toggleDistractionFreeMode(_ sender: Any?) {
        applyChromeMode(chromeMode == .distractionFree ? .normal : .distractionFree)
    }
    /// View > Toggle Split View. Opens or closes the second group.
    @objc func toggleSplitView(_ sender: Any?) {
        if isSplitViewOpen {
            closeSplitView()
        } else {
            openSplitView()
        }
    }
    /// View > Synchronize Scrolling. Inert while the split is closed (the menu
    /// item is disabled); the setting itself is remembered for next launch.
    @objc func toggleSynchronizeScrolling(_ sender: Any?) {
        synchronizeScrolling.toggle()
        UserDefaults.standard.set(synchronizeScrolling, forKey: "synchronizeScrolling")
    }
    /// View > Synchronize Across Views. Toggles the per-window zoom-sync
    /// setting; the zoom commands read it on each invocation, so there is no
    /// live effect beyond future zoom calls. Inert while the split is closed
    /// (the menu item is disabled), like Synchronize Scrolling.
    @objc func toggleZoomSynchronize(_ sender: Any?) {
        synchronizeZoom.toggle()
        UserDefaults.standard.set(synchronizeZoom, forKey: "synchronizeZoom")
    }
    /// View > Move to Other View. Moves the focused group's selected tab into
    /// the other group and leaves focus there. Live caret/scroll is captured
    /// first; dirty state, undo stack and editor state travel with the
    /// DocumentModel, and the transfer reuses the drag path's store move.
    @objc func moveToOtherView(_ sender: Any?) {
        guard canMoveToOtherView(),
              let receiving = pane(for: focusedGroup == .primary ? .secondary : .primary) else { return }

        let source = activePane
        let index = source.tabStore.selectedIndex
        guard index >= 0, index < source.tabStore.count else { return }
        let doc = source.tabStore.documents[index]

        // The document stores caret/scroll/wrap/zoom; capture the live values
        // before the pane unbinds so the receiving editor restores them.
        source.editor.captureEditorState()
        source.tabBar.transferTab(at: index,
                                  doc: doc,
                                  to: receiving.tabBar,
                                  at: receiving.tabStore.count)
        focusGroup(receiving.group)
    }
    /// View/Tab-menu > Clone to Other View (N++ parity; docs review item 16).
    /// Duplicates the focused document's tab into the OTHER split group: same
    /// file and content, independent buffer state (new id, zero caret, no
    /// undo stack). Per-document state (language, line endings, BOM flag,
    /// pending save conversion, tab color, read-only, wrap, zoom, dirty)
    /// copies; live caret/scroll does not. `DocumentModel(cloneOf:)` owns the
    /// field list so cloning and its tests cannot drift apart.
    @objc func cloneDocumentToOtherView(_ sender: Any?) {
        guard canCloneToOtherView(),
              let doc = tabStore.selectedDocument,
              let receiving = pane(for: focusedGroup == .primary ? .secondary : .primary) else { return }
        let clone = DocumentModel(cloneOf: doc)
        receiving.tabStore.addDocument(clone)
        refreshTabBar()
        receiving.tabBar.reloadTabs()
        focusGroup(receiving.group)
    }
}
