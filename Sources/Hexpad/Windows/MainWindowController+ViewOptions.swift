import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canFoldCurrentLevel() -> Bool {
        canFoldAll()
    }
    func canUnfoldCurrentLevel() -> Bool {
        canFoldAll()
    }
    func canFoldLevel(_ depth: Int) -> Bool {
        (1...8).contains(depth) && canFoldAll()
    }
    func canUnfoldLevel(_ depth: Int) -> Bool {
        (1...8).contains(depth) && canFoldAll()
    }
    func canFoldAll() -> Bool {
        tabStore.selectedDocument != nil && (editorContainer?.hasFoldableRanges ?? false)
    }
    func canUnfoldAll() -> Bool {
        canFoldAll()
    }
    func canHideLines() -> Bool {
        guard let doc = tabStore.selectedDocument else { return false }
        return !doc.text.isEmpty
    }
    func canUnhideLines() -> Bool {
        editorContainer?.hasHiddenLines ?? false
    }
}
