import AppKit
import HexpadKit

/// Pure minimap geometry. Kept separate from the view so the viewport overlay
/// and the click-to-scroll mapping are unit-testable without a window server.
enum MinimapGeometry {

    /// A viewport covering a tiny fraction of a very long document still needs
    /// to remain visible (and clickable) as a band.
    static let minimumViewportHeight: CGFloat = 4

    /// Height of one logical line's row when the whole document is fitted into
    /// `height`.
    static func rowHeight(lineCount: Int, height: CGFloat) -> CGFloat {
        guard lineCount > 0, height > 0 else { return 0 }
        return height / CGFloat(lineCount)
    }

    /// Rows never grow past this height.
    ///
    /// Fitting the document into the strip is only meaningful while a row is a
    /// thin sliver. A handful of lines fitted into a tall editor would each
    /// become a huge bar that reads as a rendering defect, so a short document
    /// uses the top of the strip and leaves the rest as background.
    static let maximumRowHeight: CGFloat = 3

    /// Height at which the view actually paints a row: the fitted
    /// ``rowHeight(lineCount:height:)`` clamped to ``maximumRowHeight``.
    static func drawnRowHeight(lineCount: Int, height: CGFloat) -> CGFloat {
        min(rowHeight(lineCount: lineCount, height: height), maximumRowHeight)
    }

    /// Normalised position of `y` inside the minimap, clamped to 0...1.
    static func fraction(atY positionY: CGFloat, height: CGFloat) -> CGFloat {
        guard height > 0 else { return 0 }
        return min(max(0, positionY / height), 1)
    }

    /// 0-based line index under a minimap Y position.
    static func lineIndex(atY positionY: CGFloat, lineCount: Int, height: CGFloat) -> Int {
        guard lineCount > 0 else { return 0 }
        let position = fraction(atY: positionY, height: height)
        return min(lineCount - 1, Int(position * CGFloat(lineCount)))
    }

    /// Character index of the first character of the line under `y`.
    /// Reuses ``GutterGeometry`` so minimap clicks and gutter clicks resolve
    /// lines through the same implementation.
    static func characterIndex(atY positionY: CGFloat,
                               text: String,
                               lineCount: Int,
                               height: CGFloat) -> Int {
        let line = lineIndex(atY: positionY, lineCount: lineCount, height: height) + 1
        return GutterGeometry.firstCharIndex(of: line, in: text)
    }

    /// Overlay rectangle for the lines covered by `visibleCharacterRange`.
    ///
    /// Uses logical line numbers (not laid-out pixel heights) so the overlay
    /// and the per-line rows share one coordinate system, including when lines
    /// wrap or folded content changes the layout height.
    ///
    /// `rowHeightOverride` lets the view pass the capped row height it paints
    /// with, so the band always lines up with the rows actually drawn.
    ///
    /// `lineRanges` and `textLength` come from ``MinimapLineModel``; line
    /// numbers are found by binary search, so this is O(log lines) per call
    /// instead of the O(document) scan ``GutterGeometry/logicalLine(of:in:)``
    /// performs.
    static func viewportRect(visibleCharacterRange: NSRange, // swiftlint:disable:this function_parameter_count
                             lineRanges: [NSRange],
                             textLength: Int,
                             lineCount: Int,
                             width: CGFloat,
                             height: CGFloat,
                             rowHeightOverride: CGFloat? = nil) -> NSRect? {
        guard lineCount > 0, height > 0 else { return nil }

        let hasVisibleText = visibleCharacterRange.length > 0 && textLength > 0
        let firstChar = hasVisibleText
            ? min(max(0, visibleCharacterRange.location), textLength - 1)
            : 0
        let lastChar = hasVisibleText
            ? min(max(firstChar, NSMaxRange(visibleCharacterRange) - 1), textLength - 1)
            : 0

        let firstLine = logicalLine(of: firstChar,
                                    lineRanges: lineRanges,
                                    textLength: textLength)
        let lastLine = hasVisibleText
            ? logicalLine(of: lastChar, lineRanges: lineRanges, textLength: textLength)
            : firstLine

        let rowHeight = rowHeightOverride
            ?? self.rowHeight(lineCount: lineCount, height: height)
        let rawHeight = CGFloat(max(1, lastLine - firstLine + 1)) * rowHeight
        let overlayHeight = min(height, max(rawHeight, minimumViewportHeight))
        let rawY = CGFloat(max(0, firstLine - 1)) * rowHeight
        let originY = min(max(0, rawY), max(0, height - overlayHeight))
        return NSRect(x: 0, y: originY, width: width, height: overlayHeight)
    }

    /// 1-based logical line containing `charIndex`, using cached line ranges.
    ///
    /// `lineRanges` holds one content range per line, excluding the LF
    /// terminator (the same representation ``MinimapLineModel`` caches). The
    /// last range starting at or before the offset is that offset's line,
    /// which reproduces `GutterGeometry.logicalLine` exactly:
    ///
    /// - a caret on an LF still belongs to the line the LF terminates;
    /// - a caret one past the LF belongs to the next line;
    /// - positions past the end clamp to the final line.
    static func logicalLine(of charIndex: Int,
                            lineRanges: [NSRange],
                            textLength: Int) -> Int {
        guard !lineRanges.isEmpty, charIndex > 0 else { return 1 }
        let offset = min(charIndex, textLength)
        var low = 0
        var high = lineRanges.count
        while low < high {
            let mid = (low + high) / 2
            if lineRanges[mid].location <= offset {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return max(1, low)
    }

    /// Scroll origin that centres `fraction` of the document in the viewport.
    ///
    /// Centring (rather than top-aligning) makes a minimap drag stable: the
    /// clicked spot stays under the cursor as the overlay follows it.
    static func scrollOriginY(fraction: CGFloat,
                              documentHeight: CGFloat,
                              viewportHeight: CGFloat) -> CGFloat {
        let maxOrigin = max(0, documentHeight - viewportHeight)
        let centered = min(max(0, fraction), 1) * documentHeight - viewportHeight / 2
        return min(max(0, centered), maxOrigin)
    }
}
