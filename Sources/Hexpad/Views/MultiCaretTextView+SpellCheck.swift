import AppKit

extension MultiCaretTextView {
    /// Clears any existing spell-check underlines and applies red underlines to
    /// the given misspelling ranges.
    func applySpellCheckUnderlines(_ ranges: [NSRange]) {
        clearSpellCheckUnderlines()
        guard let layoutManager else { return }
        let length = (string as NSString).length
        guard length > 0 else { return }

        for range in ranges {
            guard range.location != NSNotFound, range.length > 0 else { continue }
            let start = min(range.location, length)
            let end = min(range.location + range.length, length)
            guard end > start else { continue }
            layoutManager.addTemporaryAttributes(
                [
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: NSColor.systemRed
                ],
                forCharacterRange: NSRange(location: start, length: end - start)
            )
        }
    }

    /// Removes spell-check underline temporary attributes over the full buffer.
    func clearSpellCheckUnderlines() {
        guard let layoutManager else { return }
        let length = (string as NSString).length
        guard length > 0 else { return }
        let fullRange = NSRange(location: 0, length: length)
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
    }
}
