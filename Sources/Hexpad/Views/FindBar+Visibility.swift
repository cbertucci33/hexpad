import AppKit

extension FindBar {

    // Single source of truth for visibility. The view stays in its parent
    // hierarchy the whole time; show()/hide() only flip the custom flag and
    // AppKit's isHidden together so they can never diverge. There is no
    // removeFromSuperview(): toggling is an infinite loop of add/remove, which
    // is what made Cmd+F die after the first close (nothing re-added the view).
    /// Default entry point (Find All and direct callers): reopens in whichever
    /// mode the bar was last showing.
    func show() {
        show(replaceMode: isReplaceMode)
    }

    /// Search > Find and the toolbar Find button: query-only.
    func showFind() {
        show(replaceMode: false)
    }

    /// Toolbar Replace: query plus the replacement field.
    func showReplace() {
        show(replaceMode: true)
    }

    private func show(replaceMode: Bool) {
        isReplaceMode = replaceMode
        setReplaceControlsHidden(!replaceMode)
        isVisible = true
        isHidden = false
        selectionScope = nil
        lastSelectedMatchRange = nil
        historyIndex = nil
        // A fresh editor selection always wins: reopening Find after a previous
        // search must search the selected text, not the old query (Notepad++
        // behaviour). With no selection, keep the field's previous query, or
        // fall back to the newest history entry when the field is empty.
        if let editor = editorContainer,
           editor.textView.selectedRange.length > 0 {
            let selected = (editor.textView.string as NSString)
                .substring(with: editor.textView.selectedRange)
            searchField.stringValue = selected
        } else if searchField.stringValue.isEmpty, let last = searchHistory.first {
            searchField.stringValue = last
        }
        if !searchField.stringValue.isEmpty {
            performFind()
        }
        needsLayout = true
    }

    func hide() {
        pendingFindWorkItem?.cancel()
        pendingFindWorkItem = nil
        commitSearchHistory()
        // No match list survives the bar closing: the buffer stays editable
        // while the bar is hidden, and Search > Find Next must not select a
        // range that no longer exists in the document.
        allMatches = []
        currentMatchIndex = 0
        matchesDocumentID = nil
        matchesRevision = -1
        clearHighlights()
        isVisible = false
        isHidden = true
        NotificationCenter.default.post(name: NSNotification.Name("FindBarClosed"), object: nil)
    }

    override func keyDown(with event: NSEvent) {
        let chars = event.characters ?? ""
        if chars == "\r" {
            // Enter: advance to next match (Shift+Enter handled by the branch below).
            if event.modifierFlags.contains(.shift) {
                findPrevious()
            } else {
                findNext()
            }
        } else if chars == "\u{001B}" {
            // Escape key
            hide()
        }
    }

    /// Escape while the search field (or any child) has focus arrives here as
    /// cancelOperation, not as keyDown, because the field editor swallows the
    /// key first. Without this the bar could not be closed by keyboard at all.
    override func cancelOperation(_ sender: Any?) {
        hide()
    }
}
