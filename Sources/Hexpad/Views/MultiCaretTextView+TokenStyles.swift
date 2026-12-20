import AppKit
import HexpadKit

extension MultiCaretTextView {

    // MARK: - Token styles
    //
    // The five Search > Style commands paint persistent backgrounds. They are
    // temporary attributes with a dedicated key, not text-storage attributes,
    // because the syntax highlighter rewrites the visible band's attributes on
    // every keystroke and the FindBar clears every *background* temporary
    // attribute when it closes. A private key belongs to neither pipeline, and
    // the backgrounds are drawn in drawViewBackground(in:), below the glyphs and
    // below the FindBar's own background highlights.

    /// Temporary-attribute key carrying a style number (1...5).
    static let tokenStyleAttribute = NSAttributedString.Key("HexpadTokenStyle")

    /// Adopts `state` and repaints the styled ranges with the theme palette.
    ///
    /// The temporary attributes are rewritten over the current buffer's full
    /// length, so switching tabs cannot leave another document's ranges behind.
    func applyTokenStyles(_ state: TokenStyleState, theme: Theme) {
        tokenStyleState = state
        tokenStyleColors = TokenStylePalette.colors(for: theme)
        guard let layoutManager else { return }

        let length = (string as NSString).length
        if length > 0 {
            layoutManager.removeTemporaryAttribute(
                Self.tokenStyleAttribute,
                forCharacterRange: NSRange(location: 0, length: length)
            )
        }
        for entry in state.styledRanges {
            guard entry.range.location != NSNotFound, entry.range.length > 0 else { continue }
            let start = min(entry.range.location, length)
            let end = min(entry.range.location + entry.range.length, length)
            guard end > start else { continue }
            layoutManager.addTemporaryAttributes(
                [Self.tokenStyleAttribute: NSNumber(value: entry.style)],
                forCharacterRange: NSRange(location: start, length: end - start)
            )
        }
        needsDisplay = true
    }

    /// Paints the styled backgrounds before the glyphs are drawn.
    /// (NSTextView's drawViewBackgroundInRect: is Swift-renamed to drawBackground(in:).)
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawCurrentLineIndicator(in: rect)
        drawTokenStyleBackgrounds(in: rect)
    }

    /// Paints a subtle band or frame over the line containing the caret.
    /// Only when the selection is collapsed and this view is first responder.
    private func drawCurrentLineIndicator(in dirtyRect: NSRect) {
        guard currentLineIndicator != .none else { return }
        guard window?.firstResponder === self else { return }
        let selection = selectedRange()
        guard selection.length == 0 else { return }
        guard let lineRect = currentLineFragmentRect(forCharacterIndex: selection.location) else { return }

        let band = NSRect(x: bounds.minX,
                          y: lineRect.minY,
                          width: bounds.width,
                          height: lineRect.height)
        guard band.intersects(dirtyRect) else { return }

        switch currentLineIndicator {
        case .none:
            return
        case .highlight:
            NSColor.selectedTextBackgroundColor.withAlphaComponent(0.10).setFill()
            band.fill()
        case .frame:
            let strokeWidth = CGFloat(min(max(1, currentLineFrameWidth), 3))
            let inset = strokeWidth / 2
            let frameRect = band.insetBy(dx: inset, dy: inset)
            guard frameRect.width > 0, frameRect.height > 0 else { return }
            let path = NSBezierPath(roundedRect: frameRect, xRadius: 2, yRadius: 2)
            path.lineWidth = strokeWidth
            NSColor.separatorColor.setStroke()
            path.stroke()
        }
    }

    /// Line-fragment rect (in view coordinates) containing `characterIndex`.
    private func currentLineFragmentRect(forCharacterIndex characterIndex: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        let length = (string as NSString).length
        let index = min(max(0, characterIndex), length)
        let origin = textContainerOrigin

        // Extra line fragment (empty last line / empty document).
        if index >= length,
           let extraContainer = layoutManager.extraLineFragmentTextContainer,
           extraContainer === textContainer {
            let fragment = layoutManager.extraLineFragmentRect
            if fragment.height > 0 {
                return fragment.offsetBy(dx: origin.x, dy: origin.y)
            }
        }

        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else {
            let height = defaultLineHeight()
            return NSRect(x: origin.x, y: origin.y, width: bounds.width, height: height)
        }

        let glyphIndex: Int
        if index < length {
            glyphIndex = layoutManager.glyphIndexForCharacter(at: index)
        } else {
            // End of buffer with no extra line fragment (last char not a newline).
            glyphIndex = max(0, glyphCount - 1)
        }
        var lineGlyphRange = NSRange()
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex,
                                                      effectiveRange: &lineGlyphRange,
                                                      withoutAdditionalLayout: true)
        let height = fragment.height > 0 ? fragment.height : defaultLineHeight()
        return NSRect(x: origin.x + fragment.minX,
                      y: origin.y + fragment.minY,
                      width: fragment.width,
                      height: height)
    }

    private func defaultLineHeight() -> CGFloat {
        let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize,
                                                           weight: .regular)
        return layoutManager?.defaultLineHeight(for: bodyFont)
            ?? ceil(bodyFont.ascender - bodyFont.descender + bodyFont.leading)
    }

    private func drawTokenStyleBackgrounds(in dirtyRect: NSRect) {
        guard !tokenStyleState.isEmpty, !tokenStyleColors.isEmpty,
              let layoutManager, let textContainer else { return }

        let length = (string as NSString).length
        guard length > 0 else { return }

        let origin = textContainerOrigin
        let containerDirty = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: containerDirty,
                                                     in: textContainer)
        guard visibleGlyphs.length > 0 else { return }
        let visibleChars = layoutManager.characterRange(forGlyphRange: visibleGlyphs,
                                                       actualGlyphRange: nil)
        let bufferRange = NSRange(location: 0, length: length)

        // Read the same temporary attributes the rest of the editor can inspect,
        // so the drawn layer can never disagree with the stored marks.
        var index = visibleChars.location
        while index < visibleChars.location + visibleChars.length {
            var effective = NSRange(location: index, length: 1)
            let value = layoutManager.temporaryAttribute(
                Self.tokenStyleAttribute,
                atCharacterIndex: index,
                effectiveRange: &effective
            )
            let effectiveLength = max(1, effective.length)
            if let number = value as? NSNumber {
                let style = number.intValue
                let clipped = NSIntersectionRange(effective, bufferRange)
                if clipped.length > 0,
                   style >= 1, style <= tokenStyleColors.count {
                    fillTokenStyleBackground(color: tokenStyleColors[style - 1],
                                             for: clipped)
                }
            }
            index += effectiveLength
        }
    }

    private func fillTokenStyleBackground(color: NSColor, for characterRange: NSRange) {
        guard let layoutManager, let textContainer else { return }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange,
                                                  actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return }
        let origin = textContainerOrigin
        color.setFill()
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            rect.offsetBy(dx: origin.x, dy: origin.y).fill()
        }
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result, currentLineIndicator != .none { needsDisplay = true }
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result, currentLineIndicator != .none { needsDisplay = true }
        return result
    }

    override func setSelectedRanges(_ ranges: [NSValue],
                                    affinity: NSSelectionAffinity,
                                    stillSelecting stillSelectingFlag: Bool) {
        let old = selectedRange()
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        if currentLineIndicator != .none {
            let new = selectedRange()
            if old.location != new.location || old.length != new.length {
                needsDisplay = true
            }
        }
    }
}
