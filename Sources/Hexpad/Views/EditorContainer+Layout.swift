import AppKit
import HexpadKit

extension EditorContainer {

    func captureEditorState() {
        guard let document = boundDocument else { return }
        captureEditorState(into: document)
    }

    func captureEditorState(into document: DocumentModel) {
        let length = document.textStorage.length
        let selection = textView.selectedRange
        let location = min(max(0, selection.location), length)
        document.caretRange = NSRange(location: location,
                                      length: min(max(0, selection.length),
                                                  length - location))
        document.scrollOffset = scrollView.contentView.bounds.origin
        document.wordWrapEnabled = isWordWrapEnabled
        document.zoomScale = zoomScale
        // Hidden lines are already written through on every hide/unhide, but
        // flushing here covers a state adopted from a session that the user
        // never touched again.
        if let state = hideStates[document.id] {
            document.editorState.hiddenLinesState = state
        }
    }

    /// Adopts a document's persisted editor state, clamping the caret to the
    /// document so a stale session can never index past the buffer.
    func applyEditorState(from document: DocumentModel?) {
        guard let document else {
            setWordWrapEnabled(false)
            applyZoomScale(1, writingThrough: false)
            setMultiCaretState(MultiCaretState(caretAt: 0))
            multiSelectState = MultiSelectState()
            beginEndSelectState = BeginEndSelectState()
            applyScrollOffset(.zero)
            return
        }

        let state = document.editorState
        setWordWrapEnabled(state.wordWrapEnabled)
        applyZoomScale(state.zoomScale, writingThrough: false)

        let length = document.textStorage.length
        let location = min(max(0, state.caretRange.location), length)
        let caret = NSRange(location: location,
                            length: min(max(0, state.caretRange.length),
                                        length - location))
        setMultiCaretState(MultiCaretState(caret: caret))
        applyScrollOffset(state.scrollOffset)
    }

    /// Renders `scale` over the current base font. The whole-buffer attribute
    /// pass only runs when the rendered font actually changes, so rebinding a
    /// tab does not repaint text that already has the right font.
    func applyZoomScale(_ scale: CGFloat, writingThrough: Bool) {
        let clamped = max(Self.minimumFontSize / baseFont.pointSize, scale)
        let size = baseFont.pointSize * clamped
        let font = NSFont(descriptor: baseFont.fontDescriptor, size: size)
            ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        if abs(bodyFont.pointSize - font.pointSize) > 0.0001
            || bodyFont.fontName != font.fontName {
            bodyFont = font
            textView.font = font
            applyBodyFont()
        }
        if writingThrough {
            boundDocument?.zoomScale = zoomScale
        }
    }

    /// Scrolls to `offset` now, and schedules one retry after layout when the
    /// clip view clamped it (for example while a restored session is still
    /// being laid out).
    func applyScrollOffset(_ offset: CGPoint) {
        guard offset.x.isFinite, offset.y.isFinite else { return }
        let target = CGPoint(x: max(0, offset.x), y: max(0, offset.y))
        scrollNow(to: target)
        let actual = scrollView.contentView.bounds.origin
        if abs(actual.x - target.x) > 0.5 || abs(actual.y - target.y) > 0.5 {
            pendingScrollOffset = target
            pendingScrollDocumentID = boundDocument?.id
        } else {
            pendingScrollOffset = nil
            pendingScrollDocumentID = nil
        }
    }

    func scrollNow(to offset: CGPoint) {
        scrollView.contentView.scroll(to: offset)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Re-applies a scroll restore that had to wait for the new document's
    /// height to be laid out.
    func applyPendingScrollOffset() {
        guard let offset = pendingScrollOffset,
              pendingScrollDocumentID == boundDocument?.id else { return }
        pendingScrollOffset = nil
        pendingScrollDocumentID = nil
        scrollNow(to: offset)
    }

    /// Applies the body font to the currently shared buffer without touching
    /// syntax colours, so the text view never renders with AppKit's default.
    func applyBodyFont() {
        guard let storage = textView.textStorage, storage.length > 0 else { return }
        storage.addAttribute(.font, value: bodyFont,
                             range: NSRange(location: 0, length: storage.length))
    }

    func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor

        configureTextViews()
        configureRuler()

        // Fold content is hidden at the glyph level so the shared text storage
        // and its highlighting attributes are never rewritten. NSTextView leaves
        // the layout manager delegate nil in TextKit 1, so this is additive.
        textView.layoutManager?.delegate = foldHider

        minimap.frame = NSRect(x: 820, y: 0, width: MinimapView.width, height: 500)

        addSubview(ruler)
        addSubview(scrollView)
        addSubview(minimap)
        layoutEditorSubviews()
        startViewportObservation()
        startSelectionObservation()
        startFoldObservation()
    }

