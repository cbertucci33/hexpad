import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func sortLinesAscending() { performCommand(identifier: "sort-lines-ascending") }
    func sortLinesDescending() { performCommand(identifier: "sort-lines-descending") }
    func removeDuplicateLines() { performCommand(identifier: "remove-duplicate-lines") }
    func removeBlankLines() { performCommand(identifier: "remove-blank-lines") }
    func setLanguage(named name: String) {
        if let doc = tabStore.selectedDocument {
            doc.setLanguage(name)
            // Force one full reset so colours from the previous language do not
            // linger outside the viewport.
            docThemeNames.removeValue(forKey: doc.id)
        }
        updateEditor(forceRebind: true)
    }
    func setLanguage(_ lang: Language) {
        setLanguage(named: lang.rawValue)
    }
}
