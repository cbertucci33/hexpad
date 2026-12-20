import AppKit
import HexpadKit

extension MultiCaretTextView {

    // MARK: - Caret rendering

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        guard flag else { return }
        let caretColor = insertionPointColor ?? color
        switch caretStyle {
        case .line:
            var lineRect = rect
            lineRect.size.width = CGFloat(min(max(1, caretWidth), 3))
            caretColor.setFill()
            lineRect.fill()
        case .block:
            let blockRect = blockCaretRect(at: selectedRange().location,
                                           lineHeight: rect.height,
                                           fallbackX: rect.minX,
                                           fallbackY: rect.minY)
            caretColor.withAlphaComponent(0.35).setFill()
            blockRect.fill()
        }
    }

    /// Rect for a block caret covering the character under `characterIndex`.
    private func blockCaretRect(at characterIndex: Int,
                                lineHeight: CGFloat,
                                fallbackX: CGFloat,
                                fallbackY: CGFloat) -> NSRect {
        let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: bodyFont]).width
        let fallback = NSRect(x: fallbackX, y: fallbackY, width: max(spaceWidth, 1), height: lineHeight)

        guard let layoutManager, let textContainer else { return fallback }
        let length = (string as NSString).length
        let index = min(max(0, characterIndex), length)
        let origin = textContainerOrigin

        if index >= length {
            if let extraContainer = layoutManager.extraLineFragmentTextContainer,
               extraContainer === textContainer {
                let fragment = layoutManager.extraLineFragmentRect
                let fragmentHeight = fragment.height > 0 ? fragment.height : lineHeight
                return NSRect(x: origin.x + fragment.minX,
                              y: origin.y + fragment.minY,
                              width: max(spaceWidth, 1),
                              height: fragmentHeight)
            }
            return fallback
        }

        let text = string as NSString
        let character = text.character(at: index)
        if character == 0x0A || character == 0x0D {
            return NSRect(x: fallbackX, y: fallbackY, width: max(spaceWidth, 1), height: lineHeight)
        }

        let glyphIndex = layoutManager.glyphIndexForCharacter(at: index)
        let loc = layoutManager.location(forGlyphAt: glyphIndex)
        var width = spaceWidth
        if glyphIndex + 1 < layoutManager.numberOfGlyphs {
            let nextLoc = layoutManager.location(forGlyphAt: glyphIndex + 1)
            let delta = nextLoc.x - loc.x
            if delta > 0 { width = delta }
        } else {
            let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let delta = used.maxX - loc.x
            if delta > 0 { width = delta }
        }

        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1),
                                                   in: textContainer)
        if glyphRect.height > 0 {
            return NSRect(x: fallbackX, y: origin.y + glyphRect.minY, width: max(width, 1), height: glyphRect.height)
        }
        return NSRect(x: fallbackX, y: fallbackY, width: max(width, 1), height: lineHeight)
    }

    // MARK: - Extra-caret rendering

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawAdditionalCarets()
        guard showsWhitespace || showsEOL || showsIndentGuide
                || showsControlCharacters || showsWrapSymbol else { return }
        drawSymbols(in: dirtyRect)
    }

    private func drawAdditionalCarets() {
        guard let host else { return }

        let state = host.multiCaretState
        guard state.count > 1 else { return }

        let selectionColor = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.22)
        let caretColor = insertionPointColor ?? .textColor
        let fillColor = (caretStyle == .block) ? caretColor.withAlphaComponent(0.35) : caretColor

        for caret in state.carets.dropFirst() {
            if caret.length > 0 {
                selectionColor.setFill()
                for rect in selectionRects(for: caret) {
                    rect.fill()
                }
            }
            guard let rect = caretRect(at: caret.location) else { continue }
            fillColor.setFill()
            rect.fill()
        }
    }

    /// Rect for the insertion point at `characterIndex`, in view coordinates.
    private func caretRect(at characterIndex: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }

        let length = (string as NSString).length
        let index = min(max(0, characterIndex), length)
        let origin = textContainerOrigin
        let width = CGFloat(min(max(1, caretWidth), 3))

        // End of document: TextKit exposes an extra line fragment for the empty
        // line after a trailing newline and for an empty document.
        if index >= length,
           let extraContainer = layoutManager.extraLineFragmentTextContainer,
           extraContainer === textContainer {
            return extraFragmentCaretRect(origin: origin, width: width,
                                          layoutManager: layoutManager)
        }

        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else {
            return emptyCaretRect(origin: origin, width: width,
                                  padding: textContainer.lineFragmentPadding)
        }

        let glyphIndex = index < length
            ? layoutManager.glyphIndexForCharacter(at: index)
            : glyphCount - 1
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        let caretX = index < length
            ? layoutManager.location(forGlyphAt: glyphIndex).x
            : layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil).maxX

        if caretStyle == .block {
            return blockCaretRect(at: index,
                                  lineHeight: max(fragment.height, 1),
                                  fallbackX: origin.x + caretX,
                                  fallbackY: origin.y + fragment.minY)
        }
        return NSRect(x: origin.x + caretX,
                      y: origin.y + fragment.minY,
                      width: width,
                      height: max(fragment.height, 1))
    }

    /// Caret rect for the empty line after the last newline (or an empty
    /// document), where TextKit exposes an extra line fragment.
    private func extraFragmentCaretRect(origin: NSPoint, width: CGFloat,
                                        layoutManager: NSLayoutManager) -> NSRect {
        let fragment = layoutManager.extraLineFragmentRect
        let fragmentHeight = max(fragment.height, 1)
        if caretStyle == .block {
            let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize,
                                                                weight: .regular)
            let spaceWidth = (" " as NSString).size(withAttributes: [.font: bodyFont]).width
            return NSRect(x: origin.x + fragment.minX,
                          y: origin.y + fragment.minY,
                          width: max(spaceWidth, 1),
                          height: fragmentHeight)
        }
        return NSRect(x: origin.x + fragment.minX,
                      y: origin.y + fragment.minY,
                      width: width,
                      height: fragmentHeight)
    }

    /// Caret rect before the layout manager has laid out any glyphs.
    private func emptyCaretRect(origin: NSPoint, width: CGFloat, padding: CGFloat) -> NSRect {
        let height = (font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize))
            .boundingRectForFont.height
        if caretStyle == .block {
            let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize,
                                                                weight: .regular)
            let spaceWidth = (" " as NSString).size(withAttributes: [.font: bodyFont]).width
            return NSRect(x: origin.x + padding,
                          y: origin.y,
                          width: max(spaceWidth, 1),
                          height: max(height, 1))
        }
        return NSRect(x: origin.x + padding,
                      y: origin.y,
                      width: width,
                      height: max(height, 1))
    }

    /// Rects covering a non-primary selection, in view coordinates.
    private func selectionRects(for characterRange: NSRange) -> [NSRect] {
        guard let layoutManager, let textContainer else { return [] }

        let length = (string as NSString).length
        let location = min(max(0, characterRange.location), length)
        let safeRange = NSRange(location: location,
                                length: min(max(0, characterRange.length), length - location))
        guard safeRange.length > 0 else { return [] }

        let glyphRange = layoutManager.glyphRange(forCharacterRange: safeRange,
                                                  actualCharacterRange: nil)
        let origin = textContainerOrigin
        var rects: [NSRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            rects.append(rect.offsetBy(dx: origin.x, dy: origin.y))
        }
        return rects
    }
}
