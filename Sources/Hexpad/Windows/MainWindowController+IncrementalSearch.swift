import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func showIncrementalSearch() {
        guard let bar = incrementalSearchBar else { return }
        bar.editorRef = editorContainer
        // Seed from the editor selection like N++'s incremental search; an
        // empty bar is also fine, the user just types.
        var seed = ""
        if let editor = editorContainer, editor.textView.selectedRange.length > 0 {
            seed = (editor.textView.string as NSString)
                .substring(with: editor.textView.selectedRange)
        }
        bar.show(initialQuery: seed)
        updateLayout()
        view.window?.makeFirstResponder(bar.searchField)
    }
    func hideIncrementalSearch() {
        incrementalSearchBar?.hide()
    }
    func incrementalSearchBarDidHide() {
        updateLayout()
        if view.window?.isKeyWindow == true, let textView = editorTextView {
            view.window?.makeFirstResponder(textView)
        }
    }
}
