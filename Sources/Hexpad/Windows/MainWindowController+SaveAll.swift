import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    @discardableResult
    func saveAllDocuments() -> Bool {
        var ignoredFailures: [String] = []
        return saveAllDocuments(quitting: false, failures: &ignoredFailures)
    }
    @discardableResult
    func saveAllDocuments(quitting: Bool, failures: inout [String]) -> Bool {
        var saveFailures: [String] = []
        var savedAny = false
        var cancelled = false

        for doc in allPanes.flatMap({ $0.tabStore.documents }) {
            guard doc.unsavedChanges else { continue }
            if doc.filePath != nil {
                let resolution = externalChangeResolution(for: doc)
                if applyExternalChange(resolution, to: doc) {
                    backupBeforeSaveIfEnabled(fileURL: doc.filePath)
                    do {
                        try doc.save()
                        BackupManager.removePeriodicSnapshot(documentID: doc.id)
                        recordSavePoint(for: doc)
                        savedAny = true
                    } catch {
                        saveFailures.append("\(doc.name): \(error.localizedDescription)")
                    }
                } else if case .cancel = resolution {
                    // Abort this doc; a quit sweep must also abort, while an
                    // ordinary Save All keeps going with the remaining docs.
                    cancelled = true
                    if quitting { break }
                }
            } else {
                // Untitled: prompt for a destination.
                let panel = NSSavePanel()
                panel.title = "Save As"
                panel.nameFieldStringValue = doc.name
                guard panel.runModal() == .OK, let url = panel.url else {
                    cancelled = true
                    if quitting { break }
                    continue
                }
                if saveDocument(doc, to: url) {
                    savedAny = true
                } else {
                    saveFailures.append("\(doc.name): save failed")
                }
            }
        }

        failures.append(contentsOf: saveFailures)

        guard savedAny || !saveFailures.isEmpty else {
            return !cancelled
        }
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        refreshTabBar()
        updateStatusBar()

        return !cancelled && saveFailures.isEmpty
    }
    @discardableResult
    func saveDocument(_ doc: DocumentModel, to url: URL) -> Bool {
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
            return true
        } catch {
            // No modal here: this helper runs inside Save All sweeps and
            // headless tests, where a modal NSAlert blocks the main thread.
            // Callers (saveAllDocuments) collect and surface failures.
            return false
        }
    }
    @discardableResult
    func saveUntitledDocument(_ doc: DocumentModel, to url: URL) -> Bool {
        saveDocument(doc, to: url)
    }
}
