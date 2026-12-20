import AppKit
import HexpadKit

extension EditorContainer {

    func isBound(to document: DocumentModel?) -> Bool {
        guard let current = boundDocument, let document else {
            return boundDocument == nil && document == nil
        }
        return current === document && boundLanguage == document.language
    }

    /// Points the editor at the document's shared buffer. The text view never
    /// receives a copy of the text: switching tabs swaps the storage under the
    /// layout manager, so the model and the visible editor are one buffer.
    ///
    /// Rebinding the same document (focus changes, chrome refreshes) is a
    /// no-op: fold/bookmark models and the minimap already track that buffer
    /// incrementally. Pass `force` for a real re-adoption (language change,
    /// reload) that must rebuild them.
    func bind(to document: DocumentModel?, force: Bool = false) {
        if !force, isBound(to: document) { return }
        // Persist the outgoing document's live caret/scroll/wrap/zoom before
        // the pointer moves to the new document, so switching tabs neither
        // discards the old tab's state nor leaks it into the new tab.
        if let outgoing = boundDocument {
            captureEditorState(into: outgoing)
        }
        // Persist the outgoing document's bookmarks before the pointer moves to
        // the new document, so every tab's state survives the switch.
        flushBookmarkState()
        let storage = document?.textStorage ?? unboundStorage
        boundDocument = document
        boundLanguage = document?.language
        minimap.bind(to: document, force: force)
        needsLayout = true
        layoutEditorSubviews()
        guard let layoutManager = textView.layoutManager else {
            assertionFailure("Editor requires the TextKit 1 layout manager")
            return
        }
        if layoutManager.textStorage !== storage {
            isSyncingSelection = true
            layoutManager.replaceTextStorage(storage)
            isSyncingSelection = false
            // Pending edits described the outgoing buffer; the new storage
            // gets a fresh index on its first request.
            pendingLineEdits.removeAll()
            lineIndexCache = nil
            columnAnchor = nil
            beginEndSelectState = BeginEndSelectState()
            // Reset before adopting the incoming document's caret. NSTextView
            // keeps its selection across a storage swap, so leaving that value
            // in place would move the new tab's caret to the old tab's offset.
            setMultiCaretState(MultiCaretState(caretAt: 0))
            multiSelectState = MultiSelectState()
            applyBodyFont()
            // The gutter registered its redraw observer on the previous tab's
            // storage; re-subscribe to the buffer now in use.
            ruler.textStorageDidChange()
        }

        // Runs on every bind, including rebinding the same buffer after a
        // language change, so fold ranges always match the current grammar.
        // The collapsed state survives rebuilds because it is stored per
        // document id rather than inside the model.
        bindFolds(for: document)

        // Bookmarks have no language dependency, but rebinding is the moment
        // the container adopts a tab's persisted state.
        bindBookmarks(for: document)

        // Hidden lines are also per document; binding re-resolves their line
        // ranges against the buffer that is now live.
        bindHiddenLines(for: document)

        // Adopt the incoming document's persisted editor state. This runs after
        // the storage swap and fold/bookmark binding so the caret is clamped
        // against the buffer that is actually visible.
        applyEditorState(from: document)

        // The adopted caret may not produce a selection notification when it
        // already matched the previous document's, so seed the overlay here.
        updateBraceHighlight()
    }

