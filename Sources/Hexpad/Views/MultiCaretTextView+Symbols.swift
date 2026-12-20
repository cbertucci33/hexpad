import AppKit
import HexpadKit

extension MultiCaretTextView {

    // MARK: - Show Symbol rendering
    //
    // Symbols are drawn after the text in `draw(_:)`, in text-container
    // coordinates, from the glyphs the layout manager already laid out inside
    // the dirty rect. There is no overlay view to keep in scroll sync and no
    // per-keystroke document scan: the work is O(visible glyphs).

    /// Paints space dots, tab arrows, control pictures, end-of-line labels,
    /// wrap markers and indent guides for the glyphs intersecting `dirtyRect`
    /// (view coordinates).
    func drawSymbols(in dirtyRect: NSRect) {
        guard let layoutManager, let textContainer, let storage = textStorage else { return }
        let text = storage.string as NSString
        guard text.length > 0 else { return }

        let origin = textContainerOrigin
        let containerDirty = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerDirty,
                                                  in: textContainer)
        guard glyphRange.length > 0 else { return }

        let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize,
                                                           weight: .regular)
        let foreground = textColor ?? NSColor.secondaryLabelColor
        let context = SymbolRenderContext(
            text: text,
            layoutManager: layoutManager,
            origin: origin,
            dirtyRect: dirtyRect,
            eolFont: NSFont.monospacedSystemFont(ofSize: max(8, bodyFont.pointSize * 0.7),
                                                weight: .regular),
            whitespaceColor: foreground.withAlphaComponent(0.35),
            guideColor: foreground.withAlphaComponent(0.22),
            eolColor: foreground.withAlphaComponent(0.6),
            spaceAdvance: (" " as NSString).size(withAttributes: [.font: bodyFont]).width,
            tabSize: tabSize,
            showsWhitespace: showsWhitespace,
            showsEOL: showsEOL,
            showsIndentGuide: showsIndentGuide,
            showsControlCharacters: showsControlCharacters,
            showsWrapSymbol: showsWrapSymbol)

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { rect, used, _, glyphs, _ in
            let lineCharRange = layoutManager.characterRange(forGlyphRange: glyphs,
                                                             actualGlyphRange: nil)
            guard lineCharRange.length > 0 else { return }
            context.drawLine(lineCharRange: lineCharRange, lineRect: rect, usedRect: used)
        }
    }

    /// Immutable inputs shared by the per-line symbol painters. Bundling them
    /// keeps each helper's parameter list small and the draw closure readable.
    private struct SymbolRenderContext {
        let text: NSString
        let layoutManager: NSLayoutManager
        let origin: NSPoint
        let dirtyRect: NSRect
        let eolFont: NSFont
        let whitespaceColor: NSColor
        let guideColor: NSColor
        let eolColor: NSColor
        let spaceAdvance: CGFloat
        let tabSize: Int
        let showsWhitespace: Bool
        let showsEOL: Bool
        let showsIndentGuide: Bool
        let showsControlCharacters: Bool
        let showsWrapSymbol: Bool

        /// Paints every enabled symbol for one laid-out line fragment.
        func drawLine(lineCharRange: NSRange, lineRect: NSRect, usedRect: NSRect) {
            let ending = lineEnding(for: lineCharRange)
            let content = NSRange(location: lineCharRange.location,
                                  length: ending?.contentLength ?? lineCharRange.length)
            let lineMidY = origin.y + lineRect.midY

            if showsWhitespace {
                drawWhitespace(in: content, lineMidY: lineMidY, usedRect: usedRect)
            }
            if showsControlCharacters {
                drawControlPictures(in: content, lineMidY: lineMidY)
            }
            if showsIndentGuide {
                drawIndentGuides(in: content, lineRect: lineRect, usedRect: usedRect)
            }
            if showsEOL, let ending {
                // The old inline guard returned from the fragment entirely,
                // which also skipped the wrap marker below.
                guard drawEOLLabel(ending, usedRect: usedRect, lineMidY: lineMidY) else { return }
            }
            // A soft-wrapped fragment has no EOL label of its own; place the ⏎
            // marker at the end of its used width when the logical line keeps
            // going in the next fragment.
            if showsWrapSymbol,
               MultiCaretTextView.isSoftWrappedFragment(charRange: lineCharRange, text: text) {
                drawWrapSymbol(usedRect: usedRect, lineMidY: lineMidY)
            }
        }

        // MARK: Whitespace

        private func drawWhitespace(in content: NSRange, lineMidY: CGFloat, usedRect: NSRect) {
            guard content.length > 0 else { return }
            for index in content.location..<content.upperBound {
                let unit = text.character(at: index)
                if unit == 0x20 {
                    drawSpace(at: index, lineMidY: lineMidY)
                } else if unit == 0x09 {
                    drawTab(at: index, in: content, lineMidY: lineMidY, usedRect: usedRect)
                }
            }
        }

        private func drawSpace(at index: Int, lineMidY: CGFloat) {
            guard let startX = glyphStartX(at: index) else { return }
            let diameter: CGFloat = 2
            let dot = NSRect(x: startX + (spaceAdvance - diameter) / 2,
                             y: lineMidY - diameter / 2,
                             width: diameter,
                             height: diameter)
            guard dot.intersects(dirtyRect) else { return }
            whitespaceColor.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }

        private func drawTab(at index: Int, in content: NSRange,
                             lineMidY: CGFloat, usedRect: NSRect) {
            guard let startX = glyphStartX(at: index) else { return }
            let nextX: CGFloat
            if index + 1 < content.upperBound {
                let nextGlyph = layoutManager.glyphIndexForCharacter(at: index + 1)
                nextX = origin.x + layoutManager.location(forGlyphAt: nextGlyph).x
            } else {
                nextX = origin.x + usedRect.maxX
            }
            // A tab at a soft-wrap boundary reports the next visual line's
            // origin; fall back to the used width instead.
            let endX = nextX > startX ? nextX : origin.x + usedRect.maxX
            let tabRect = NSRect(x: startX, y: lineMidY - 4,
                                 width: max(0, endX - startX), height: 8)
            guard tabRect.intersects(dirtyRect) else { return }
            drawTabArrow(fromX: startX, toX: endX, midY: lineMidY)
        }

        private func glyphStartX(at index: Int) -> CGFloat? {
            let glyph = layoutManager.glyphIndexForCharacter(at: index)
            guard glyph < layoutManager.numberOfGlyphs else { return nil }
            return origin.x + layoutManager.location(forGlyphAt: glyph).x
        }

        /// A thin horizontal arrow spanning one tab, Notepad++'s tab glyph.
        private func drawTabArrow(fromX: CGFloat, toX: CGFloat, midY: CGFloat) {
            let start = fromX + 1
            let end = max(start + 1, toX - 1)
            let head = min(3, max(1, (end - start) / 2))

            let path = NSBezierPath()
            path.move(to: NSPoint(x: start, y: midY))
            path.line(to: NSPoint(x: end, y: midY))
            path.move(to: NSPoint(x: end - head, y: midY - head))
            path.line(to: NSPoint(x: end, y: midY))
            path.line(to: NSPoint(x: end - head, y: midY + head))
            path.lineWidth = 1
            whitespaceColor.setStroke()
            path.stroke()
        }

        // MARK: Control pictures

        // C0 controls other than Tab/CR/LF get a Unicode control picture
        // (␀ … ␟), Notepad++'s "Show Non-Printing Characters" equivalent.
        private func drawControlPictures(in content: NSRange, lineMidY: CGFloat) {
            guard content.length > 0 else { return }
            for index in content.location..<content.upperBound {
                guard let picture = MultiCaretTextView.controlPicture(
                    for: text.character(at: index)) else { continue }
                guard let startX = glyphStartX(at: index) else { continue }
                let label = NSAttributedString(
                    string: picture,
                    attributes: [.font: eolFont, .foregroundColor: eolColor])
                let size = label.size()
                let box = NSRect(x: startX, y: lineMidY - size.height / 2 - 1,
                                 width: size.width + 2, height: size.height + 2)
                guard box.intersects(dirtyRect) else { continue }
                label.draw(at: NSPoint(x: box.minX + 1, y: box.minY + 1))
            }
        }

        // MARK: Indent guides

        private func drawIndentGuides(in content: NSRange, lineRect: NSRect, usedRect: NSRect) {
            guard content.length > 0 else { return }
            var leadingLength = 0
            while leadingLength < content.length {
                let unit = text.character(at: content.location + leadingLength)
                guard unit == 0x20 || unit == 0x09 else { break }
                leadingLength += 1
            }
            guard leadingLength > 0 else { return }

            let leadingRange = NSRange(location: content.location, length: leadingLength)
            let leading = text.substring(with: leadingRange)
            let runs = WhitespaceGeometry.columnRuns(forLeadingWhitespace: leading,
                                                    tabSize: tabSize)
            let columns = WhitespaceGeometry.guideColumns(forLeadingWhitespace: leading,
                                                         tabSize: tabSize)
            for column in columns {
                guard let guideX = guideX(forColumn: column,
                                          runs: runs,
                                          leadingRange: leadingRange,
                                          contentUpperBound: content.upperBound,
                                          usedMaxX: usedRect.maxX) else { continue }
                guard guideX >= dirtyRect.minX - 1, guideX <= dirtyRect.maxX + 1 else { continue }
                drawIndentGuide(atX: guideX, lineRect: lineRect)
            }
        }

        private func drawIndentGuide(atX guideX: CGFloat, lineRect: NSRect) {
            let guide = NSBezierPath()
            guide.move(to: NSPoint(x: guideX, y: origin.y + lineRect.minY + 1))
            guide.line(to: NSPoint(x: guideX, y: origin.y + lineRect.maxY - 1))
            guide.lineWidth = 1
            guide.setLineDash([1, 2], count: 2, phase: 0)
            guideColor.setStroke()
            guide.stroke()
        }

        /// X coordinate (view space) of indent guide `column`, interpolated
        /// inside a tab's actual laid-out width so guides align with rendered
        /// glyphs.
        private func guideX(forColumn column: Int,
                            runs: [WhitespaceGeometry.ColumnRun],
                            leadingRange: NSRange,
                            contentUpperBound: Int,
                            usedMaxX: CGFloat) -> CGFloat? {
            guard let runIndex = runs.firstIndex(where: {
                column > $0.startColumn && column <= $0.endColumn
            }) else { return nil }

            let characterIndex = leadingRange.location + runIndex
            let glyph = layoutManager.glyphIndexForCharacter(at: characterIndex)
            guard glyph < layoutManager.numberOfGlyphs else { return nil }
            let startX = layoutManager.location(forGlyphAt: glyph).x

            let endX: CGFloat
            let nextIndex = characterIndex + 1
            if nextIndex < contentUpperBound {
                let nextGlyph = layoutManager.glyphIndexForCharacter(at: nextIndex)
                endX = nextGlyph < layoutManager.numberOfGlyphs
                    ? layoutManager.location(forGlyphAt: nextGlyph).x
                    : usedMaxX
            } else {
                endX = usedMaxX
            }

            let run = runs[runIndex]
            let span = CGFloat(max(run.endColumn - run.startColumn, 1))
            let progress = min(max(CGFloat(column - run.startColumn) / span, 0), 1)
            return origin.x + startX + (endX - startX) * progress
        }

        // MARK: EOL and wrap markers

        /// - Returns: `false` when the label falls outside the dirty rect, so
        ///   the caller can mirror the old early return and skip the wrap mark.
        private func drawEOLLabel(_ ending: (label: String, contentLength: Int),
                                  usedRect: NSRect, lineMidY: CGFloat) -> Bool {
            let label = NSAttributedString(
                string: ending.label,
                attributes: [.font: eolFont, .foregroundColor: eolColor])
            let labelSize = label.size()
            let box = NSRect(x: origin.x + usedRect.maxX + 2,
                             y: lineMidY - 7,
                             width: labelSize.width + 6,
                             height: max(12, labelSize.height + 2))
            guard box.intersects(dirtyRect) else { return false }
            let border = NSBezierPath(roundedRect: box, xRadius: 2, yRadius: 2)
            border.lineWidth = 1
            eolColor.setStroke()
            border.stroke()
            label.draw(at: NSPoint(x: box.minX + 3,
                                   y: box.midY - labelSize.height / 2))
            return true
        }

        private func drawWrapSymbol(usedRect: NSRect, lineMidY: CGFloat) {
            let marker = NSAttributedString(
                string: "⏎",
                attributes: [.font: eolFont, .foregroundColor: eolColor])
            let size = marker.size()
            let box = NSRect(x: origin.x + usedRect.maxX - size.width - 1,
                             y: lineMidY - size.height / 2 - 1,
                             width: size.width + 2, height: size.height + 2)
            guard box.intersects(dirtyRect) else { return }
            marker.draw(at: NSPoint(x: box.minX + 1, y: box.minY + 1))
        }

        // MARK: Line endings

        /// The terminator ending `lineRange`, if this laid-out fragment ends a
        /// logical line. TextKit includes the newline in the fragment's
        /// character range; some layouts leave it just past the range, so both
        /// cases are handled.
        private func lineEnding(for lineRange: NSRange) -> (label: String, contentLength: Int)? {
            if lineRange.length > 0 {
                let last = text.character(at: lineRange.upperBound - 1)
                if last == 10 { // \n
                    if lineRange.length >= 2,
                       text.character(at: lineRange.upperBound - 2) == 13 {
                        return (EOLDetective.crlf, lineRange.length - 2)
                    }
                    return (EOLDetective.lf, lineRange.length - 1)
                }
                if last == 13 {
                    if lineRange.upperBound < text.length,
                       text.character(at: lineRange.upperBound) == 10 {
                        return (EOLDetective.crlf, lineRange.length - 1)
                    }
                    return (EOLDetective.cr, lineRange.length - 1)
                }
            }

            let next = lineRange.upperBound
            guard next < text.length else { return nil }
            let following = text.character(at: next)
            if following == 13 {
                if next + 1 < text.length, text.character(at: next + 1) == 10 {
                    return (EOLDetective.crlf, lineRange.length)
                }
                return (EOLDetective.cr, lineRange.length)
            }
            if following == 10 {
                return (EOLDetective.lf, lineRange.length)
            }
            return nil
        }
    }
}
