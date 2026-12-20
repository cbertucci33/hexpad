import AppKit
import HexpadKit

/// Vertical line-number gutter drawn from real text-layout geometry.
///
/// Every line number's Y position is derived from the layout manager's
/// line-fragment rects (TextKit 1) or text-segment layout rects (TextKit 2),
/// never from a constant row height. Redraw is driven by scroll (clip-bounds
/// change), resize (frame change), text mutation, and font/zoom changes.
///
/// The gutter also owns the fold margin: a narrow leading column that draws one
/// ▸/▾ marker per foldable line, followed by a bookmark margin that draws a
/// Notepad++-style filled circle on bookmarked lines. Integrating it here
/// (rather than adding a second sibling view) keeps one source of
/// scroll/zoom/text invalidation and one mapping from mouse Y to a logical line;
/// the line-number column keeps its exact previous drawing and click behavior.
final class LineNumberGutter: NSView {

    /// Right-aligned line-number column, including the bookmark margin.
    ///
    /// The bookmark margin shares this slot so the gutter's historical
    /// `markerColumnWidth + numberColumnWidth` total width identity is kept.
    static let numberColumnWidth: CGFloat = 54

    /// Width the digits themselves occupy at the trailing edge.
    static let digitColumnWidth: CGFloat = 40

    /// Leading fold-marker column.
    static let markerColumnWidth: CGFloat = 16

    /// Bookmark-margin column, immediately right of the fold markers.
    static let bookmarkColumnWidth: CGFloat = 14

    /// Total gutter width: marker column plus number column.
    static let width: CGFloat = numberColumnWidth + markerColumnWidth

    /// One laid-out gutter row: the first visual fragment of a logical line.
    struct Row: Equatable {
        /// 1-based logical line number.
        let line: Int
        /// Line-fragment top Y in text-view (flipped) coordinates.
        let topY: CGFloat
        /// Laid-out line-fragment height.
        let height: CGFloat
    }

    weak var textView: NSTextView?
    private var observers: [NSObjectProtocol] = []
    private var fontObservation: NSKeyValueObservation?
    /// Called with the clicked character index (already resolved through the
    /// layout) plus the anchor index a press started from — equal to the clicked
    /// index on a plain click — so the caller can select a whole line or extend
    /// a drag across lines without any pixel math of its own.
    var clickHandler: ((Int, Int) -> Void)?

    /// Supplies fold markers at draw and click time. Pulling instead of pushing
    /// lets the editor container lazily refresh its fold model before the gutter
    /// paints, so markers never lag one edit behind.
    var foldMarkersProvider: (() -> [Int: FoldMarkerState])?

    /// Supplies the editor's cached line index. Drawing and hit-testing use it
    /// to map a fragment or click offset to a line in O(log lines), so neither
    /// path rescans the document per fragment or per drag event.
    var lineIndexProvider: (() -> LineIndex?)?

    /// Called with the 1-based logical line whose fold marker was clicked.
    var onToggleFold: ((Int) -> Void)?

    /// Called with the 1-based logical line whose fold marker was clicked with
    /// Shift held: expands that fold and every fold nested inside it.
    var onExpandFoldSubtree: ((Int) -> Void)?

    /// Called with the 1-based logical line whose fold marker was clicked with
    /// Option held: collapses that fold and every fold nested inside it.
    var onCollapseFoldSubtree: ((Int) -> Void)?

    /// Supplies the bookmarked logical lines at draw time. Like the fold
    /// provider this is pulled, so a remap that happened during the edit is
    /// already reflected when the redraw runs.
    var bookmarkLinesProvider: (() -> Set<Int>)?

    /// Called with the 1-based logical line whose bookmark margin was clicked.
    var onToggleBookmark: ((Int) -> Void)?

    /// Supplies the hidden-lines state and line count at draw time so the
    /// gutter can renumber visible rows and place unhide symbols. Pulled like
    /// the other providers: the container refreshes its per-document state
    /// first.
    var hiddenLinesProvider: (() -> HiddenLinesPresentation)?

    /// Anchor logical line → the hidden line range it represents. Hidden rows
    /// have no layout of their own, so a range's symbol is drawn on the last
    /// visible line above it (or the first visible line below when the range
    /// starts at line 1).
    var hiddenRangeMarkersProvider: (() -> [Int: ClosedRange<Int>])?

    /// Called with the hidden line range whose margin symbol was clicked.
    var onUnhideHiddenRange: ((ClosedRange<Int>) -> Void)?

    /// Character index where the current gutter drag started; drives
    /// click-and-drag line selection.
    var dragAnchorCharIndex: Int?

    init(textView: NSTextView?) {
        self.textView = textView
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        wantsLayer = true
        refreshChromeColors()
        configureAccessibility()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        refreshChromeColors()
        configureAccessibility()
    }

