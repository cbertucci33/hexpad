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

        guard preferences.wordCompletionEnabled,
              let doc = tabStore.selectedDocument,
              let editor = editorContainer,
              editor.multiCaretState.count == 1,
              !doc.isReadOnly else {
            dismissWordCompletion()
            return
        }

        let textView = editor.textView
        guard textView.selectedRange.length == 0,
              !textView.hasMarkedText() else {
            dismissWordCompletion()
            return
        }

        let caret = textView.selectedRange.location
        let nsText = textView.string as NSString
        guard caret >= 0, caret <= nsText.length else {
            dismissWordCompletion()
            return
        }

        var start = caret
        while start > 0 {
            guard Self.isWordCompletionCharacter(nsText.character(at: start - 1)) else { break }
            start -= 1
        }
        let prefixRange = NSRange(location: start, length: caret - start)
        guard prefixRange.length >= preferences.wordCompletionMinLength else {
            dismissWordCompletion()
            return
        }

        let prefix = nsText.substring(with: prefixRange)
        let documentWords = WordCompletionModel.suggestions(
            prefix: prefix,
            in: doc.text,
            minimumLength: preferences.wordCompletionMinLength,
            limit: .max)
        let language = Language(rawValue: doc.language) ?? .plain
        let suggestions = CompletionDefinitions.candidates(
            prefix: prefix,
            language: language,
            documentWords: documentWords,
            minimumLength: preferences.wordCompletionMinLength,
            limit: WordCompletionModel.defaultLimit).map { $0.text }
        guard !suggestions.isEmpty else {
            dismissWordCompletion()
            return
        }

        wordCompletionCandidates = suggestions
        wordCompletionPrefixRange = prefixRange
        wordCompletionPrefix = prefix

        let popup = wordCompletionPopup()
        if popup.isVisible {
            popup.update(items: suggestions)
            wordCompletionSelectedIndex = min(max(wordCompletionSelectedIndex, 0),
                                              suggestions.count - 1)
            popup.selectedIndex = wordCompletionSelectedIndex
            wordCompletionSelectedIndex = popup.selectedIndex
        } else {
            guard let screenPoint = Self.wordCompletionScreenPoint(belowCaretIn: textView,
                                                                   caret: caret),
                  let parent = textView.window else {
                dismissWordCompletion()
                return
            }
            wordCompletionSelectedIndex = 0
            popup.show(items: suggestions, at: screenPoint, in: parent)
            wordCompletionSelectedIndex = popup.selectedIndex
        }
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