    func configureTextViews() {
        textView.font = bodyFont
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.textColor = NSColor.textColor
        textView.drawsBackground = true
        textView.isRichText = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width, .height]

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalRuler = false
        scrollView.hasVerticalRuler = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = textView
        scrollView.autoresizingMask = [.width, .height]

        scrollView.frame = NSRect(x: LineNumberGutter.width, y: 0, width: 720, height: 500)
    }

    func configureRuler() {
        ruler.frame = NSRect(x: 0, y: 0, width: LineNumberGutter.width, height: 500)
        ruler.autoresizingMask = [.height]
        ruler.foldMarkersProvider = { [weak self] in
            self?.markersForGutter() ?? [:]
        }
        // Shares one revision-keyed index between draw, hit-testing and the
        // window controller so none of those paths rescans the document.
        ruler.lineIndexProvider = { [weak self] in
            self?.lineIndex
        }
        ruler.onToggleFold = { [weak self] line in
            self?.toggleFold(atLine: line)
        }
        ruler.onExpandFoldSubtree = { [weak self] line in
            _ = self?.expandFoldSubtree(atLine: line)
        }
        ruler.onCollapseFoldSubtree = { [weak self] line in
            _ = self?.collapseFoldSubtree(atLine: line)
        }
        ruler.bookmarkLinesProvider = { [weak self] in
            self?.bookmarkLines ?? []
        }
        ruler.onToggleBookmark = { [weak self] line in
            self?.toggleBookmark(atLine: line)
        }
        ruler.hiddenLinesProvider = { [weak self] in
            guard let self else { return .empty }
            return HiddenLinesPresentation(state: self.hiddenLinesState,
                                           lineCount: self.hiddenLineTextLineCount)
        }
        ruler.hiddenRangeMarkersProvider = { [weak self] in
            self?.hiddenLineMarkers ?? [:]
        }
        ruler.onUnhideHiddenRange = { [weak self] range in
            self?.unhideLines(range)
        }
    }

    // MARK: - Layout

    /// Manual layout: gutter on the leading edge, minimap on the trailing edge,
    /// and the scroll view taking the remaining width. The gutter and minimap
    /// keep their own widths so only the editor area grows on resize.
    func layoutEditorSubviews() {
        let height = bounds.height
        // A zero-width container would size the scroll view to nothing, and
        // TextKit's usable line width is the text container's width minus its
        // line-fragment padding (10 points by default). At (or below) zero the
        // typesetter breaks after every glyph — including the zero-advance null
        // glyphs the fold hider installs — so the glyphs stay null but the
        // line fragments are still created and collapsed rows reappear in the
        // gutter. That state is reachable before the editor is laid out (a
        // freshly created pane, or a headless test), where bounds is still
        // empty. Keep the bootstrap scroll-view width until a real layout pass
        // supplies the container width; every visible layout takes the branch
        // below.
        guard bounds.width > 0 else {
            ruler.frame = NSRect(x: 0, y: 0,
                                 width: LineNumberGutter.width,
                                 height: height)
            return
        }
        let available = max(0, bounds.width - LineNumberGutter.width)
        let minimapWidth = minimap.isHidden
            ? 0
            : min(MinimapView.width, available)
        let editorWidth = max(0, available - minimapWidth)

        ruler.frame = NSRect(x: 0, y: 0,
                             width: LineNumberGutter.width,
                             height: height)
        scrollView.frame = NSRect(x: LineNumberGutter.width, y: 0,
                                  width: editorWidth,
                                  height: height)
        minimap.frame = NSRect(x: LineNumberGutter.width + editorWidth, y: 0,
                               width: minimapWidth,
                               height: height)
        braceHighlight.syncFrameToTextView()
        smartHighlightOverlay.syncFrameToTextView()
    }

    override func layout() {
        super.layout()
        layoutEditorSubviews()
        applyPendingScrollOffset()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        layoutEditorSubviews()
    }
}
