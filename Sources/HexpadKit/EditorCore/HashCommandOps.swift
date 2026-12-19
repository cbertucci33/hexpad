import Foundation
enum HashCommandOps {

    /// Inserts `digest(source)` at the caret, where `source` is the selection
    /// when non-empty and the whole document otherwise.
    ///
    /// The selection is not replaced, matching the app's original Tools
    /// behavior: the digest lands at the selection's start and the caret moves
    /// after it. Out-of-range or missing selections fall back to the whole
    /// buffer and a caret clamped to the buffer end.
    static func insert(_ digest: (String) -> String,
                       text: String,
                       selection: NSRange) -> (text: String, selection: NSRange) {
        let sourceText = text as NSString
        let clamped = clampedSelection(selection, in: sourceText.length)
        let source = clamped.length > 0
            ? sourceText.substring(with: clamped)
            : text
        return insertAtCaret(digest(source), text: text, selection: selection)
    }

    /// Inserts `insertion` at the selection's start without deleting anything.
    static func insertAtCaret(_ insertion: String,
                              text: String,
                              selection: NSRange) -> (text: String, selection: NSRange) {
        let sourceText = text as NSString
        let caret = clampedSelection(selection, in: sourceText.length).location
        let newText = sourceText.replacingCharacters(in: NSRange(location: caret, length: 0),
                                             with: insertion)
        let end = caret + (insertion as NSString).length
        return (newText, NSRange(location: end, length: 0))
    }

    /// Clamps a selection to `length`, preserving an empty caret.
    ///
    /// A missing or out-of-range selection is treated as a caret at the
    /// clamped location, which makes callers fall back to the whole buffer.
    static func clampedSelection(_ selection: NSRange, in length: Int) -> NSRange {
        guard selection.location != NSNotFound,
              selection.location >= 0,
              selection.location <= length,
              selection.length >= 0,
              selection.length <= length - selection.location else {
            let location = selection.location == NSNotFound
                ? length
                : min(max(0, selection.location), length)
            return NSRange(location: location, length: 0)
        }
        return selection
    }
}

/// Shared helper for the bulk Line Ops commands.
