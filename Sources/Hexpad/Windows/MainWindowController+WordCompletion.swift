import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    // MARK: - Word completion

    func wordCompletionPopup() -> WordCompletionPopupController {
        if let existing = wordCompletionPopupController { return existing }
        let popup = WordCompletionPopupController()
        popup.onAccept = { [weak self] word in
            self?.acceptWordCompletion(word)
        }
        wordCompletionPopupController = popup
        return popup
    }

    /// Hides the popup and clears its transient state. Safe to call when no
    /// popup was ever shown; also the single exit used on tab switches,
    /// rebinds, window resign-key and preference disable.
    func dismissWordCompletion() {
        wordCompletionCandidates = []
        wordCompletionSelectedIndex = 0
        wordCompletionPrefixRange = NSRange(location: NSNotFound, length: 0)
        wordCompletionPrefix = ""
        wordCompletionPopupController?.dismiss()
    }

    /// Recomputes suggestions for the prefix before the caret and shows,
    /// updates or dismisses the popup. Called after every text change, so
    /// continued typing narrows the list and deleting the prefix hides it.
    func refreshWordCompletion() {
        // Accepting a candidate already dismissed the popup; swallow the
        // refresh its own edit triggers so the completed word does not
        // immediately reopen suggestions for itself.
        if wordCompletionSuppressNextRefresh {
            wordCompletionSuppressNextRefresh = false
            return
        }

        guard let context = currentWordCompletionContext() else {
            dismissWordCompletion()
            return
        }

        let suggestions = wordCompletionSuggestions(prefix: context.prefix,
                                                    documentText: context.documentText,
                                                    languageName: context.languageName)
        guard !suggestions.isEmpty else {
            dismissWordCompletion()
            return
        }

        wordCompletionCandidates = suggestions
        wordCompletionPrefixRange = context.prefixRange
        wordCompletionPrefix = context.prefix
        presentWordCompletionSuggestions(suggestions, in: context.textView, caret: context.caret)
    }

    private struct WordCompletionContext {
        let textView: NSTextView
        let caret: Int
        let prefix: String
        let prefixRange: NSRange
        let documentText: String
        let languageName: String
    }

    private func currentWordCompletionContext() -> WordCompletionContext? {
        guard preferences.wordCompletionEnabled,
              let doc = tabStore.selectedDocument,
              let editor = editorContainer,
              editor.multiCaretState.count == 1,
              !doc.isReadOnly else { return nil }

        let textView = editor.textView
        guard textView.selectedRange.length == 0, !textView.hasMarkedText() else { return nil }

        let caret = textView.selectedRange.location
        let nsText = textView.string as NSString
        guard caret >= 0, caret <= nsText.length else { return nil }

        var start = caret
        while start > 0 {
            guard Self.isWordCompletionCharacter(nsText.character(at: start - 1)) else { break }
            start -= 1
        }
        let prefixRange = NSRange(location: start, length: caret - start)
        guard prefixRange.length >= preferences.wordCompletionMinLength else { return nil }

        return WordCompletionContext(textView: textView,
                                     caret: caret,
                                     prefix: nsText.substring(with: prefixRange),
                                     prefixRange: prefixRange,
                                     documentText: doc.text,
                                     languageName: doc.language)
    }

    private func wordCompletionSuggestions(prefix: String, documentText: String, languageName: String) -> [String] {
        let documentWords = WordCompletionModel.suggestions(prefix: prefix,
                                                            in: documentText,
                                                            minimumLength: preferences.wordCompletionMinLength,
                                                            limit: .max)
        let language = Language(rawValue: languageName) ?? .plain
        return CompletionDefinitions.candidates(prefix: prefix,
                                                language: language,
                                                documentWords: documentWords,
                                                minimumLength: preferences.wordCompletionMinLength,
                                                limit: WordCompletionModel.defaultLimit).map { $0.text }
    }

    private func presentWordCompletionSuggestions(_ suggestions: [String], in textView: NSTextView, caret: Int) {
        let popup = wordCompletionPopup()
        if popup.isVisible {
            popup.update(items: suggestions)
            wordCompletionSelectedIndex = min(max(wordCompletionSelectedIndex, 0), suggestions.count - 1)
            popup.selectedIndex = wordCompletionSelectedIndex
            wordCompletionSelectedIndex = popup.selectedIndex
            return
        }

        guard let screenPoint = Self.wordCompletionScreenPoint(belowCaretIn: textView, caret: caret),
              let parent = textView.window else {
            dismissWordCompletion()
            return
        }
        wordCompletionSelectedIndex = 0
        popup.show(items: suggestions, at: screenPoint, in: parent)
        wordCompletionSelectedIndex = popup.selectedIndex
    }

    func acceptWordCompletion(_ word: String) {
        guard let textView = editorContainer?.textView else {
            dismissWordCompletion()
            return
        }
        acceptWordCompletion(word, in: textView)
    }

    /// Replaces the stored prefix range with `word` through the text view's
    /// edit path, so undo and change notifications behave like typing.
    func acceptWordCompletion(_ word: String, in textView: NSTextView) {
        let range = wordCompletionPrefixRange
        let nsText = textView.string as NSString
        let textLength = nsText.length
        let caret = textView.selectedRange
        let atEndOfPrefix = caret.length == 0
            && range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= textLength
            && caret.location == NSMaxRange(range)
        guard atEndOfPrefix else {
            dismissWordCompletion()
            return
        }
        let currentPrefix = nsText.substring(with: range)
        guard currentPrefix == wordCompletionPrefix else {
            dismissWordCompletion()
            return
        }

        wordCompletionSuppressNextRefresh = true
        dismissWordCompletion()
        textView.insertText(word, replacementRange: range)
        textView.setSelectedRange(
            NSRange(location: range.location + (word as NSString).length, length: 0))
    }
}
