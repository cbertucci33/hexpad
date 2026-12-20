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

        for doc in allPanes.flatMap({ $0.tabStore.documents }) where doc.unsavedChanges {
            let outcome = saveDirtyDocumentForSaveAll(doc)
            switch outcome {
            case .saved:
                savedAny = true
            case .failed(let message):
                saveFailures.append(message)
            case .cancelled:
                cancelled = true
                if quitting { break }
            case .skipped:
                continue
            }
        }

        failures.append(contentsOf: saveFailures)
        guard savedAny || !saveFailures.isEmpty else { return !cancelled }
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        refreshTabBar()
        updateStatusBar()
        return !cancelled && saveFailures.isEmpty
    }

    private enum SaveAllDocumentOutcome {
        case saved
        case cancelled
        case failed(String)
        case skipped
    }

    private func saveDirtyDocumentForSaveAll(_ doc: DocumentModel) -> SaveAllDocumentOutcome {
        guard doc.filePath != nil else { return saveUntitledDocumentForSaveAll(doc) }
        let resolution = externalChangeResolution(for: doc)
        guard applyExternalChange(resolution, to: doc) else {
            if case .cancel = resolution { return .cancelled }
            return .skipped
        }
        backupBeforeSaveIfEnabled(fileURL: doc.filePath)
        do {
            try doc.save()
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            return .saved
        } catch {
            return .failed("\(doc.name): \(error.localizedDescription)")
        }
    }

    private func saveUntitledDocumentForSaveAll(_ doc: DocumentModel) -> SaveAllDocumentOutcome {
        let panel = NSSavePanel()
        panel.title = "Save As"
        panel.nameFieldStringValue = doc.name
        guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
        if saveDocument(doc, to: url) {
            return .saved
        }
        return .failed("\(doc.name): save failed")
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
