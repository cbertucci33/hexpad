import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    @objc func setSpellCheckMode(_ sender: Any?) {
        guard let menuItem = sender as? NSMenuItem,
              let mode = menuItem.representedObject as? String else { return }
        try? PreferencesStore.update { $0.spellCheckMode = mode }
    }

    private func checkMisspellings(in substring: String) -> [NSRange] {
        let tag = NSSpellChecker.uniqueSpellDocumentTag()
        defer { NSSpellChecker.shared.closeSpellDocument(withTag: tag) }

        var misses: [NSRange] = []
        var start = 0
        let length = (substring as NSString).length

        while start < length {
            let range = NSSpellChecker.shared.checkSpelling(
                of: substring,
                startingAt: start,
                language: nil,
                wrap: false,
                inSpellDocumentWithTag: tag,
                wordCount: nil
            )
            if range.location == NSNotFound || range.length <= 0 {
                break
            }
            misses.append(range)
            let nextStart = range.location + range.length
            if nextStart <= start {
                break
            }
            start = nextStart
        }

        return misses
    }

    func refreshSpellCheck() {
        let editor = activePane.editor
        editor.textView.clearSpellCheckUnderlines()
        guard preferences.spellCheckMode == "commentsOnly",
              let doc = activePane.tabStore.selectedDocument else { return }

        let language = Language(rawValue: doc.language) ?? .plain
        let tokens = SyntaxTokenizer.tokenize(doc.text, language: language)
        let ranges = SpellCheckModel.commentRanges(in: tokens)
        let misses = SpellCheckModel.misspellings(in: doc.text, ranges: ranges) { [self] substring in
            self.checkMisspellings(in: substring)
        }
        editor.textView.applySpellCheckUnderlines(misses)
    }

    func scheduleSpellCheckRefresh() {
        guard preferences.spellCheckMode == "commentsOnly" else { return }
        spellCheckRefreshWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshSpellCheck()
        }
        spellCheckRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: work)
    }
}
