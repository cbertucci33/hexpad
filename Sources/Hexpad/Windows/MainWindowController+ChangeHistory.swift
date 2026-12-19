import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func history(for document: DocumentModel) -> ChangeHistoryModel {
        if let existing = changeHistories[document.id] { return existing }
        let created = ChangeHistoryModel()
        changeHistories[document.id] = created
        return created
    }
    func recordSavePoint(for document: DocumentModel) {
        history(for: document).recordSaved(snapshot: document.text)
        // Our own write moves the file's modification date. Without this the
        // watcher keeps its pre-save baseline (T0), sees T1 on the next tick
        // while the user has typed on, and flags our own save as an external
        // change — prompting "changed on disk" on the following save.
        // Save As retargets `filePath` before returning, so this follows the
        // document onto its new path.
        rebaselineWatcher(for: document)
    }
    func rebaselineWatcher(for document: DocumentModel) {
        guard let path = document.filePath?.path,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let modDate = attrs[.modificationDate] as? Date else { return }
        seenModDates[document.id] = modDate
    }
    func recordTextMutation(
        for document: DocumentModel,
        editedRange: NSRange? = nil
    ) {
        guard !isRevertingHistory, !isReloadingDocument else { return }
        history(for: document).recordModified(in: editedRange)
    }
    func saveFile() {
        guard let doc = tabStore.selectedDocument else { return }
        if doc.isUntitled {
            saveAsFile()
            return
        }
        // Never silently overwrite another program's version: the conflict
        // prompt decides whether to write, reload, or abort this save.
        guard applyExternalChange(externalChangeResolution(for: doc), to: doc) else { return }
        backupBeforeSaveIfEnabled(fileURL: doc.filePath)
        do {
            try doc.save()
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            doc.setModified(false)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
        }
    }
    func saveAsFile() {
        let panel = NSSavePanel()
        panel.title = "Save As"
        panel.nameFieldStringValue = tabStore.selectedDocument?.name ?? "Untitled"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        guard let doc = tabStore.selectedDocument else { return }
        let oldPath = doc.filePath?.path
        backupBeforeSaveIfEnabled(fileURL: url)
        do {
            try doc.saveAs(to: url)
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            reDetectLanguageAfterSave(doc, url: url)
            recordSavePoint(for: doc)
            recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
        }
    }
    func reDetectLanguageAfterSave(_ doc: DocumentModel, url: URL) {
        let data = Data(doc.text.utf8)
        let resolved = ContentSniffer.resolveLanguage(fileName: url.lastPathComponent, data: data)
        var resolvedName = resolved.rawValue
        if resolved == .plain,
           let udlName = UserDefineLangStore.languageName(forFileName: url.lastPathComponent) {
            resolvedName = udlName
        }
        guard resolvedName != doc.language else { return }
        doc.setLanguage(resolvedName)
        docThemeNames.removeValue(forKey: doc.id)
        if tabStore.selectedDocument?.id == doc.id {
            updateEditor(forceRebind: true)
        }
    }
}
