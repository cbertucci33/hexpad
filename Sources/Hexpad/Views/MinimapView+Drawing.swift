import AppKit
import HexpadKit

extension MinimapView {

    // MARK: - Drawing

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
        invalidateOverlay()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !isHidden, bounds.width > 0, bounds.height > 0 else { return }

        // AppKit forwards a whole-window invalidation to every subview without
        // intersecting it with the subview's frame, so `dirtyRect` can reach far
        // outside these bounds. This view fills its dirty band opaquely and is
        // the last sibling in the container, so painting the raw rect used to
        // erase the gutter and the text view on every full repaint. Never draw
        // outside our own bounds.
        let dirty = dirtyRect.intersection(bounds)
        guard !dirty.isEmpty else { return }

        // Only the dirty band is cleared; scroll repaints therefore cannot
        // erase rows outside their overlay union.
        let background = theme.background.blended(withFraction: 0.08, of: .black)
            ?? theme.background
        background.setFill()
        dirty.fill()

        NSColor.separatorColor.withAlphaComponent(0.5).setFill()
        NSRect(x: 0, y: dirty.minY, width: 1, height: dirty.height).fill()

        if let model = cachedLineModel, !model.lines.isEmpty {
            drawLines(model, in: dirty)
        }
        drawOverlay(in: dirty)
    }

    private func drawLines(_ model: MinimapLineModel, in dirtyRect: NSRect) {
        let rowHeight = paintedRowHeight
        guard rowHeight > 0 else { return }
        let drawHeight = max(1, rowHeight)
        let usableWidth = max(0, bounds.width - Self.horizontalInset * 2)

        // Rows outside the dirty band are skipped, which keeps a one-row
        // overlay repaint O(visible rows) even for very large documents.
        let first = max(0, Int(floor(dirtyRect.minY / rowHeight)) - 1)
        let last = min(model.lines.count,
                       Int(ceil(dirtyRect.maxY / rowHeight)) + 1)
        guard first < last else { return }

        for index in first..<last {
            let line = model.lines[index]
            guard let type = line.type, line.widthFraction > 0 else { continue }
            let rowY = CGFloat(index) * rowHeight
            let rect = NSRect(x: Self.horizontalInset,
                              y: rowY,
                              width: max(1, usableWidth * line.widthFraction),
                              height: drawHeight)
            SyntaxTokenizer.color(for: type, theme: theme)
                .withAlphaComponent(0.82)
                .setFill()
            rect.fill()
        }
    }

    private func drawOverlay(in dirtyRect: NSRect) {
        // Scroll/resize/selection already computed both rects in
        // `invalidateOverlay`; reuse them for this paint instead of running the
        // line math again. A model change clears the flag, so the first draw
        // after an edit recomputes once and then caches.
        let viewport: NSRect
        let caret: NSRect?
        if overlayRectsAreCurrent {
            viewport = lastViewportRect
            caret = lastCaretRect.isEmpty ? nil : lastCaretRect
        } else {
            viewport = viewportRect() ?? .zero
            caret = caretRect()
            lastViewportRect = viewport
            lastCaretRect = caret ?? .zero
            overlayRectsAreCurrent = true
        }

        if !viewport.isEmpty {
            NSColor.selectedContentBackgroundColor.withAlphaComponent(0.16).setFill()
            viewport.fill()

            let border = NSBezierPath(rect: viewport.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1
            NSColor.selectedContentBackgroundColor.withAlphaComponent(0.55).setStroke()
            border.stroke()
        }

        if let caret {
            NSColor.selectedContentBackgroundColor.withAlphaComponent(0.75).setFill()
            NSRect(x: 0, y: caret.minY, width: 2, height: caret.height).fill()
        }
    }

    // MARK: - Click / drag scrolling

    override func mouseDown(with event: NSEvent) {
        scroll(toMinimapY: convert(event.locationInWindow, from: nil).y)
    }

    override func mouseDragged(with event: NSEvent) {
        scroll(toMinimapY: convert(event.locationInWindow, from: nil).y)
    }

    /// Scrolls the editor so the document position under the minimap Y is
    /// centred in the viewport. Exposed for wiring tests.
    func scroll(toMinimapY positionY: CGFloat) {
        guard let textView,
              let scrollView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer,
              lineCount > 0 else { return }

        let clip = scrollView.contentView
        let laidOutHeight = layoutManager.usedRect(for: container).height
            + textView.textContainerInset.height * 2
        let documentHeight = max(laidOutHeight, clip.bounds.height)
        let targetY = MinimapGeometry.scrollOriginY(
            fraction: MinimapGeometry.fraction(atY: positionY, height: bounds.height),
            documentHeight: documentHeight,
            viewportHeight: clip.bounds.height
        )

        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: targetY))
        scrollView.reflectScrolledClipView(clip)
    }
}
