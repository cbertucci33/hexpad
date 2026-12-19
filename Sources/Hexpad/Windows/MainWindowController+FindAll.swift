import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canFindAllInCurrentDocument() -> Bool {
        (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
    }
    func canFindAllInAllOpenedDocuments() -> Bool {
        allPanes.contains { $0.tabStore.count > 0 }
    }
    @discardableResult
    func prepareFindAllQuery() -> Bool {
        guard let find = findBar else { return false }
        if !find.isVisible {
            find.show()
            updateLayout()
        }
        view.window?.makeFirstResponder(find.searchField)
        return !find.searchField.stringValue.isEmpty
    }
    func showDocumentSearchResults(_ groups: [DocumentSearchGroup]) {
        let controller = searchResultsController ?? makeSearchResultsController()
        let query = findBar?.searchField.stringValue ?? ""
        controller.showDocumentResults(groups: groups,
                                       searchDescription: "\"\(query)\"")
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
    func makeSearchResultsController() -> FindInFilesWindowController {
        let controller = FindInFilesWindowController()
        controller.onOpenDocumentMatch = { [weak self] document, range in
            self?.navigateToDocumentMatch(document, range: range)
        }
        searchResultsController = controller
        return controller
    }
}