    /// Character range currently visible in the clip view, resolved through the
    /// layout manager rather than by guessing a character-per-pixel ratio.
    func visibleCharacterRange() -> NSRange {
        guard let storage = textView.textStorage, storage.length > 0 else {
            return NSRange(location: 0, length: 0)
        }
        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer else {
            return NSRange(location: 0, length: min(storage.length, 4_000))
        }
        let glyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect,
                                                  in: container)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange,
                                                     actualGlyphRange: nil)
        guard charRange.length > 0 else {
            // TextKit has not laid the view out yet; start at the top.
            return NSRange(location: 0, length: min(storage.length, 4_000))
        }
        return charRange
    }

    /// Applies theme chrome. Colors on the text itself are applied per visible
    /// viewport by the window controller.
    func apply(theme: Theme) {
        layer?.backgroundColor = theme.background.cgColor
        textView.backgroundColor = theme.background
        textView.textColor = theme.foreground
        scrollView.drawsBackground = true
        scrollView.backgroundColor = theme.background
        minimap.apply(theme: theme)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }

    /// Changes the base editor font (the Preferences choice) and re-applies the
    /// current zoom on top of it. The visible buffer is updated in place.
    func setBodyFont(_ font: NSFont) {
        let scale = zoomScale
        baseFont = font
        applyZoomScale(scale, writingThrough: false)
    }

    /// Shows or hides the document map (View > Document Map and the
    /// preference). The minimap reserves width only while visible;
    /// `layoutEditorSubviews` reflows the editor around it either way.
    func setMinimapVisible(_ visible: Bool) {
        minimap.isDocumentMapVisible = visible
        needsLayout = true
        layoutEditorSubviews()
    }

    /// Applies the global View > Show Symbol options to the text view. Symbol
    /// drawing itself is viewport-scoped in `MultiCaretTextView.draw(_:)`; this
    /// only flips the flags and schedules one repaint.
    func setShowSymbols(showWhitespace: Bool,
                        showEOL: Bool,
                        showIndentGuide: Bool,
                        tabSize: Int) {
        textView.setSymbolVisibility(showWhitespace: showWhitespace,
                                     showEOL: showEOL,
                                     showIndentGuide: showIndentGuide,
                                     tabSize: tabSize)
    }

    /// Current-line / caret appearance (mirrors the text view).
    var currentLineIndicator: CurrentLineIndicator {
        get { textView.currentLineIndicator }
        set { textView.currentLineIndicator = newValue }
    }
    var currentLineFrameWidth: Int {
        get { textView.currentLineFrameWidth }
        set { textView.currentLineFrameWidth = newValue }
    }
    var caretWidth: Int {
        get { textView.caretWidth }
        set { textView.caretWidth = newValue }
    }
    var caretStyle: CaretStyle {
        get { textView.caretStyle }
        set { textView.caretStyle = newValue }
    }

    /// Applies current-line indicator and caret appearance preferences.
    func setCaretAndCurrentLineAppearance(currentLineIndicator: CurrentLineIndicator,
                                          currentLineFrameWidth: Int,
                                          caretWidth: Int,
                                          caretStyle: CaretStyle) {
        textView.currentLineIndicator = currentLineIndicator
        textView.currentLineFrameWidth = currentLineFrameWidth
        textView.caretWidth = caretWidth
        textView.caretStyle = caretStyle
    }

    /// Applies a zoom multiplier over the base font and persists it on the
    /// bound document, so the View > Zoom commands survive a tab switch.
    func setZoomScale(_ scale: CGFloat) {
        guard scale.isFinite, scale > 0 else { return }
        applyZoomScale(scale, writingThrough: true)
    }

    /// Steps zoom by whole points, matching the one-point View menu commands.
    func adjustZoom(byPoints delta: CGFloat) {
        guard delta.isFinite else { return }
        let target = max(Self.minimumFontSize, bodyFont.pointSize + delta)
        setZoomScale(target / baseFont.pointSize)
    }

    /// Restores 100% zoom over the base font.
    func resetZoom() {
        setZoomScale(1)
    }

    /// Enables or disables soft wrap and persists the choice on the bound
    /// document.
    @discardableResult
    func setWordWrapEnabled(_ enabled: Bool) -> Bool {
        let changed = isWordWrapEnabled != enabled
        textView.isHorizontallyResizable = !enabled
        if changed {
            textView.needsDisplay = true
        }
        boundDocument?.wordWrapEnabled = enabled
        return changed
    }

    /// Writes the bound document's live caret, scroll origin, wrap and zoom
    /// back to `DocumentModel.editorState`. Bind calls this for the outgoing
    /// document; the session save path calls it for the tab that is still open.
}
