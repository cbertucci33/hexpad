import AppKit
import HexpadKit

extension LineNumberGutter {

    // MARK: - Mouse

    /// Maps a mouse event into the character index it landed on, resolving it
    /// through the text layout. Our bounds are the same height as the clip view
    /// and we sit beside it, so the Y is shifted by the scroll offset to reach
    /// the document-space coordinate the layout manager works in.
    private func characterIndex(for event: NSEvent) -> Int? {
        characterIndex(atViewPoint: convert(event.locationInWindow, from: nil))
    }

    private func characterIndex(atViewPoint point: NSPoint) -> Int? {
        guard let textView, let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return nil }
        let textY = scrollOffsetY + (bounds.height - point.y) // we are non-flipped, text view is flipped
        var fraction: CGFloat = 0
        return layoutManager.characterIndex(for: NSPoint(x: 0, y: textY),
                                            in: container,
                                            fractionOfDistanceBetweenInsertionPoints: &fraction)
    }

    /// Consumes a press that lands on a drawn fold marker.
    ///
    /// - Returns: `true` when the press was a marker click and a fold toggle was
    ///   requested. `false` means the press belongs to the line-number column
    ///   (including the marker column on a line with no fold), preserving the
    ///   gutter's existing line-selection behavior.
    @discardableResult
    func handleFoldMarkerClick(at point: NSPoint, modifierFlags: NSEvent.ModifierFlags = []) -> Bool {
        guard point.x < Self.markerColumnWidth,
              let line = logicalLine(atViewPoint: point),
              markerState(forLine: line) != nil else { return false }
        dragAnchorCharIndex = nil
        if modifierFlags.contains(.shift) {
            onExpandFoldSubtree?(line)
        } else if modifierFlags.contains(.option) {
            onCollapseFoldSubtree?(line)
        } else {
            onToggleFold?(line)
        }
        return true
    }

    /// Consumes a press that lands on a hidden-range symbol.
    ///
    /// Hidden rows have no layout, so the symbol is drawn on the anchor line
    /// the container supplies; clicking it asks the editor to unhide that whole
    /// range.
    ///
    /// - Returns: `true` when the press was a hidden-range symbol click.
    @discardableResult
    func handleHiddenRangeClick(at point: NSPoint) -> Bool {
        guard point.x < Self.markerColumnWidth,
              let line = logicalLine(atViewPoint: point),
              let range = hiddenRangeMarkersProvider?()[line] else { return false }
        dragAnchorCharIndex = nil
        onUnhideHiddenRange?(range)
        return true
    }

    /// Consumes a press that lands in the bookmark margin.
    ///
    /// Every valid line has a bookmark margin (unlike the fold column, which
    /// only reacts where a fold starts), so the whole column toggles the line's
    /// bookmark like Notepad++'s bookmark margin.
    ///
    /// - Returns: `true` when the press was a bookmark-margin click.
    @discardableResult
    func handleBookmarkClick(at point: NSPoint) -> Bool {
        guard point.x >= Self.markerColumnWidth,
              point.x < Self.markerColumnWidth + Self.bookmarkColumnWidth,
              let line = logicalLine(atViewPoint: point) else { return false }
        dragAnchorCharIndex = nil
        onToggleBookmark?(line)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Unhide symbols share the leading column with fold markers; they are
        // checked first because they are drawn in its trailing half and are the
        // only way back for a hidden block with no fold of its own.
        if handleHiddenRangeClick(at: point) {
            return
        }
        // A press on a drawn fold marker toggles the fold and intentionally does
        // not start a line selection.
        if handleFoldMarkerClick(at: point, modifierFlags: event.modifierFlags) {
            return
        }
        // The bookmark margin toggles a bookmark on any line and likewise does
        // not start a line selection.
        if handleBookmarkClick(at: point) {
            return
        }

        guard let index = characterIndex(for: event) else { return }
        // A press starts a fresh selection anchored at the clicked line.
        dragAnchorCharIndex = index
        clickHandler?(index, index)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let index = characterIndex(for: event) else { return }
        guard let dragAnchorCharIndex else { return }
        // Extend the selection from the anchor through the dragged line.
        clickHandler?(index, dragAnchorCharIndex)
    }

    override func mouseUp(with event: NSEvent) {
        dragAnchorCharIndex = nil
        super.mouseUp(with: event)
    }

    /// 1-based logical line under a point in this view, resolved through text
    /// layout. Uses the shared index so gutter clicks and drags never rescan the
    /// buffer.
    private func logicalLine(atViewPoint point: NSPoint) -> Int? {
        guard let index = characterIndex(atViewPoint: point) else { return nil }
        if let lineIndex = lineIndexProvider?() {
            return lineIndex.line(of: index)
        }
        guard let textView else { return nil }
        return GutterGeometry.logicalLine(of: index, in: textView.string)
    }
}
