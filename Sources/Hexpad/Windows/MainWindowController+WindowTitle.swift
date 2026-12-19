import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func updateWindowTitle() {
        guard let window = mainWindow else { return }
        let doc = tabStore.selectedDocument
        window.representedURL = doc?.filePath
        window.title = doc?.name ?? "Untitled"
        window.isDocumentEdited = doc?.unsavedChanges ?? false
    }
}
