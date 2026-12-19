import Foundation
enum LineCommandOps {

    /// Applies `transform` to the selection when it is non-empty, otherwise to
    /// the whole document, and returns the new text plus a selection that
    /// covers the transformed slice (or the clamped original caret).
    static func applying(_ transform: (String) -> String,
                         text: String,
                         selection: NSRange) -> (text: String, selection: NSRange) {
        let sourceText = text as NSString
        let clamped = HashCommandOps.clampedSelection(selection, in: sourceText.length)
        guard clamped.length > 0 else {
            return (transform(text), clamped)
        }
        let replacement = transform(sourceText.substring(with: clamped))
        let newText = sourceText.replacingCharacters(in: clamped, with: replacement)
        return (newText, NSRange(location: clamped.location,
                                 length: (replacement as NSString).length))
    }
}

/// Implementations of the bookmark commands.
///
/// They operate on a ``BookmarkModel`` so line validation and wrap-around match
/// the rest of the bookmark layer. Navigation commands never modify text; the
/// bookmarked-line operations delegate to ``BookmarkLineOps`` for text and
/// bookmark changes.
