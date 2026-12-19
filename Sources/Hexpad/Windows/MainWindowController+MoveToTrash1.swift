import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func trashSelectedDocument() {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }

        let resolution: TrashPromptResolution
        if doc.unsavedChanges {
            // Same three choices, in the same order, as the Close Tab prompt.
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: resolution = .save
            case .alertSecondButtonReturn: resolution = .discard
            default: resolution = .cancel
            }
        } else {
            resolution = .discard
        }

        trashDocument(doc, resolution: resolution)
    }
    @discardableResult
    func trashDocument(_ doc: DocumentModel, resolution: TrashPromptResolution) -> Bool {
        // Validation disables the item for untitled buffers; guard anyway so a
        // direct call can never invent a path or close the wrong tab.
        guard let oldURL = doc.filePath else { return false }

        if doc.unsavedChanges {
            switch resolution {
            case .cancel:
                return false
            case .discard:
                break
            case .save:
                // Save first, and only trash if that write succeeded. Trashing
                // a file whose unsaved edits were never written would lose them.
                guard saveDocument(doc) else { return false }
            }
        }

        do {
            try FileManager.default.trashItem(at: oldURL, resultingItemURL: nil)
        } catch {
            showError("Failed to move file to Trash: \(error.localizedDescription)")
            return false
        }

        // The document is clean (saved or deliberately discarded) and the file
        // is gone, so close through the exact internal path Close Tab uses.
        // No prompt here: re-running it would ask about a file we just trashed.
        if let index = tabStore.documents.firstIndex(where: { $0 === doc }) {
            closeTabAtIndex(index)
        }
        return true
    }
    func closeSelectedTab() {
        guard tabStore.count > 0 else { return }
        // Capture the document, not `tabStore.selectedIndex`: the prompt below
        // runs as a sheet and the strip can change while it is up. Closing by
        // identity lands on this document wherever it is now (or nowhere, if it
        // was already closed) instead of on whatever is selected when the sheet
        // dismisses.
        guard let doc = tabStore.selectedDocument else { return }

        if doc.unsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
                DispatchQueue.main.async {
                    switch response {
                    case .alertFirstButtonReturn: // Save
                        // Untitled docs need a save panel; doc.save() throws
                        // noFilePath for them. Only close once the save succeeded
                        // (or the user actually picked a destination).
                        if doc.isUntitled {
                            self.saveAsAndClose(doc)
                        } else {
                            // A failed write (or a cancelled/reload external-
                            // change prompt) must leave the tab open, exactly
                            // like the bulk-close sweep.
                            guard self.saveDocument(doc) else { return }
                            self.closeDocument(doc)
                        }
                    case .alertSecondButtonReturn: // Don't Save
                        self.closeDocument(doc)
                    case .alertThirdButtonReturn: // Cancel
                        break
                    default:
                        break
                    }
                }
            }
        } else {
            closeDocument(doc)
        }
    }
    @discardableResult
    func saveAsAndClose(_ doc: DocumentModel) -> Bool {
        let panel = NSSavePanel()
        panel.title = "Save As"
        panel.nameFieldStringValue = doc.name

        guard panel.runModal() == .OK, let url = panel.url else { return false }
        backupBeforeSaveIfEnabled(fileURL: url)
        do {
            let oldPath = doc.filePath?.path
            try doc.saveAs(to: url)
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
            // Close the document we just saved, not whatever tab happens to
            // be selected now (the save panel can change focus/selection).
            if let index = tabStore.documents.firstIndex(where: { $0 === doc }) {
                closeTabAtIndex(index)
            }
            return true
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
            return false
        }
    }
    @discardableResult
    func saveDocument(_ doc: DocumentModel) -> Bool {
        guard applyExternalChange(externalChangeResolution(for: doc), to: doc) else {
            return false
        }
        backupBeforeSaveIfEnabled(fileURL: doc.filePath)
        do {
            try doc.save()
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            doc.setModified(false)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
            return true
        } catch {
            // No modal for write failures: this runs in Close All sweeps and
            // headless tests, where a modal NSAlert blocks the main thread.
            // Returning false makes closeDocumentsInOrder abort the sweep
            // (data preserved).
            return false
        }
    }
    func closeTabAtIndex(_ index: Int) {
        guard tabStore.count > 0 else { return }
        let closed = (index >= 0 && index < tabStore.count) ? tabStore.documents[index] : nil
        tabStore.removeDocument(at: index)
        refreshTabBar()
        updateEditor()
        updateStatusBar()
        postTabSelectionDidChange()

        // Forget per-document caches (fold/bookmark models, theme tags, watcher
        // baselines) once the document is no longer open anywhere, so a long
        // session cannot retain every closed tab's state.
        if let closed,
           !allPanes.contains(where: { $0.tabStore.documents.contains { $0 === closed } }) {
            allPanes.forEach { $0.editor.forgetDocumentState(for: closed.id) }
            docThemeNames.removeValue(forKey: closed.id)
            seenModDates.removeValue(forKey: closed.id)
        }

        // Change histories and tail-monitoring flags are keyed by document id,
        // not by tab object, so they get their own "last one out" check. The
        // same document can be open in both split groups under one id; only
        // clear these once no group holds that id.
        if let closed {
            pruneIDKeyedCaches(for: closed)
        }

        // Refill only when the whole window is empty: closing one group's last
        // tab while the other group still has documents leaves that group empty
        // instead of spawning a tab the user did not ask for.
        if tabStore.count == 0 && allPanes.allSatisfy({ $0.tabStore.isEmpty }) {
            focusedGroup = .primary
            addNewTab()
        }
    }
    func pruneIDKeyedCaches(for doc: DocumentModel) {
        guard !allPanes.contains(where: { $0.tabStore.documents.contains { $0.id == doc.id } })
        else { return }
        changeHistories.removeValue(forKey: doc.id)
        BackupManager.removePeriodicSnapshot(documentID: doc.id)
        let wasTailMonitored = fileMonitoringIDs.remove(doc.id) != nil
        if wasTailMonitored, watchTimer != nil, fileMonitoringIDs.isEmpty {
            // Back to the ordinary poll cadence once the last tailed tab closes.
            startFileWatching()
        }
    }
    func closeDocument(_ doc: DocumentModel) {
        guard let pane = allPanes.first(where: { $0.tabStore.documents.contains { $0 === doc } }),
              let index = pane.tabStore.documents.firstIndex(where: { $0 === doc }) else { return }
        focusGroup(pane.group)
        closeTabAtIndex(index)
    }
    func closeAllTabs() {
        // "All tabs" is window-scoped: close both split groups. Each group is
        // walked back-to-front so removing a higher index never shifts a lower
        // one into an already-processed slot.
        var queue: [(pane: TabGroupPane, doc: DocumentModel)] = []
        for pane in allPanes {
            queue.append(contentsOf: pane.tabStore.documents.reversed().map { (pane, $0) })
        }
        guard !queue.isEmpty else {
            addNewTab()
            return
        }
        closeDocumentsInOrder(queue)
    }
    func closeMultipleDocuments(_ scope: TabCloseScope) {
        let targets = tabStore.documents(matching: scope)
        guard !targets.isEmpty else { return }
        let pane = activePane
        closeDocumentsInOrder(targets.map { (pane, $0) })
    }
    func canCloseMultipleDocuments(_ scope: TabCloseScope) -> Bool {
        switch scope {
        case .unchanged:
            return tabStore.documents.contains { !$0.unsavedChanges }
        case .allButActive, .allButPinned, .toLeftOfActive, .toRightOfActive:
            return tabStore.count > 1
        }
    }
    func closeDocumentsInOrder(_ queue: [(pane: TabGroupPane, doc: DocumentModel)]) {
        var index = 0
        var shouldContinueClosing = true

        func closeNextTab() {
            guard shouldContinueClosing, index < queue.count else { return }
            let (pane, doc) = queue[index]
            // The document may already be gone (closed while a sheet ran).
            guard pane.tabStore.documents.contains(where: { $0 === doc }) else {
                index += 1
                closeNextTab()
                return
            }

            if doc.unsavedChanges {
                let alert = NSAlert()
                alert.messageText = "Save changes to \(doc.name)?"
                alert.informativeText = "You have unsaved changes to this document."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Save")
                alert.addButton(withTitle: "Don't Save")
                alert.addButton(withTitle: "Cancel")

                alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
                    DispatchQueue.main.async {
                        switch response {
                        case .alertFirstButtonReturn: // Save
                            // Untitled docs need a save panel; doc.save() throws
                            // noFilePath for them. Only close once the save succeeded
                            // (or the user actually picked a destination). A
                            // cancelled panel must stop the whole sweep.
                            if doc.isUntitled {
                                self.focusGroup(pane.group)
                                guard self.saveAsAndClose(doc) else {
                                    shouldContinueClosing = false
                                    return
                                }
                            } else {
                                guard self.saveDocument(doc) else {
                                    shouldContinueClosing = false
                                    return
                                }
                                self.closeDocument(doc)
                            }
                            index += 1
                            closeNextTab()
                        case .alertSecondButtonReturn: // Don't Save
                            self.closeDocument(doc)
                            index += 1
                            closeNextTab()
                        case .alertThirdButtonReturn: // Cancel
                            shouldContinueClosing = false
                        default:
                            shouldContinueClosing = false
                        }
                    }
                }
            } else {
                closeDocument(doc)
                index += 1
                closeNextTab()
            }
        }

        closeNextTab()
    }
    func selectTab(at index: Int) {
        guard index >= 0, index < tabStore.count else { return }
        guard index != tabStore.selectedIndex else { return }
        tabStore.selectDocument(at: index)
        refreshTabBar()
        noteTabActivated()
        updateEditor()
        updateStatusBar()
        // Every tab-switch path shares this notice (FindBar and the tab bars
        // observe it). Posting only from the tab-bar click path left the find
        // bar's counts and highlights on the previous document after
        // Cmd+Shift+] / Cmd+1-9 / the document switcher / Open.
        postTabSelectionDidChange()
    }
    func postTabSelectionDidChange() {
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"),
                                        object: nil)
    }
    func selectNextTab() {
        guard tabStore.count > 1 else { return }
        if preferences.mruTabSwitching,
           let current = tabStore.selectedDocument,
           let target = mruOrder.next(after: current.id),
           let index = tabStore.documents.firstIndex(where: { $0.id == target }) {
            selectTab(at: index)
            return
        }
        selectTab(at: (tabStore.selectedIndex + 1) % tabStore.count)
    }
    func selectPreviousTab() {
        guard tabStore.count > 1 else { return }
        if preferences.mruTabSwitching,
           let current = tabStore.selectedDocument,
           let target = mruOrder.previous(after: current.id),
           let index = tabStore.documents.firstIndex(where: { $0.id == target }) {
            selectTab(at: index)
            return
        }
        selectTab(at: (tabStore.selectedIndex - 1 + tabStore.count) % tabStore.count)
    }
    func selectNthTab(_ index: Int) {
        guard index >= 0, index < tabStore.count else { return }
        selectTab(at: index)
        view.window?.makeFirstResponder(editorContainer?.textView)
    }
}
