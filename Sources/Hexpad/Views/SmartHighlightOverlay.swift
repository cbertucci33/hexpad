import AppKit

/// Draws translucent rounded rectangles behind word-occurrence or matching-tag
/// ranges for the caret's current position.
///
/// This is a transparent, click-through overlay sibling of `BraceHighlight`.
/// It draws in text-view coordinates so the marks scroll and zoom with the
/// glyphs without a timer or scroll observer. It does not modify text storage
/// attributes and does not participate in undo.
final class SmartHighlightOverlay: NSView {

    enum Style {
        case word
        case tag
    }

    struct Highlight: Equatable {
        let ranges: [NSRange]
        let isTag: Bool
    }

    private weak var textView: NSTextView?
    private(set) var highlight: Highlight?

    init(textView: NSTextView) {
        self.textView = textView
        super.init(frame: textView.bounds)
        autoresizingMask = [.width, .height]
        textView.addSubview(self, positioned: .above, relativeTo: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Overlays must never steal clicks or drags from the text view.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var isOpaque: Bool { false }

    /// Match the text view's flipped coordinate system so glyph rectangles can
    /// be drawn at their layout-manager positions unchanged.
    override var isFlipped: Bool { textView?.isFlipped ?? true }

    override func layout() {
        super.layout()
        syncFrameToTextView()
    }

    /// Shows translucent fills for the given ranges, or clears when empty.
    func show(ranges: [NSRange], isTag: Bool) {
        let filtered = ranges.filter { $0.length > 0 }
        guard !filtered.isEmpty else {
            clear()
            return
        }
        let next = Highlight(ranges: filtered, isTag: isTag)
        guard next != highlight else { return }
        highlight = next
        syncFrameToTextView()
        needsDisplay = true
    }

    func clear() {
        guard highlight != nil else { return }
        highlight = nil
        needsDisplay = true
    }

    /// The text view grows with its buffer; keep the overlay's clip region in
    /// step even when no selection change follows a resize.
    func syncFrameToTextView() {
        guard let textView, frame != textView.bounds else { return }
        frame = textView.bounds
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let highlight,
              let textView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer,
              !highlight.ranges.isEmpty else { return }

        let color: NSColor
        if highlight.isTag {
            color = NSColor.systemOrange.withAlphaComponent(0.30)
        } else {
            // A warm yellow similar to find-highlight, but translucent so it
            // sits behind text without obscuring syntax colours.
            color = NSColor.systemYellow.withAlphaComponent(0.20)
        }
        color.setFill()
        let origin = textView.textContainerOrigin

        for range in highlight.ranges where range.length > 0 {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range,
                                                      actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: container
            ) { rect, _ in
                var box = rect.offsetBy(dx: origin.x, dy: origin.y)
                    .insetBy(dx: -1, dy: -0.5)
                box.size.width = max(box.width, 3)
                box.size.height = max(box.height, 3)
                guard box.intersects(dirtyRect) else { return }
                let path = NSBezierPath(roundedRect: box, xRadius: 2.5, yRadius: 2.5)
                path.fill()
            }
        }
    }
}
