import AppKit
import Foundation
import HexpadKit

extension MainWindowController: NSTextViewDelegate {
    func textViewDidChangeSelection(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              textView === editorContainer?.textView else { return }

        if wordCompletionPopupController?.isVisible == true {
            let range = wordCompletionPrefixRange
            let caret = textView.selectedRange
            let atEndOfPrefix = caret.length == 0
                && range.location != NSNotFound
                && caret.location == NSMaxRange(range)
            if !atEndOfPrefix {
                dismissWordCompletion()
            }
        }

        guard callTipPopupController?.isVisible == true || !callTipSignatures.isEmpty else { return }
        refreshCallTip()
    }

    func undoManager(for textView: NSTextView) -> UndoManager? {
        // Each group has its own bound document, so undo must resolve against
        // the text view that asked rather than whichever group is focused.
        if let pane = pane(containing: textView), let docUndo = pane.boundDocument?.undoManager {
            return docUndo
        }
        // Never fall back to textView.undoManager: NSTextView re-enters this
        // delegate method, so the fallback recurses until the stack overflows
        // (launch crash when menu validation asks before any pane binds the
        // view). The window's undo manager is the same object NSTextView would
        // resolve to, obtained without re-entrancy.
        return view.window?.undoManager
    }

    func textView(_ textView: NSTextView,
                  shouldChangeTextIn affectedCharRange: NSRange,
                  replacementString: String?) -> Bool {
        // Read-Only veto. AppKit routes typing, paste, drag-and-drop drops and
        // programmatic insertText through this one delegate callback, so
        // returning false stops the text-storage mutation for all of them.
        // Caret movement, selection and folding never call it, so those keep
        // working on a locked buffer. Resolve against the pane that owns the
        // text view, so a split view can lock one side independently.
        let boundDoc = pane(containing: textView)?.boundDocument ?? tabStore.selectedDocument
        if boundDoc?.isReadOnly == true { return false }

        // Auto-close: typing an opener at a collapsed caret inserts its pair as
        // one edit and leaves the caret between them. Overwrite mode must still
        // replace the character under the caret, and a marked (IME) composition
        // owns its own text. The same guards cover HTML/XML tag auto-close.
        if !isInsertingAutoClose,
           affectedCharRange.location != NSNotFound,
           affectedCharRange.length == 0,
           textView.selectedRange.length == 0,
           !textView.hasMarkedText(),
           let replacement = replacementString,
           let editor = pane(containing: textView)?.editor,
           editor.multiCaretState.count == 1,
           !editor.isOverwriteMode {
            let nsText = (textView.textStorage?.mutableString
                ?? (textView.string as NSString)) as NSString
            let location = max(0, min(affectedCharRange.location, nsText.length))
            let previous: String? = location > 0
                ? nsText.substring(with: NSRange(location: location - 1, length: 1))
                : nil
            let next: String? = location < nsText.length
                ? nsText.substring(with: NSRange(location: location, length: 1))
                : nil
            let customPairs = [preferences.customAutoClosePair1,
                               preferences.customAutoClosePair2,
                               preferences.customAutoClosePair3]

            // Skip over an existing auto-close closer instead of inserting a
            // duplicate (e.g. typing " before the final " in "abc").
            if preferences.autoCloseBrackets,
               let next,
               replacement == next,
               Self.isAutoCloseCloser(replacement, customPairs: customPairs) {
                textView.setSelectedRange(
                    NSRange(location: location + (next as NSString).length, length: 0))
                return false
            }

            if preferences.autoCloseBrackets,
               let pair = Self.autoClosePair(for: replacement, customPairs: customPairs),
               Self.shouldAutoClose(opener: pair.opener,
                                    closer: pair.closer,
                                    previous: previous,
                                    next: next) {
                isInsertingAutoClose = true
                textView.insertText(pair.opener + pair.closer,
                                    replacementRange: affectedCharRange)
                isInsertingAutoClose = false
                textView.setSelectedRange(
                    NSRange(location: affectedCharRange.location + pair.opener.utf16.count,
                            length: 0))
                return false
            }

            if preferences.autoCloseTags,
               replacement == ">",
               let language = boundDoc.flatMap({ Language(rawValue: $0.language) }),
               language == .html || language == .xml {
                var lineStart = 0
                nsText.getLineStart(&lineStart, end: nil, contentsEnd: nil,
                                    for: NSRange(location: location, length: 0))
                let linePrefix = nsText.substring(
                    with: NSRange(location: lineStart, length: location - lineStart))
                if let suffix = Self.autoCloseTagSuffix(beforeCaret: linePrefix) {
                    isInsertingAutoClose = true
                    textView.insertText(">" + suffix, replacementRange: affectedCharRange)
                    isInsertingAutoClose = false
                    textView.setSelectedRange(
                        NSRange(location: affectedCharRange.location + 1, length: 0))
                    return false
                }
            }
        }

        // Remember the post-edit range so textDidChange can re-tokenize only
        // the touched line band instead of the whole document.
        pendingEditRange = NSRange(location: affectedCharRange.location,
                                   length: (replacementString ?? "").utf16.count)
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard let doc = tabStore.selectedDocument, let editor = editorContainer else { return }
        let editedRange = pendingEditRange
        pendingEditRange = nil
        // NSTextView wrote straight into doc.textStorage; dirty state is
        // derived from that buffer, so only the affected tab dots need
        // refreshing. No reload: that used to rebuild every tab button and
        // compare every document's full text on each keystroke.
        refreshDirtyIndicators()
        updateStatusBar()
        // The model notice republished below is tagged with the edited range,
        // which makes this controller's own observer return before it posts
        // DocumentModifiedDidChange — the one notice that drives
        // updateWindowTitle. Refresh the window's native edited marker here so
        // the first keystroke flips it instead of waiting for a save or a
        // programmatic edit.
        updateWindowTitle()
        applySyntaxHighlighting(to: editor,
                                for: doc,
                                editedRange: editedRange,
                                forceReset: editedRange == nil)
        // Republish the model's own change notice so observers (find counts)
        // see typing through the same path as programmatic replace/line edits.
        // Tagging it with the edited range lets this controller's own observer
        // recognise the already-handled incremental path instead of repeating
        // the highlight and UI refresh.
        var userInfo: [AnyHashable: Any] = [:]
        if let editedRange {
            userInfo["editedRange"] = NSValue(range: editedRange)
        }
        NotificationCenter.default.post(name: DocumentModel.textDidChangeNotification,
                                        object: doc,
                                        userInfo: userInfo)
        refreshWordCompletion()
        refreshCallTip()
    }
}
