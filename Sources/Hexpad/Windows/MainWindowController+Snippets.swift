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

    // MARK: - Tab expansion

    /// Handles Tab for snippet placeholder navigation and trigger expansion.
    ///
    /// Returns nil whenever Tab should keep its normal indent behaviour.
    func handleSnippetCommand(_ selector: Selector, in textView: NSTextView) -> Bool? {
        guard selector == #selector(insertTab(_:)) else { return nil }
        let boundDoc = pane(containing: textView)?.boundDocument ?? tabStore.selectedDocument
        guard boundDoc?.isReadOnly != true,
              textView.selectedRanges.count <= 1,
              textView.selectedRange.length == 0 else { return nil }

        guard !snippetPlaceholderRanges.isEmpty else {
            return expandSnippetTrigger(in: textView)
        }

        let caret = textView.selectedRange.location
        let atPlaceholder = snippetPlaceholderRanges.indices.contains(snippetPlaceholderIndex)
            && snippetPlaceholderRanges[snippetPlaceholderIndex].location == caret
        guard atPlaceholder else {
            // The caret moved (or the text changed under it): drop the stale
            // session and let this Tab try to expand a trigger at the new spot.
            clearSnippetPlaceholderSession()
            return expandSnippetTrigger(in: textView)
        }

        if let next = snippetPlaceholderRanges.indices.first(where: {
            $0 > snippetPlaceholderIndex && snippetPlaceholderRanges[$0].location >= caret
        }) {
            snippetPlaceholderIndex = next
            textView.setSelectedRange(snippetPlaceholderRanges[next])
            return true
        }

        // No placeholders left: finish the session and let Tab indent.
        clearSnippetPlaceholderSession()
        return nil
    }

    private func clearSnippetPlaceholderSession() {
        snippetPlaceholderRanges = []
        snippetPlaceholderIndex = 0
    }

    /// Expands the longest snippet trigger ending at the caret, if any.
    private func expandSnippetTrigger(in textView: NSTextView) -> Bool? {
        let text = textView.string as NSString
        let caret = textView.selectedRange.location
        guard caret >= 0, caret <= text.length, !textView.hasMarkedText() else { return nil }

        let snippets = SnippetStore.load()
        let maxTriggerLength = snippets.reduce(0) { max($0, ($1.trigger as NSString).length) }
        guard maxTriggerLength > 0 else { return nil }
        let windowLength = min(maxTriggerLength, caret)
        let window = text.substring(with: NSRange(location: caret - windowLength, length: windowLength))

        var best: Snippet?
        var bestLength = 0
        for snippet in snippets {
            let triggerLength = (snippet.trigger as NSString).length
            guard triggerLength > bestLength,
                  triggerLength <= windowLength,
                  window.hasSuffix(snippet.trigger),
                  triggerBoundaryIsClear(at: caret - triggerLength, in: text) else { continue }
            best = snippet
            bestLength = triggerLength
        }
        guard let snippet = best else { return nil }

        let triggerRange = NSRange(location: caret - bestLength, length: bestLength)
        let session = SnippetSession(body: snippet.body)
        textView.insertText(session.insertedText, replacementRange: triggerRange)
        placeCaret(after: session, at: triggerRange.location, in: textView)
        return true
    }

    /// Whether the character before `location` is not a word character, so a
    /// trigger only matches at a word boundary.
    private func triggerBoundaryIsClear(at location: Int, in text: NSString) -> Bool {
        guard location > 0 else { return true }
        let precedingRange = text.rangeOfComposedCharacterSequence(at: location - 1)
        return !Self.isWordCharacter(text.substring(with: precedingRange))
    }

    /// Selects the first placeholder, or places the caret at `$0`/the end.
    private func placeCaret(after session: SnippetSession, at triggerLocation: Int, in textView: NSTextView) {
        if !session.placeholderRanges.isEmpty {
            snippetPlaceholderRanges = session.placeholderRanges.map {
                NSRange(location: triggerLocation + $0.location, length: 0)
            }
            snippetPlaceholderIndex = 0
            textView.setSelectedRange(snippetPlaceholderRanges[0])
        } else if let finalCaret = session.finalCaret {
            textView.setSelectedRange(NSRange(location: triggerLocation + finalCaret, length: 0))
        } else {
            let insertedLength = (session.insertedText as NSString).length
            textView.setSelectedRange(NSRange(location: triggerLocation + insertedLength, length: 0))
        }
    }
}
