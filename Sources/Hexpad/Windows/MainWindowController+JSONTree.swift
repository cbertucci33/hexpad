import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    var isJSONTreeVisible: Bool {
        jsonTreeController?.window?.isVisible ?? false
    }

    func canShowJSONTree() -> Bool {
        tabStore.selectedDocument?.language == Language.json.rawValue
    }

    @objc func toggleJSONTree(_ sender: Any?) {
        guard canShowJSONTree() else { return }

        if isJSONTreeVisible {
            jsonTreeController?.closePanel()
            return
        }

        let controller = jsonTreeController ?? makeJSONTreeController()
        controller.update(document: tabStore.selectedDocument)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func scheduleJSONTreeUpdate() {
        guard isJSONTreeVisible else { return }
        jsonTreeRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isJSONTreeVisible else { return }
            self.refreshJSONTree()
        }
        jsonTreeRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    func refreshJSONTree() {
        guard isJSONTreeVisible else { return }
        jsonTreeController?.update(document: tabStore.selectedDocument)
    }

    func makeJSONTreeController() -> JSONTreeWindowController {
        let controller = JSONTreeWindowController()
        controller.onSelectRange = { [weak self] range in
            self?.navigateToJSONRange(range)
        }
        jsonTreeController = controller
        return controller
    }

    private func navigateToJSONRange(_ range: NSRange) {
        guard let editor = editorContainer else { return }
        let length = (editor.textView.string as NSString).length
        guard range.location != NSNotFound,
              range.location <= length else { return }
        let clamped = NSRange(location: range.location,
                              length: min(range.length, length - range.location))
        editor.reveal(location: clamped.location)
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }
}
