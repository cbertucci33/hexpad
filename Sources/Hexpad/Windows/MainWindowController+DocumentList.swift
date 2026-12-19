import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func makeDocumentListController() -> DocumentListWindowController {
        let controller = DocumentListWindowController()
        controller.onSelect = { [weak self] documentID in
            guard let self else { return }
            for pane in self.allPanes {
                if let index = pane.tabStore.documents.firstIndex(where: { $0.id == documentID }) {
                    self.focusGroup(pane.group)
                    self.selectTab(at: index)
                    self.view.window?.makeKeyAndOrderFront(nil)
                    if let editor = self.editorContainer {
                        self.view.window?.makeFirstResponder(editor.textView)
                    }
                    return
                }
            }
        }
        documentListController = controller
        return controller
    }
    func refreshDocumentList() {
        guard let controller = documentListController, isDocumentListVisible else { return }
        refreshDocumentList(using: controller)
    }
    func refreshDocumentList(using controller: DocumentListWindowController) {
        let items = allPanes.flatMap { pane in
            pane.tabStore.documents.map { doc in
                DocumentListItem(documentID: doc.id,
                                 name: doc.name,
                                 path: doc.filePath?.path ?? "")
            }
        }
        controller.update(items: items)
    }
}
