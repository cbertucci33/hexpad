import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func navigateToDocumentMatch(_ document: DocumentModel, range: NSRange) {
        guard let target = locateDocument(document) else { return }
        focusGroup(target.pane.group)
        selectTab(at: target.index)

        let editor = target.pane.editor
        let length = (editor.textView.string as NSString).length
        guard range.location != NSNotFound, range.location <= length else { return }
        let clamped = NSRange(location: range.location,
                              length: min(range.length, length - range.location))
        editor.reveal(location: clamped.location)
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }
    func locateDocument(_ document: DocumentModel) -> (pane: TabGroupPane, index: Int)? {
        for pane in allPanes {
            if let index = pane.tabStore.documents.firstIndex(where: { $0 === document }) {
                return (pane, index)
            }
        }
        return nil
    }
}
