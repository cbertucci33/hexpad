import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func saveSessionAs() {
        let panel = NSSavePanel()
        panel.title = "Save Session"
        panel.nameFieldStringValue = "Untitled.session"
        panel.allowedFileTypes = ["session"]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveSessionFile(to: url)
    }
    func saveSessionFile(to url: URL) {
        do {
            try SessionStore.saveSnapshot(sessionSnapshot(), to: url)
        } catch {
            showError("Failed to save session: \(error.localizedDescription)")
        }
    }
    func loadSession() {
        let panel = NSOpenPanel()
        panel.title = "Load Session"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedFileTypes = ["session"]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadSession(from: url)
    }
    func loadSession(from url: URL) {
        loadSessionFile(from: url)
    }
    func loadSessionFile(from url: URL) {
        do {
            let snapshot = try SessionStore.loadSnapshot(from: url)
            applySessionSnapshot(snapshot, resolution: promptForSessionLoad())
        } catch {
            showError("Failed to load session: \(error.localizedDescription)")
        }
    }
    @discardableResult
    func loadSessionFile(from url: URL, resolution: SessionLoadResolution) -> Bool {
        do {
            return applySessionSnapshot(try SessionStore.loadSnapshot(from: url),
                                        resolution: resolution)
        } catch {
            showError("Failed to load session: \(error.localizedDescription)")
            return false
        }
    }
    func promptForSessionLoad() -> SessionLoadResolution {
        let dirty = tabStore.documents.filter { $0.unsavedChanges }
        guard !dirty.isEmpty else { return .discard }

        let alert = NSAlert()
        if dirty.count == 1 {
            alert.messageText = "Save changes to \(dirty[0].name)?"
            alert.informativeText = "Loading a session will replace this document's buffer."
        } else {
            alert.messageText = "Save changes to \(dirty.count) documents?"
            alert.informativeText = "Loading a session will replace these documents' buffers."
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }
    func saveDirtyDocumentsForSessionLoad() -> Bool {
        for doc in tabStore.documents where doc.unsavedChanges {
            if doc.filePath != nil {
                guard saveDocument(doc) else { return false }
            } else {
                let panel = NSSavePanel()
                panel.title = "Save As"
                panel.nameFieldStringValue = doc.name
                guard panel.runModal() == .OK, let url = panel.url else { return false }
                guard saveDocument(doc, to: url) else { return false }
            }
        }
        return true
    }
    @discardableResult
    func applySessionSnapshot(_ snapshot: SessionStore.Snapshot,
                              resolution: SessionLoadResolution) -> Bool {
        switch resolution {
        case .cancel:
            return false
        case .save:
            guard saveDirtyDocumentsForSessionLoad() else { return false }
        case .discard:
            break
        }

        let restored = TabStore.fromSessionData(snapshot.tabs)
        // Capture the outgoing tabs before replacing them: this load is a
        // replace, so every discarded document must release the caches its
        // close path would release.
        let outgoing = allPanes.flatMap { $0.tabStore.documents }
        tabStore.documents = restored.documents
        tabStore.selectedIndex = min(max(0, snapshot.selectedIndex),
                                     max(0, restored.documents.count - 1))
        refreshTabBar()
        // Force a rebind: restored documents are new objects even when a
        // session happens to carry the same ids as the outgoing tabs.
        updateEditor(forceRebind: true)
        // Release the per-document state closeTabAtIndex releases. A document
        // that is also open in the other group keeps its caches; everything
        // else drops its fold/bookmark/hide maps, theme tag and watcher
        // baseline here, so repeated loads cannot accumulate them and a stale
        // watcher baseline is gone before the next document consults it.
        for doc in outgoing {
            guard !allPanes.contains(where: { $0.tabStore.documents.contains { $0 === doc } })
            else { continue }
            allPanes.forEach { $0.editor.forgetDocumentState(for: doc.id) }
            docThemeNames.removeValue(forKey: doc.id)
            seenModDates.removeValue(forKey: doc.id)
        }
        outgoing.forEach { pruneIDKeyedCaches(for: $0) }
        return true
    }
}
