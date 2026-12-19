import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canShowFunctionList() -> Bool {
        tabStore.selectedDocument != nil
    }
    func setFunctionListSidebarVisible(_ visible: Bool) {
        guard visible != dockedFunctionListVisible else { return }
        dockedFunctionListVisible = visible

        if visible {
            let sidebar = functionListSidebar ?? makeFunctionListSidebar()
            functionListSidebar = sidebar
            if sidebar.superview == nil {
                view.addSubview(sidebar)
            }
            sidebar.isHidden = false
            sidebar.update(document: tabStore.selectedDocument)
        } else {
            functionListSidebar?.isHidden = true
        }

        updateLayout()
    }
    func navigateToSymbol(_ symbol: FunctionSymbol) {
        guard let editor = editorContainer else { return }
        let length = (editor.textView.string as NSString).length
        guard symbol.range.location != NSNotFound,
              symbol.range.location <= length else { return }
        let clamped = NSRange(location: symbol.range.location,
                              length: min(symbol.range.length,
                                          length - symbol.range.location))
        // Open any collapsed ancestor fold first: otherwise Fold All would
        // leave the caret on a hidden range and the symbol line would not be
        // visible when we scroll to it.
        editor.reveal(location: clamped.location)
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }
    func makeFunctionListController() -> FunctionListWindowController {
        let controller = FunctionListWindowController()
        controller.onSelectSymbol = { [weak self] symbol in
            self?.navigateToSymbol(symbol)
        }
        functionListController = controller
        return controller
    }
    func makeFunctionListSidebar() -> FunctionListSidebarView {
        let sidebar = FunctionListSidebarView()
        sidebar.onSelectSymbol = { [weak self] symbol in
            self?.navigateToSymbol(symbol)
        }
        sidebar.onClose = { [weak self] in
            self?.setFunctionListSidebarVisible(false)
        }
        return sidebar
    }
    func updateVisibleFunctionLists() {
        let document = tabStore.selectedDocument
        if isFloatingFunctionListVisible {
            functionListController?.update(document: document)
        }
        if isFunctionListSidebarVisible {
            functionListSidebar?.update(document: document)
        }
    }
    func scheduleFunctionListUpdate() {
        guard isFunctionListVisible else { return }
        functionListRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isFunctionListVisible else { return }
            self.updateVisibleFunctionLists()
        }
        functionListRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }
    func refreshFunctionListImmediately() {
        functionListRefreshWorkItem?.cancel()
        functionListRefreshWorkItem = nil
        guard isFunctionListVisible else { return }
        updateVisibleFunctionLists()
    }
}
