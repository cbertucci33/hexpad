import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func saveACopyAs() {
        let panel = NSSavePanel()
        panel.title = "Save a Copy As"
        panel.nameFieldStringValue = tabStore.selectedDocument?.name ?? "Untitled"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveACopy(to: url)
    }
    func saveACopy(to url: URL) {
        guard let doc = tabStore.selectedDocument else { return }
        do {
            try writeDocumentBytes(of: doc, to: url)
        } catch {
            showError("Failed to save a copy: \(error.localizedDescription)")
        }
    }
    func writeDocumentBytes(of doc: DocumentModel, to url: URL) throws {
        let snapshot = DocumentModel(text: doc.text,
                                     filePath: doc.filePath,
                                     encoding: doc.encoding,
                                     eolType: doc.eolType)
        snapshot.name = doc.name
        snapshot.keepsBOM = doc.keepsBOM
        if snapshot.saveEncoding != doc.saveEncoding {
            try snapshot.convertEncoding(to: doc.saveEncoding)
        }
        try snapshot.saveAs(to: url)
    }
    func renameFile() {
        let panel = NSSavePanel()
        panel.title = "Rename"
        panel.nameFieldStringValue = tabStore.selectedDocument?.name ?? "Untitled"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        renameSelectedDocument(to: url)
    }
    func renameSelectedDocument(to url: URL) {
        guard let doc = tabStore.selectedDocument else { return }

        if doc.isUntitled {
            renameUntitledDocument(doc, to: url)
            return
        }

        guard let oldURL = doc.filePath, oldURL.path != url.path else { return }
        let state = RenameDocumentState(doc: doc)
        do {
            try performFileRename(for: doc, from: oldURL, to: url)
            restoreStateAfterRename(doc, state: state)
            recentFilesManager?.replaceRecent(oldPath: oldURL.path, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to rename file: \(error.localizedDescription)")
        }
    }

    private func renameUntitledDocument(_ doc: DocumentModel, to url: URL) {
        let oldPath = doc.filePath?.path
        backupBeforeSaveIfEnabled(fileURL: url)
        do {
            try doc.saveAs(to: url)
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
        }
    }

    private struct RenameDocumentState {
        let wasDirty: Bool
        let hadPendingConversion: Bool
        let pendingSaveEncoding: String
        let pendingEOLType: String

        init(doc: DocumentModel) {
            wasDirty = doc.unsavedChanges
            hadPendingConversion = doc.hasPendingSaveConversion
            pendingSaveEncoding = doc.saveEncoding
            pendingEOLType = doc.eolType
        }
    }

    private func performFileRename(for doc: DocumentModel, from oldURL: URL, to url: URL) throws {
        // A rename must not silently save the buffer: capture the bytes already on disk first.
        let savedBytes = try Data(contentsOf: oldURL)
        let attrs = try? FileManager.default.attributesOfItem(atPath: oldURL.path)
        let modDate = attrs?[.modificationDate] as? Date
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        // Copy rather than move: the original stays at the old path until the new name holds those bytes.
        try FileManager.default.copyItem(at: oldURL, to: url)
        do {
            try doc.saveAs(to: url)
        } catch {
            // saveAs writes before it retargets: the tab still points at the old path.
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        do {
            try savedBytes.write(to: url, options: .atomic)
        } catch {
            // The original bytes are still at the old path: restore them.
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: oldURL, to: url)
        }
        if let modDate {
            try? FileManager.default.setAttributes([.modificationDate: modDate], ofItemAtPath: url.path)
        }
        // A rename saves nothing, but the old path's baseline must follow the bytes.
        rebaselineWatcher(for: doc)
        if FileManager.default.fileExists(atPath: oldURL.path) {
            try FileManager.default.removeItem(at: oldURL)
        }
    }

    private func restoreStateAfterRename(_ doc: DocumentModel, state: RenameDocumentState) {
        // The bytes under the new name are the old ones, not the buffer, so dirty state must be preserved.
        doc.setModified(state.wasDirty)
        guard state.hadPendingConversion else { return }
        // Restore the conversion in the kind it was waiting for.
        if state.pendingSaveEncoding != doc.encoding {
            try? doc.convertEncoding(to: state.pendingSaveEncoding)
        }
        if !doc.hasPendingSaveConversion {
            // EOL kind — or convertEncoding refused to re-validate the target.
            doc.convertEOL(to: state.pendingEOLType)
        }
    }
}
