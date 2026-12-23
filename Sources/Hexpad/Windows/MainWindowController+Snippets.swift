import AppKit
import Foundation
import HexpadKit

extension MainWindowController {

    /// The snippet manager is always available; it manages the shared store
    /// rather than the selected document.
    func canShowSnippetManager() -> Bool { true }

    @objc func showSnippetManager(_ sender: Any?) {
        let controller = snippetManagerController ?? makeSnippetManagerController()
        controller.reloadFromStore()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func makeSnippetManagerController() -> SnippetManagerWindowController {
        let controller = SnippetManagerWindowController()
        snippetManagerController = controller
        return controller
    }
}
