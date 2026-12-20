import AppKit
import HexpadKit

extension FindBar {

    func setupObservers() {
        // Observe tab selection changes. Must listen to specific names only:
        // forName: nil catches every notification, including the selection-change
        // notifications performFind itself triggers, causing re-entrant performFind
        // recursion and a stack-overflow crash.
        tabSelectionObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.selectionScope = nil
            self?.lastSelectedMatchRange = nil
            self?.performFind()
        }

        // Observe document text changes. Programmatic edits post this from
        // DocumentModel; typing is forwarded by MainWindowController's text
        // view delegate, so the count and highlights stay live either way.
        documentChangeObserver = NotificationCenter.default.addObserver(
            forName: DocumentModel.textDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // A hidden bar has nothing to display, and show() re-runs the
            // search when reopened. Skip the search/highlight work entirely so
            // typing in a document does not pay for an invisible find bar.
            guard let self, isVisible, !isFinding else { return }
            isFinding = true
            defer { isFinding = false }
            // Recompute counts without stealing the caret: the user is mid-edit.
            // Large documents debounce the full pass; small ones stay instant.
            performFind(select: false, debounce: true)
        }
    }

    // Enter/Shift+Enter while the search FIELD has focus are consumed by its
    // field editor (NSTextView), which consults this delegate BEFORE inserting
    // a newline — keyDown on the bar never sees them in that focus state.
    // This is the only reliable Enter hook for the typed-into case.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitSearchHistory()
            if textView.window?.currentEvent?.modifierFlags.contains(.shift) == true {
                findPrevious()
            } else {
                findNext()
            }
            return true
        }
        // Up/Down browse recent queries while the field is empty; once cycling
        // has started they keep moving through history. Any text edit resets it.
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            if searchField.stringValue.isEmpty || historyIndex != nil {
                moveInHistory(up: true)
                return true
            }
            return false
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            if searchField.stringValue.isEmpty || historyIndex != nil {
                moveInHistory(up: false)
                return true
            }
            return false
        }
        // Escape arrives here as cancelOperation, the same field-editor path as
        // Enter. Declining it lets NSSearchField clear the query and leave the
        // bar open, so close the bar instead.
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            hide()
            return true
        }
        return false
    }

    func controlTextDidChange(_ obj: Notification) {
        // NSSearchField's action alone is not fired for every keystroke, so
        // hook the field editor for live counts and highlights while typing.
        // Large buffers wait for a 150ms pause; small ones update immediately.
        historyIndex = nil
        performFind(debounce: true)
    }
}
