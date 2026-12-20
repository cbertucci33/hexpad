import AppKit
import HexpadKit

extension MinimapView {

    // MARK: - Live layout observation

    func startObservingLayout() {
        guard let textView, let scrollView else { return }
        let center = NotificationCenter.default
        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true

        let overlay: (Notification) -> Void = { [weak self] _ in
            guard let self else { return }
            self.invalidateOverlay()
        }
        observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification,
                                           object: clip, queue: .main, using: overlay))
        observers.append(center.addObserver(forName: NSView.frameDidChangeNotification,
                                           object: clip, queue: .main, using: overlay))
        observers.append(center.addObserver(forName: NSView.frameDidChangeNotification,
                                           object: textView, queue: .main, using: overlay))
        observers.append(center.addObserver(forName: NSTextView.didChangeSelectionNotification,
                                           object: textView, queue: .main, using: overlay))
        observers.append(center.addObserver(
            forName: NSNotification.Name("NSLayoutManagerDidInvalidateLayoutNotification"),
            object: textView.layoutManager,
            queue: .main,
            using: overlay
        ))
    }

    /// Repaints only the union of the old/new viewport and caret bands.
    func invalidateOverlay() {
        // A hidden map has no overlay to keep current; skip the line math
        // entirely. Showing it resets the cached rects and repaints once.
        guard !isHidden else { return }
        let viewport = viewportRect() ?? .zero
        let caret = caretRect() ?? .zero
        let dirty = viewport.union(lastViewportRect).union(caret).union(lastCaretRect)
        lastViewportRect = viewport
        lastCaretRect = caret
        overlayRectsAreCurrent = true
        setNeedsDisplay(dirty.insetBy(dx: -1, dy: -1))
    }

    private func visibleCharacterRange() -> NSRange {
        guard let textView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else {
            return NSRange(location: 0, length: 0)
        }
        let length = textView.textStorage?.length ?? 0
        guard length > 0 else { return NSRange(location: 0, length: 0) }

        let glyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect,
                                                  in: container)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange,
                                                     actualGlyphRange: nil)
        guard charRange.length > 0 else {
            // TextKit has not laid the view out yet; start at the top.
            return NSRange(location: 0, length: min(length, 4_000))
        }
        return charRange
    }

    var lineCount: Int {
        if let cachedLineModel { return cachedLineModel.lines.count }
        guard let textView else { return 0 }
        overlayFullTextScanCount += 1
        return GutterGeometry.lineCount(in: textView.string)
    }

    /// Height this view paints one row at. See
    /// ``MinimapGeometry/drawnRowHeight(lineCount:height:)``: rows are capped so
    /// a short document does not stretch into a few giant bars.
    var paintedRowHeight: CGFloat {
        MinimapGeometry.drawnRowHeight(lineCount: lineCount, height: bounds.height)
    }

    func viewportRect() -> NSRect? {
        guard let textView, bounds.width > 0, bounds.height > 0 else { return nil }
        let visible = visibleCharacterRange()

        // The bound model already carries one range per logical line, so the
        // overlay resolves its line numbers by binary search. No scroll,
        // resize or caret frame reads the document text.
        if let model = cachedLineModel {
            return MinimapGeometry.viewportRect(
                visibleCharacterRange: visible,
                lineRanges: model.lineRanges,
                textLength: model.textLength,
                lineCount: model.lines.count,
                width: bounds.width,
                height: bounds.height,
                rowHeightOverride: paintedRowHeight
            )
        }

        overlayFullTextScanCount += 1
        let text = textView.string
        let fallbackModel = MinimapLineModel.compute(
            text: text,
            language: Language(rawValue: document?.language ?? "") ?? .plain
        )
        return MinimapGeometry.viewportRect(
            visibleCharacterRange: visible,
            lineRanges: fallbackModel.lineRanges,
            textLength: fallbackModel.textLength,
            lineCount: fallbackModel.lines.count,
            width: bounds.width,
            height: bounds.height,
            rowHeightOverride: paintedRowHeight
        )
    }

    /// One-row band for the primary caret's logical line.
    func caretRect() -> NSRect? {
        guard let textView, lineCount > 0, bounds.height > 0 else { return nil }
        let location = max(0, textView.selectedRange().location)
        let line: Int
        if let model = cachedLineModel {
            line = MinimapGeometry.logicalLine(of: location,
                                               lineRanges: model.lineRanges,
                                               textLength: model.textLength)
        } else {
            overlayFullTextScanCount += 1
            line = GutterGeometry.logicalLine(of: location, in: textView.string)
        }
        let rowHeight = paintedRowHeight
        let height = max(1.5, rowHeight)
        let caretY = min(max(0, CGFloat(line - 1) * rowHeight),
                         max(0, bounds.height - height))
        return NSRect(x: 0, y: caretY, width: bounds.width, height: height)
    }
}
