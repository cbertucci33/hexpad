import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canShowDocumentSwitcher() -> Bool {
        allPanes.contains { !$0.tabStore.isEmpty }
    }
    func documentSwitcherItems() -> [DocSwitcherItem] {
        allPanes.flatMap { pane in
            pane.tabStore.documents.map { doc in
                DocSwitcherItem(documentID: doc.id,
                                 name: doc.name,
                                 directory: doc.filePath?.deletingLastPathComponent().path ?? "Unsaved",
                                 group: pane.group)
            }
        }
    }
    func switchToDocument(_ item: DocSwitcherItem) {
        guard let pane = pane(for: item.group),
              let index = pane.tabStore.documents.firstIndex(where: { $0.id == item.documentID }) else {
            returnFocusAfterSwitcher()
            return
        }
        focusGroup(item.group)
        selectTab(at: index)
        returnFocusAfterSwitcher()
    }
    func returnFocusAfterSwitcher() {
        view.window?.makeKey()
        view.window?.makeFirstResponder(activePane.editor.textView)
    }
}
