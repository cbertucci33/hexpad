import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func updatePeriodicBackupTimer() {
        periodicBackupTimer?.invalidate()
        periodicBackupTimer = nil
        guard preferences.periodicBackupEnabled else { return }
        let minutes = preferences.normalized().periodicBackupIntervalMinutes
        let timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60),
                                         repeats: true) { [weak self] _ in
            self?.performPeriodicBackup()
        }
        periodicBackupTimer = timer
        performPeriodicBackup()
    }
    func stopPeriodicBackupTimer() {
        periodicBackupTimer?.invalidate()
        periodicBackupTimer = nil
    }
    func startPeriodicBackupTimer() {
        updatePeriodicBackupTimer()
    }
    func performPeriodicBackup() {
        guard preferences.periodicBackupEnabled else {
            stopPeriodicBackupTimer()
            return
        }
        var seen: Set<UUID> = []
        for doc in allPanes.flatMap({ $0.tabStore.documents }) {
            guard seen.insert(doc.id).inserted else { continue }
            if doc.unsavedChanges && !doc.text.isEmpty {
                try? BackupManager.writePeriodicSnapshot(documentID: doc.id, text: doc.text)
            } else {
                BackupManager.removePeriodicSnapshot(documentID: doc.id)
            }
        }
    }
    func backupBeforeSaveIfEnabled(fileURL: URL?) {
        guard preferences.backupOnSaveEnabled, let fileURL else { return }
        try? BackupManager.backupBeforeSave(fileURL: fileURL)
    }
    func scheduleTokenStyleApply(for doc: DocumentModel) {
        pendingTokenStyleDocuments.insert(doc.id)
        guard !tokenStyleApplyScheduled else { return }
        tokenStyleApplyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.tokenStyleApplyScheduled = false
            let pending = self.pendingTokenStyleDocuments
            self.pendingTokenStyleDocuments.removeAll()
            for id in pending {
                guard let doc = self.allPanes
                    .flatMap({ $0.tabStore.documents })
                    .first(where: { $0.id == id }),
                      let pane = self.allPanes.first(where: {
                          $0.editor.textView.textStorage === doc.textStorage
                      }) else { continue }
                // The typing path may already have repainted this state after
                // the edit (it compares the applied state too). Skip that case
                // so a keystroke never pays for two full-buffer rewrites.
                guard pane.editor.textView.tokenStyleState != doc.editorState.tokenStyleState
                else { continue }
                pane.editor.textView.applyTokenStyles(doc.editorState.tokenStyleState,
                                                      theme: self.theme(for: pane.editor))
            }
        }
    }
}
