import AppKit

extension FindBar {

    // MARK: - Match highlighting

    /// Paints every stored match with a temporary background attribute.
    /// Temporary attributes belong to the layout manager, not the document, so
    /// they are never saved and never pollute undo/syntax colouring. The match
    /// list is capped (see ``maximumMatchCount``), so this stays bounded even
    /// for a one-character query.
    func applyHighlights() {
        guard isVisible,
              let textView = editorContainer?.textView,
              let layoutManager = textView.layoutManager else {
            clearHighlights()
            return
        }
        clearHighlights()
        let length = (textView.string as NSString).length
        guard length > 0 else { return }

        let color = NSColor.findHighlightColor.withAlphaComponent(0.25)
        var painted: [NSRange] = []
        for match in allMatches where match.range.length > 0 {
            guard match.range.location != NSNotFound,
                  match.range.location + match.range.length <= length else { continue }
            layoutManager.addTemporaryAttributes(
                [.backgroundColor: color, Self.highlightAttribute: NSNumber(value: 1)],
                forCharacterRange: match.range)
            painted.append(match.range)
        }
        if !painted.isEmpty {
            paintedRangesByLayoutManager[ObjectIdentifier(layoutManager)] = painted
        }
    }

    /// Removes only the ranges this bar painted, identified by its private
    /// attribute key. A whole-buffer .backgroundColor sweep would also clear the
    /// incremental search bar's highlights (SMELL-3).
    func clearHighlights() {
        // Temporary attributes live on each pane's layout manager, so the
        // unfocused split group keeps stale match highlights unless it is
        // cleared too.
        for textView in allEditorTextViews() {
            guard let layoutManager = textView.layoutManager,
                  let painted = paintedRangesByLayoutManager[ObjectIdentifier(layoutManager)] else {
                continue
            }
            for range in painted {
                removeOwnHighlight(in: range, layoutManager: layoutManager)
            }
        }
        paintedRangesByLayoutManager.removeAll()
    }

    /// Drops this bar's marker from `range`. When the incremental search bar
    /// also owns the run, its background stays painted and only our marker is
    /// removed; the last surface to clear then removes the background.
    private func removeOwnHighlight(in range: NSRange, layoutManager: NSLayoutManager) {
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
            let otherOwns = layoutManager.temporaryAttribute(
                IncrementalSearchBar.highlightAttribute,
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

    /// Every editor text view in this window, covering both split groups. Falls
    /// back to the injected editor when the bar is not in a window (tests).
    private func allEditorTextViews() -> [NSTextView] {
        var found: [NSTextView] = []
        func collect(_ view: NSView) {
            if let editor = view as? EditorContainer {
                found.append(editor.textView)
                return
            }
            view.subviews.forEach(collect)
        }
        if let root = window?.contentView {
            collect(root)
        }
        if found.isEmpty, let textView = editorContainer?.textView {
            found.append(textView)
        }
        return found
    }
}
