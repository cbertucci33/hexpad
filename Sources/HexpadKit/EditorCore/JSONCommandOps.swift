import Foundation

enum JSONCommandOps {

    /// Formats the selection or the whole document as pretty-printed JSON.
    ///
    /// Invalid JSON leaves the text and selection unchanged.
    static func format(text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        applying(JSONTools.format, text: text, selection: selection)
    }

    /// Minifies the selection or the whole document as compact JSON.
    ///
    /// Invalid JSON leaves the text and selection unchanged.
    static func minify(text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        applying(JSONTools.minify, text: text, selection: selection)
    }

    /// Applies `transform` to the selection when it is non-empty, otherwise to
    /// the whole document.
    ///
    /// A non-empty selection is replaced by the transformed text and the
    /// replacement is selected. An empty selection replaces the whole document
    /// and places the caret at the end. When `transform` returns `nil` (invalid
    /// input), the original text and selection are returned unchanged.
    static func applying(_ transform: (String) -> String?,
                         text: String,
                         selection: NSRange) -> (text: String, selection: NSRange) {
        let sourceText = text as NSString
        let clamped = HashCommandOps.clampedSelection(selection, in: sourceText.length)
        if clamped.length > 0 {
            let source = sourceText.substring(with: clamped)
            guard let replacement = transform(source) else {
                return (text, clamped)
            }
            let newText = sourceText.replacingCharacters(in: clamped, with: replacement)
            let newSelection = NSRange(location: clamped.location,
                                       length: (replacement as NSString).length)
            return (newText, newSelection)
        }

        guard let replacement = transform(text) else {
            return (text, clamped)
        }
        let end = (replacement as NSString).length
        return (replacement, NSRange(location: end, length: 0))
    }
}
