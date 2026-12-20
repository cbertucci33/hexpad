import AppKit
import HexpadKit

extension IncrementalSearchBar {

    // MARK: - Highlighting

    /// Paints highlight-all for the visible band only. Temporary attributes are
    /// view state, so a document can be searched without rewriting its text.
    func applyHighlights(in textView: NSTextView) {
        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        let length = textView.textStorage?.length ?? 0
        guard length > 0 else {
            highlightedRange = nil
            return
        }

        let range = visibleCharacterRange(in: textView,
                                          layoutManager: layoutManager,
                                          container: container,
                                          length: length)
        paintHighlights(in: range, layoutManager: layoutManager, length: length)
        highlightedRange = range
    }

    /// Character range currently visible in the clip view, resolved through the
    /// layout manager rather than by guessing a character-per-pixel ratio.
    private func visibleCharacterRange(in textView: NSTextView,
                                       layoutManager: NSLayoutManager,
                                       container: NSTextContainer,
                                       length: Int) -> NSRange {
        let visibleRect = textView.visibleRect
        guard !visibleRect.isEmpty else { return NSRange(location: 0, length: length) }
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: container)
        return layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
    }

    /// Paints the matches intersecting `range`, clamped to that band so a match
    /// spanning the document never makes one paint pass O(document). Matches are
    /// stored in ascending document order (SearchEngine returns them that way),
    /// so a binary search finds the first candidate instead of scanning the
    /// whole list on every band crossing (PERF-3).
    private func paintHighlights(in range: NSRange,
                                 layoutManager: NSLayoutManager,
                                 length: Int) {
        guard range.length > 0 else { return }
        let color = NSColor.findHighlightColor.withAlphaComponent(0.3)
        let bandEnd = range.location + range.length
        var index = firstMatchIndex(intersecting: range)
        while index < matches.count {
            let matchRange = matches[index].range
            if matchRange.location == NSNotFound {
                index += 1
                continue
            }
            // Sorted by location: nothing later can intersect this band either.
            if matchRange.location >= bandEnd { break }
            index += 1
            guard matchRange.length > 0,
                  matchRange.location + matchRange.length <= length else { continue }
            let paintedRange = NSIntersectionRange(matchRange, range)
            guard paintedRange.length > 0 else { continue }
            layoutManager.addTemporaryAttributes(
                [.backgroundColor: color, Self.highlightAttribute: NSNumber(value: 1)],
                forCharacterRange: paintedRange)
        }
    }

    /// Index of the first match whose end reaches `range.location`, i.e. the
    /// first one that can intersect the band. Matches are ascending by location.
    private func firstMatchIndex(intersecting range: NSRange) -> Int {
        var low = 0
        var high = matches.count
        while low < high {
            let mid = low + (high - low) / 2
            let matchRange = matches[mid].range
            let endsBeforeBand = matchRange.location != NSNotFound
                && matchRange.location + matchRange.length < range.location
            if endsBeforeBand {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Repaints only the band that scrolled into view. The contained check skips
    /// pixel-sized scrolls inside the painted band; when the viewport leaves it,
    /// the previous band is dropped and the new one painted, so only one band of
    /// this bar's paint exists at a time.
    func refreshHighlightsForVisibleBand() {
        guard isVisible,
              highlightAllButton?.state == .on,
              !matches.isEmpty,
              let textView = editorRef?.textView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        let length = textView.textStorage?.length ?? 0
        guard length > 0 else {
            clearHighlights()
            return
        }

        let range = visibleCharacterRange(in: textView,
                                          layoutManager: layoutManager,
                                          container: container,
                                          length: length)
        if let painted = highlightedRange,
           painted.location <= range.location,
           range.location + range.length <= painted.location + painted.length {
            return
        }
        // Drop this bar's previous band before repainting the newly visible
        // band, including partial matches left by the previous position. Only
        // our own key's ranges are touched (SMELL-3).
        if let painted = highlightedRange {
            removeOwnHighlights(in: painted, layoutManager: layoutManager)
        }
        paintHighlights(in: range, layoutManager: layoutManager, length: length)
        highlightedRange = range
    }

    func clearHighlights() {
        defer { highlightedRange = nil }
        guard let textView = editorRef?.textView,
              let layoutManager = textView.layoutManager,
              let painted = highlightedRange else { return }
        removeOwnHighlights(in: painted, layoutManager: layoutManager)
    }

    /// Removes this bar's marker from `range` and removes the background only on
    /// runs FindBar does not also own. A shared run keeps its background and
    /// loses just our marker, so either bar's clear cannot wipe the other's paint
    /// (SMELL-3).
    private func removeOwnHighlights(in range: NSRange, layoutManager: NSLayoutManager) {
        guard let textStorage = layoutManager.textStorage else { return }
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: textStorage.length))
        var cursor = clamped.location
        let end = clamped.location + clamped.length
        while cursor < end {
            var ownRange = NSRange(location: cursor, length: 0)
            let owns = layoutManager.temporaryAttribute(Self.highlightAttribute,
                                                        atCharacterIndex: cursor,
                                                        effectiveRange: &ownRange) != nil
            var otherRange = NSRange(location: cursor, length: 0)
            let otherOwns = layoutManager.temporaryAttribute(FindBar.highlightAttribute,
                                                             atCharacterIndex: cursor,
                                                             effectiveRange: &otherRange) != nil

            var step = end - cursor
            if owns, ownRange.length > 0 { step = min(step, ownRange.location + ownRange.length - cursor) }
            if otherOwns, otherRange.length > 0 { step = min(step, otherRange.location + otherRange.length - cursor) }
            let stepRange = NSRange(location: cursor, length: max(1, min(step, end - cursor)))

            if owns {
                layoutManager.removeTemporaryAttribute(Self.highlightAttribute,
                                                       forCharacterRange: stepRange)
                if !otherOwns {
                    layoutManager.removeTemporaryAttribute(.backgroundColor,
                                                           forCharacterRange: stepRange)
                }
            }
            cursor = stepRange.location + stepRange.length
        }
    }
}