    private func configureAccessibility() {
        setAccessibilityElement(false)
        setAccessibilityLabel("Line numbers")
    }

    /// Re-resolves the gutter background for the current appearance. A CGColor
    /// snapshot keeps the launch-time light/dark value, which made the rail
    /// stay black in Light appearance while the text view beside it repainted.
    func refreshChromeColors() {
        layer?.backgroundColor = ChromeColor.cgColor(.windowBackgroundColor,
                                                     for: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshChromeColors()
        needsDisplay = true
    }

    /// Passes the clicked character index (already resolved through layout)
    /// plus the anchor index a press started from, so callers don't divide pixel
    /// positions by magic numbers and can extend a drag across lines.
    func setClickHandler(_ handler: ((Int, Int) -> Void)?) {
        clickHandler = handler
    }

    /// Marker currently shown for a logical line, if any.
    func markerState(forLine line: Int) -> FoldMarkerState? {
        foldMarkersProvider?()[line]
    }

    /// Whether `line` currently carries a bookmark marker.
    func isBookmarked(line: Int) -> Bool {
        bookmarkLinesProvider?().contains(line) ?? false
    }

    // MARK: - Redraw triggers

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshObservers()
    }

    /// Re-subscribes to the editor's current text storage. The container swaps
    /// the shared buffer when a tab is bound, so the storage captured when the
    /// view attached to its window is stale after the first tab switch.
    func textStorageDidChange() {
        guard window != nil else { return }
        refreshObservers()
    }

    private func refreshObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        fontObservation = nil
        guard window != nil, let textView else { return }

        let center = NotificationCenter.default
        let watch = { (object: Any?, name: NSNotification.Name) in
            center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                self?.needsDisplay = true
            }
        }
        if let clip = textView.enclosingScrollView?.contentView {
            // Continuous scroll: clip bounds change with every pixel.
            clip.postsBoundsChangedNotifications = true
            observers.append(watch(clip, NSView.boundsDidChangeNotification))
        }
        observers.append(watch(textView.enclosingScrollView, NSView.frameDidChangeNotification))
        observers.append(watch(textView, NSView.frameDidChangeNotification))
        observers.append(watch(textView.textStorage, NSTextStorage.didProcessEditingNotification))
        observers.append(watch(textView.layoutManager,
                               NSNotification.Name("NSLayoutManagerDidInvalidateLayoutNotification")))
        // Zoom mutates textView.font directly; KVO guarantees a redraw on any
        // font change (legacy layoutManager invalidation is async and unreliable).
        fontObservation = textView.observe(\.font, options: [.initial, .new]) { [weak self] _, _ in
            self?.needsDisplay = true
        }
    }

    // MARK: - Drawing

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// Vertical scroll offset of the text view's clip view. The gutter is a
    /// sibling of the scroll view — not a subview of its content — so a
    /// document-space Y must be shifted by this amount to land on the same
    /// visual band as the text beside it once the user has scrolled.
    var scrollOffsetY: CGFloat {
        textView?.enclosingScrollView?.contentView.bounds.origin.y ?? 0
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // App runs on TextKit 1 (NSTextView default): layoutManager is live.
        guard let textView, let layoutManager = textView.layoutManager else { return }
        let font = numberFont(for: textView)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            // tertiaryLabelColor resolves to ~26% black in Light appearance,
            // which is too faint for 10pt digits on the now-light rail.
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let rows = Self.rows(in: textView, lineIndex: lineIndexProvider?())
        let markers = foldMarkersProvider?() ?? [:]
        let bookmarkedLines = bookmarkLinesProvider?() ?? []
        let hidden = hiddenLinesProvider?() ?? .empty
        let hiddenMarkers = hiddenRangeMarkersProvider?() ?? [:]
        for row in rows {
            // Hiding renumbers the visible rows: the line after a hidden block
            // takes the next number instead of skipping. Bookmarks and fold
            // markers still key on `row.line`, the document line. With no
            // hidden ranges every row keeps its own number, so the cached
            // line count is not needed (and is deliberately left unset by the
            // bind path to avoid a document scan).
            let number = hidden.state.isEmpty
                ? row.line
                : hidden.state.displayNumber(forLine: row.line,
                                             lineCount: hidden.lineCount)
            if let number {
                drawNumber("\(number)", atTopY: row.topY, height: row.height,
                           textView: textView, attributes: attributes)
            }
            if let marker = markers[row.line] {
                drawMarker(marker, atTopY: row.topY, height: row.height, textView: textView)
            }
            if bookmarkedLines.contains(row.line) {
                drawBookmark(atTopY: row.topY, height: row.height, textView: textView)
            }
            if hiddenMarkers[row.line] != nil {
                drawHiddenRangeMarker(atTopY: row.topY, height: row.height, textView: textView)
            }
        }
    }
}
