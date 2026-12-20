import AppKit
import HexpadKit

extension MultiCaretTextView {

    // MARK: - Mouse gestures

    override func mouseDown(with event: NSEvent) {
        guard let host else {
            super.mouseDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let point = convert(event.locationInWindow, from: nil)

        // Option-drag is the macOS column-selection gesture. Handle it before
        // the text view's own selection tracking so the drag can build a
        // rectangle instead of a linear selection.
        if flags.contains(.option) {
            window?.makeFirstResponder(self)
            let index = characterIndexForInsertion(at: point)
            isColumnSelecting = true
            host.beginColumnSelection(atCharacterIndex: index)
            return
        }

        // Cmd-click is the additional-caret gesture. On macOS the platform
        // already owns Option for column selection, so Cmd is the conflict-free
        // conventional choice.
        if flags.contains(.command) {
            window?.makeFirstResponder(self)
            host.placeAdditionalCaret(atCharacterIndex: characterIndexForInsertion(at: point))
            return
        }

        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let host, isColumnSelecting else {
            super.mouseDragged(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        host.updateColumnSelection(toCharacterIndex: characterIndexForInsertion(at: point))
    }

    override func mouseUp(with event: NSEvent) {
        let wasColumnSelecting = isColumnSelecting
        isColumnSelecting = false
        host?.endColumnSelection()
        if !wasColumnSelecting {
            super.mouseUp(with: event)
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Esc collapses the extra carets before any completion/cancel handling.
        if event.keyCode == 53, let host, host.multiCaretState.count > 1 {
            host.collapseMultiCaret()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let host, host.multiCaretState.count > 1 {
            host.collapseMultiCaret()
            return
        }
        super.cancelOperation(sender)
    }

    // MARK: - Editing

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let insertion: String
        if let attributed = string as? NSAttributedString {
            insertion = attributed.string
        } else if let plain = string as? String {
            insertion = plain
        } else {
            insertion = "\(string)"
        }

        if isOverwriteMode, Self.isSingleTypedCharacter(insertion) {
            if let host, host.multiCaretState.count > 1 {
                host.applyMultiCaretOverwrite(insertion)
                return
            }
            if let overwrite = overwriteRange(forReplacementRange: replacementRange) {
                super.insertText(string, replacementRange: overwrite)
                return
            }
        }

        guard let host, host.multiCaretState.count > 1 else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }

        guard !insertion.isEmpty else { return }
        host.applyMultiCaretInsertion(insertion)
    }

    /// Overwrite applies to one typed character. A paste, a tab or a newline
    /// goes through the normal insertion path instead of replacing text.
    private static func isSingleTypedCharacter(_ insertion: String) -> Bool {
        guard insertion.count == 1 else { return false }
        return !insertion.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
    }

    /// The range a single typed character should replace: the composed
    /// character under a zero-length caret, unless the caret sits on a line
    /// ending or at the end of the buffer (typing there appends).
    ///
    /// Returns `nil` when the normal insertion path should run, which also
    /// covers typing over a non-empty selection.
    private func overwriteRange(forReplacementRange replacementRange: NSRange) -> NSRange? {
        guard let storage = textStorage else { return nil }
        let selection = selectedRange
        let range: NSRange
        if replacementRange.location == NSNotFound {
            range = selection
        } else {
            // Only a plain caret qualifies: an explicit replacement range from
            // an input method must not swallow the character after it.
            guard replacementRange.length == 0, replacementRange == selection else {
                return nil
            }
            range = replacementRange
        }
        guard range.length == 0, range.location < storage.length else { return nil }

        let text = storage.string as NSString
        let unit = text.character(at: range.location)
        guard unit != 10, unit != 13 else { return nil }
        return text.rangeOfComposedCharacterSequence(at: range.location)
    }

    override func deleteBackward(_ sender: Any?) {
        guard let host, host.multiCaretState.count > 1 else {
            super.deleteBackward(sender)
            return
        }
        host.applyMultiCaretDeletion(forward: false)
    }

    override func deleteForward(_ sender: Any?) {
        guard let host, host.multiCaretState.count > 1 else {
            super.deleteForward(sender)
            return
        }
        host.applyMultiCaretDeletion(forward: true)
    }

    override func paste(_ sender: Any?) {
        guard let host, host.multiCaretState.count > 1 else {
            super.paste(sender)
            return
        }
        guard let string = NSPasteboard.general.string(forType: .string) else {
            super.paste(sender)
            return
        }
        host.applyMultiCaretInsertion(string)
    }
}
