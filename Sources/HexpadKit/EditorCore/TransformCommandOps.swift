import Foundation

/// Applies a pure text transform to the selection, or to the whole document
/// when the selection is empty.
enum TransformCommandOps {

    /// Runs `transform` over the selected substring and replaces it in place.
    ///
    /// With a non-empty selection the replacement is returned with a selection
    /// covering it. With a caret the whole document is transformed and the
    /// caret lands at the end. A `nil` transform result leaves the input
    /// untouched.
    static func apply(_ transform: (String) -> String?,
                      text: String,
                      selection: NSRange) -> (text: String, selection: NSRange) {
        let source = text as NSString
        let clamped = HashCommandOps.clampedSelection(selection, in: source.length)
        if clamped.length > 0 {
            guard let transformed = transform(source.substring(with: clamped)) else {
                return (text, selection)
            }
            let newText = source.replacingCharacters(in: clamped, with: transformed)
            let length = (transformed as NSString).length
            return (newText, NSRange(location: clamped.location, length: length))
        }
        guard let transformed = transform(text) else { return (text, selection) }
        return (transformed, NSRange(location: (transformed as NSString).length, length: 0))
    }
}
