import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func toggleFindBar() {
        guard let find = findBar else { return }
        if find.isVisible, !find.isReplaceMode {
            find.hide()
        } else {
            find.showFind()
            // showFind() seeds from history/selection and performs one search.
            view.window?.makeFirstResponder(find.searchField)
        }
        updateLayout()
    }
    func toggleReplaceBar() {
        guard let find = findBar else { return }
        if find.isVisible, find.isReplaceMode {
            find.hide()
        } else {
            find.showReplace()
            view.window?.makeFirstResponder(find.replaceField)
        }
        updateLayout()
    }
    func findNext() {
        findBar?.findNext()
    }
    func findPrevious() {
        findBar?.findPrevious()
    }
}
