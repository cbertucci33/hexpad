import AppKit
import HexpadKit

extension LineNumberGutter {

    func numberFont(for textView: NSTextView) -> NSFont {
        // Scale gutter type with editor zoom so rows stay visually 1:1.
        let size = max(8, min(14, (textView.font?.pointSize ?? 13) * 0.75))
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// The logical rows a gutter pass draws, in layout order.
    ///
    /// Shared by drawing and tests so line numbering has one implementation.
    /// Pass `characterRange` to force a range (tests); omit it to use the
    /// text view's visible rect. Pass the editor's cached `lineIndex` from the
    /// draw path — without it this falls back to the old per-fragment
    /// `GutterGeometry` scan so unbound/test callers still work.
    static func rows(in textView: NSTextView,
                     characterRange: NSRange? = nil,
                     lineIndex: LineIndex? = nil) -> [Row] {
        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return [] }

        let glyphRange: NSRange
        if let characterRange {
            let textLength = lineIndex?.textLength ?? textView.textStorage?.length ?? 0
            let location = min(max(0, characterRange.location), textLength)
            let length = min(max(0, characterRange.length), textLength - location)
            let clamped = NSRange(location: location, length: length)
            guard clamped.length > 0 else { return [] }
            glyphRange = layoutManager.glyphRange(forCharacterRange: clamped,
                                                  actualCharacterRange: nil)
        } else {
            glyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect,
                                                  in: container)
        }
        guard glyphRange.length > 0 else { return [] }

        // Only the fallback path reads the buffer; the normal draw path maps
        // each fragment through the cached index.
        let fallbackText = lineIndex == nil ? textView.string : ""
        var rows: [Row] = []
        var lastDrawnLine = -1
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { fragmentRect, _, _, fragmentCharRange, _ in
            let line: Int
            if let lineIndex {
                line = lineIndex.line(of: fragmentCharRange.location)
            } else {
                line = GutterGeometry.logicalLine(of: fragmentCharRange.location,
                                                  in: fallbackText)
            }
            guard line != lastDrawnLine else { return } // wrapped visual line: draw once
            lastDrawnLine = line
            rows.append(Row(line: line, topY: fragmentRect.minY, height: fragmentRect.height))
        }
        return rows
    }

    /// Draws a right-aligned number + tick at the left edge of a line's actual
    /// layout rect. Converts text-view (flipped) Y to this view's geometry.
    func drawNumber(_ string: String, atTopY topY: CGFloat, height: CGFloat,
                    textView: NSTextView, attributes: [NSAttributedString.Key: Any]) {
        let size = string.size(withAttributes: attributes)
        let originY = GutterGeometry.rowOriginY(textViewHeight: textView.bounds.height,
                                          lineHeight: height,
                                          rowHeight: size.height,
                                          viewHeight: bounds.height,
                                          flipped: textView.isFlipped,
                                          topY: topY,
                                          scrollOffsetY: scrollOffsetY)
        let originX = bounds.width - size.width - 6
        string.draw(at: NSPoint(x: originX, y: originY), withAttributes: attributes)

        NSColor.separatorColor.setStroke()
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: bounds.width - 4, y: originY))
        tick.line(to: NSPoint(x: bounds.width, y: originY))
        tick.lineWidth = 1
        tick.stroke()
    }

    /// Draws ▸ (collapsed) or ▾ (expanded) centered in the marker column for a
    /// row. The triangle is a path rather than text so it stays crisp at every
    /// zoom level.
    func drawMarker(_ marker: FoldMarkerState, atTopY topY: CGFloat,
                    height: CGFloat, textView: NSTextView) {
        let side = max(5, min(9, numberFont(for: textView).pointSize))
        let rowTop = bounds.height - (topY - scrollOffsetY) - height
        let midY = rowTop + height / 2
        let centerX = Self.markerColumnWidth / 2

        let path = NSBezierPath()
        switch marker {
        case .collapsed: // ▸ pointing at the code
            let top = NSPoint(x: centerX - side * 0.3, y: midY + side / 2)
            let bottom = NSPoint(x: centerX - side * 0.3, y: midY - side / 2)
            let tip = NSPoint(x: centerX + side * 0.4, y: midY)
            path.move(to: top)
            path.line(to: bottom)
            path.line(to: tip)
        case .expanded: // ▾ pointing down at the hidden range
            let left = NSPoint(x: centerX - side / 2, y: midY + side * 0.3)
            let right = NSPoint(x: centerX + side / 2, y: midY + side * 0.3)
            let tip = NSPoint(x: centerX, y: midY - side * 0.4)
            path.move(to: left)
            path.line(to: right)
            path.line(to: tip)
        }
        path.close()
        NSColor.secondaryLabelColor.setFill()
        path.fill()
    }

    /// Draws a filled circle in the bookmark margin for a bookmarked row.
    ///
    /// Notepad++ marks bookmarks with a blue dot; the circle is a path rather
    /// than a glyph so it stays crisp at every zoom level, matching the fold
    /// triangle above.
    func drawBookmark(atTopY topY: CGFloat, height: CGFloat, textView: NSTextView) {
        let diameter = max(5, min(9, numberFont(for: textView).pointSize))
        let rowTop = bounds.height - (topY - scrollOffsetY) - height
        let midY = rowTop + height / 2
        let centerX = Self.markerColumnWidth + Self.bookmarkColumnWidth / 2
        let rect = NSRect(x: centerX - diameter / 2,
                          y: midY - diameter / 2,
                          width: diameter,
                          height: diameter)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(ovalIn: rect).fill()
    }

    /// Draws the unhide symbol for a hidden line range: three small dots in the
    /// trailing half of the marker column, leaving the fold triangle's centre
    /// free on lines that are also foldable. Clicking it unhides the range.
    func drawHiddenRangeMarker(atTopY topY: CGFloat, height: CGFloat,
                               textView: NSTextView) {
        let diameter = max(1.5, min(2.5, numberFont(for: textView).pointSize * 0.18))
        let rowTop = bounds.height - (topY - scrollOffsetY) - height
        let midY = rowTop + height / 2
        let spacing = diameter + 1.5
        let lastX = Self.markerColumnWidth - diameter - 1
        NSColor.secondaryLabelColor.setFill()
        for step in 0..<3 {
            let dotX = lastX - CGFloat(2 - step) * spacing
            let rect = NSRect(x: dotX, y: midY - diameter / 2,
                              width: diameter, height: diameter)
            NSBezierPath(ovalIn: rect).fill()
        }
    }
}
