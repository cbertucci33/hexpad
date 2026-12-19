import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func externalChangeResolution(for doc: DocumentModel) -> ExternalChangeResolution {
        guard doc.hasExternalChange else { return .saveAnyway }
        // Tail mode owns the conflict: the watcher reloads the file and this
        // path must never surprise the user with the "changed on disk" alert.
        // The watcher always runs (there is only the Tools > Monitor File tail
        // toggle now), so skipping the prompt can never silently write over an
        // unseen disk edit on a tailed document.
        if isFileMonitoring(doc) { return .saveAnyway }
        if let externalChangeResolver {
            return externalChangeResolver(doc)
        }

        let alert = NSAlert()
        alert.messageText = "\(doc.name) changed on disk"
        alert.informativeText = "This file changed on disk while you were editing. " +
            "Saving now will overwrite those changes."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save Anyway")
        alert.addButton(withTitle: "Reload")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .saveAnyway
        case .alertSecondButtonReturn: return .reload
        default: return .cancel
        }
    }
    @discardableResult
    func applyExternalChange(_ resolution: ExternalChangeResolution,
                             to doc: DocumentModel) -> Bool {
        switch resolution {
        case .saveAnyway:
            return true
        case .cancel:
            return false
        case .reload:
            // Reload either swaps in the disk text or fails with a message.
            // Either way this save is abandoned, so the buffer is never
            // overwritten with text the user did not choose; on failure
            // reloadDocumentFromDisk leaves the buffer dirty.
            _ = reloadDocumentFromDisk(doc)
            return false
        }
    }
}
