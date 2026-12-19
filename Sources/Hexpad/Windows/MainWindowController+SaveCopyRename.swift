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
            return
        }

        guard let oldURL = doc.filePath, oldURL.path != url.path else { return }

        let wasDirty = doc.unsavedChanges
        let hadPendingConversion = doc.hasPendingSaveConversion
        // The pending "Convert to" is one shared flag for two kinds; capture
        // which one is waiting so the restore below puts back the same kind.
        let pendingSaveEncoding = doc.saveEncoding
        let pendingEOLType = doc.eolType
        do {
            // A rename must not silently save the buffer: capture the bytes
            // already on disk first. `saveAs(to:)` is the model's only public
            // way to retarget filePath, so let it update path/name, then put
            // the captured bytes straight back under the new name.
            let savedBytes = try Data(contentsOf: oldURL)
            let attrs = try? FileManager.default.attributesOfItem(atPath: oldURL.path)
            let modDate = attrs?[.modificationDate] as? Date
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            // Copy rather than move: the original stays at the old path until
            // the new name holds those bytes again, so no failure in between
            // can leave the buffer's bytes as the only copy on disk.
            try FileManager.default.copyItem(at: oldURL, to: url)
            do {
                try doc.saveAs(to: url)
            } catch {
                // saveAs writes before it retargets: the tab still points at
                // the old path, so drop the copy and leave disk as it was.
                try? FileManager.default.removeItem(at: url)
                throw error
            }
            do {
                try savedBytes.write(to: url, options: .atomic)
            } catch {
                // The original bytes are still at the old path: free the
                // buffer's copy and move them into place, so a failed write
                // cannot leave the unsaved buffer on disk while we report it.
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: oldURL, to: url)
            }
            // The new name holds the original bytes again, so their
            // modification date belongs with them: the external-change watcher
            // and Sort by Saved Date both read it, and a rename is not a
            // change on disk. Best effort — the rename has already happened.
            if let modDate {
                try? FileManager.default.setAttributes([.modificationDate: modDate],
                                                      ofItemAtPath: url.path)
            }
            // The watcher is keyed by document id and the baseline moves with
            // the path. A rename saves nothing, so this cannot go through
            // recordSavePoint (that would invent a save point), but the old
            // path's baseline must follow the bytes to the new one.
            rebaselineWatcher(for: doc)
            if FileManager.default.fileExists(atPath: oldURL.path) {
                try FileManager.default.removeItem(at: oldURL)
            }
            if wasDirty {
                // The bytes under the new name are the old ones, not the
                // buffer, so the document stays dirty: clearing it would rebase
                // the saved baseline onto unsaved text.
                doc.setModified(true)
            } else {
                // Only a clean buffer's bytes match what is on disk, so this is
                // the one case allowed to clear dirty — it also refreshes the
                // saved date from the renamed file.
                doc.setModified(false)
            }
            if hadPendingConversion {
                // Restore the conversion in the kind it was waiting: saveAs
                // cleared the shared pending flag, while the encode/EOL targets
                // it points at survive, so an encoding conversion must not come
                // back as an EOL conversion.
                if pendingSaveEncoding != doc.encoding {
                    try? doc.convertEncoding(to: pendingSaveEncoding)
                }
                if !doc.hasPendingSaveConversion {
                    // EOL kind — or convertEncoding refused to re-validate the
                    // target: put the shared flag back so the conversion is
                    // not silently dropped.
                    doc.convertEOL(to: pendingEOLType)
                }
            }

            recentFilesManager?.replaceRecent(oldPath: oldURL.path, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to rename file: \(error.localizedDescription)")
        }
    }
}
