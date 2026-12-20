import AppKit
import HexpadKit

class EditorContainer: NSView {

    let scrollView: NSScrollView
    let textView: MultiCaretTextView
    let ruler: LineNumberGutter

    /// Live brace-match overlay for the focused document. It owns its private
    /// temporary-attribute marks and draws the boxes above the glyphs.
    let braceHighlight: BraceHighlight

    /// Translucent word/tag occurrence overlay for the caret's current symbol.
    let smartHighlightOverlay: SmartHighlightOverlay

    /// Enables smart word-occurrence highlighting for the focused editor.
    var smartHighlightEnabled = false {
        didSet { if oldValue != smartHighlightEnabled { updateSmartHighlight() } }
    }

    /// Enables matching-tag highlighting for HTML/XML documents.
    var matchTagHighlightEnabled = false {
        didSet { if oldValue != matchTagHighlightEnabled { updateSmartHighlight() } }
    }

    /// Fixed-width document overview on the trailing edge. It observes the
    /// shared storage and scroll view itself; the container only binds it,
    /// themes it, and makes room for it in the layout.
    let minimap: MinimapView

    /// The authoritative multi-caret state for the selected document. The text
    /// view's single selection always mirrors the primary (first) caret; extra
    /// carets live only here, so selection notifications and gestures cannot
    /// create a second, competing source of truth.
    var multiCaretState = MultiCaretState(caretAt: 0)

    /// Bookkeeping for the Search > Multi-select commands: the collected match
    /// ranges, the order carets were added in (Undo Latest) and the occurrences
    /// Skip Current excluded. It lives here because the find query is
    /// FindBar-owned and the caret set is editor-owned — neither belongs in
    /// `DocumentState`, so the pure Kit model is driven from this layer.
    var multiSelectState = MultiSelectState()

    /// Whether Undo Latest Multi-select has a caret to remove. Menu validation
    /// reads this so the item disables when nothing was added this session.
    var canUndoLatestMultiSelect: Bool { !multiSelectState.addOrder.isEmpty }

    /// True while this container is deliberately moving the text view's
    /// selection to mirror the caret state. The selection observer ignores
    /// those notifications so it does not collapse the extra carets it just set.
    var isSyncingSelection = false

    /// Anchor of the in-progress Option-drag column selection, if any.
    var columnAnchor: TextPoint?

    /// Pending Search > Begin/End Select anchor for this editor. It is UI state
    /// (like the Option-drag `columnAnchor`), not document state: it survives
    /// unrelated commands but is cancelled by any selection change that the
    /// command itself did not make. The pure toggle lives in the Kit so it can
    /// be tested headlessly; the editor maps `TextPoint`s against live text.
    var beginEndSelectState = BeginEndSelectState()

    /// True while a Begin/End Select completion moves the selection itself.
    /// The synchronous selection observer uses it to leave the just-consumed
    /// anchor alone instead of treating our own mirroring as user navigation.
    var isApplyingBeginEndSelect = false

    /// Menu validation only needs to know whether a cycle is pending; the End
    /// half stays enabled without one and simply no-ops (N++ disables nothing).
    var hasPendingBeginEndSelectAnchor: Bool { beginEndSelectState.anchor != nil }

    /// Whether the editor currently holds a column selection — the rectangle a
    /// column gesture or Begin/End Select in Column Mode mapped into one caret
    /// per row. The Column Editor needs those rows; a single caret is an
    /// ordinary selection and leaves the item disabled (N++ parity).
    var hasColumnSelection: Bool { multiCaretState.count > 1 }

    /// The document backing the shared text storage, used for undoable edits.
    weak var boundDocument: DocumentModel?
    /// Language the models were last built for. A same-document rebind with a
    /// new language must still rebuild folds/bookmarks/minimap.
    var boundLanguage: String?

    /// Test/diagnostic hook: number of full bookmark-model builds. Same-document
    /// binds must not increment this.
    var bookmarkBindCount = 0

    var selectionObserver: NSObjectProtocol?
    var foldEditObserver: NSObjectProtocol?

    // MARK: - Folding
    //
    // Fold state is per document, keyed by id here and mirrored into
    // `DocumentModel.foldState`: the container is reused across tabs, so a
    // model swap must not discard the previous tab's collapsed folds. Every
    // mutation updates both the dictionary and the model's persisted state.

    /// Collapsed fold state per document id, retained across tab switches.
    var foldStates: [UUID: FoldState] = [:]

    /// Fold ranges and state for the bound document (`nil` for plain text or
    /// no document). Reading refreshes a stale model first; the edit path reads
    /// `cachedFoldModel` directly because it deliberately defers that refresh.
    var foldModel: FoldModel? {
        get {
            refreshFoldModelIfStale()
            return cachedFoldModel
        }
        set {
            cachedFoldModel = newValue
            // Derive once when the model changes, not once per gutter draw.
            cachedFoldMarkers = FoldMargin.markers(for: newValue)
        }
    }

    var cachedFoldModel: FoldModel?

    /// Markers derived from ``cachedFoldModel``. The gutter asks on every draw,
    /// so they are rebuilt only when the fold model itself changes.
    var cachedFoldMarkers: [Int: FoldMarkerState] = [:]

    /// Set while a deferred fold rebuild is waiting for the next run-loop turn.
    /// Keeps a burst of marker reads (redraws) from scheduling more than one.
    var foldRebuildScheduled = false

    /// Set while a fold/hidden-line layout invalidation waits for the next
    /// run-loop turn: invalidating inside `NSTextStorage`'s process-editing
    /// pass is re-entrancy-sensitive, so a burst of edits shares one pass.
    var foldLayoutInvalidationScheduled = false

    /// Layout-only hider for collapsed fold content. It is retained here because
    /// `NSLayoutManager.delegate` does not own its delegate.
    let foldHider = FoldGlyphHider()

    /// `DocumentModel.textRevision` the fold model was last built for (`nil`
    /// before the first build). Comparing revisions lets the lazy refresh
    /// rebuild once per text change, never on a scroll that re-reads a current
    /// model; a plain-text build records its revision too, so `nil` does not
    /// re-trigger on every access.
    var foldModelBuiltRevision: Int?

    /// Number of times the fold model has been rebuilt for the bound document.
    /// Diagnostic/test hook: an edit must mark the model stale without paying
    /// for a rebuild until markers or visibility actually need it.
    var foldModelRebuildCount = 0

    /// Markers the fold gutter should draw for the selected document. Reading
    /// this property is the explicit (test/gesture) trigger: it refreshes a
    /// stale model first so callers see the post-edit structure immediately.
    /// The gutter's draw path uses ``markersForGutter()`` instead, which
    /// coalesces that rebuild to the next run-loop turn.
    var foldMarkers: [Int: FoldMarkerState] {
        refreshFoldModelIfStale()
        return cachedFoldMarkers
    }

    /// Document ranges currently hidden by collapsed folds. Reading visibility
    /// is the other lazy trigger: the ranges are recomputed from the remapped
    /// fold state before they are handed to layout or to a caller.
    var foldHiddenRanges: [NSRange] {
        refreshFoldModelIfStale()
        return foldHider.foldHiddenRanges
    }

    // MARK: - Bookmarks
    //
    // Like folds, bookmarks are per document and keyed by id here, and also
    // persisted through `DocumentModel.bookmarkState` on bind/unbind and edits.

    /// Bookmark state per document id, retained across tab switches.
    var bookmarkStates: [UUID: BookmarkState] = [:]

    /// Bookmarks for the bound document, kept in step with its text.
    var bookmarkModel: BookmarkModel?

    /// Number of edit remaps performed for the bound document. Diagnostic/test
    /// hook: edits with no bookmarks must skip the remap entirely.
    var bookmarkRemapCount = 0

    /// Set when an edit changed the text while no bookmarks existed. The model's
    /// copy of the text is only used for line-validity questions, so it is
    /// refreshed lazily the next time one is actually asked instead of doing
    /// per-keystroke line math.
    var bookmarkModelTextIsStale = false

    /// Bookmarked logical lines the gutter should draw circles on.
    var bookmarkLines: Set<Int> {
        Set(bookmarkModel?.bookmarkState.lines ?? [])
    }

    // MARK: - Hidden lines
    //
    // View > Hide Lines hides whole lines without deleting them, keyed by
    // document id and mirrored into `DocumentModel.editorState.hiddenLinesState`
    // for the session save path. Derived UTF-16 spans are recomputed from the
    // live text and handed to the same glyph hider collapsing folds uses.

    /// Hidden-line state per document id, retained across tab switches.
    var hideStates: [UUID: HideLinesState] = [:]

    /// UTF-16 spans currently hidden by the hide-lines mask, for the bound
    /// document. Cached so the selection observer stays cheap.
    var hiddenLineCharacterRanges: [NSRange] = []

    /// Logical line count of the bound document at the last span recompute.
    /// Cached with the spans so the gutter draw pass never rescans the text.
    var hiddenLineTextLineCount = 0

    /// Hidden-line state for the bound document.
    var hiddenLinesState: HideLinesState {
        guard let document = boundDocument else { return HideLinesState() }
        return hideStates[document.id] ?? document.editorState.hiddenLinesState
    }

    /// Whether the bound document has any hidden line range.
    var hasHiddenLines: Bool { !hiddenLinesState.isEmpty }

    /// Hidden line ranges for the bound document, in document order.
    var hiddenLineRanges: [ClosedRange<Int>] { hiddenLinesState.lineRanges }

    /// Anchor line → hidden range, for the gutter's unhide symbols.
    var hiddenLineMarkers: [Int: ClosedRange<Int>] {
        let state = hiddenLinesState
        guard !state.isEmpty else { return [:] }
        var markers: [Int: ClosedRange<Int>] = [:]
        for range in state.lineRanges {
            if let anchor = state.anchorLine(for: range, lineCount: hiddenLineTextLineCount) {
                markers[anchor] = range
            }
        }
        return markers
    }

    /// UTF-16 spans the glyph hider suppresses for hidden lines. Diagnostic /
    /// test hook; fold-only spans remain available as ``foldHiddenRanges``.
    var hiddenLineCharacterSpans: [NSRange] { hiddenLineCharacterRanges }

    // MARK: - Line index
    //
    // One index is shared by gutter drawing, hit-testing and drag math, and
    // reused until the buffer itself changes.

    /// A line index plus the identity of the text it was built from.
    ///
    /// `documentID`/`storageID` prevent a tab switch from reusing another
    /// buffer's offsets; edits are spliced in incrementally (see
    /// ``pendingLineEdits``) so a keystroke needs no whole-buffer scan.
    struct LineIndexCache {
        let documentID: UUID?
        let storageID: ObjectIdentifier
        let index: LineIndex
    }

    var lineIndexCache: LineIndexCache?

    /// Character edit waiting to be spliced into the cached index.
    ///
    /// The next `lineIndex` request replays it through
    /// ``LineIndex/updating(_:editedRange:changeInLength:)``; more than one
    /// pending edit falls back to a full scan.
    struct PendingLineEdit {
        let range: NSRange
        let changeInLength: Int
    }
    var pendingLineEdits: [PendingLineEdit] = []

    /// The line index for the bound document's current text.
    ///
    /// Shared by gutter drawing/hit-testing, theme refresh and line-selection
    /// drag math. Recorded edits are spliced on the next request, so a redraw
    /// after a keystroke is O(edited line band) instead of O(document).
    var lineIndex: LineIndex? {
        guard let storage = textView.textStorage else { return nil }
        let documentID = boundDocument?.id
        let storageID = ObjectIdentifier(storage)

        if let cache = lineIndexCache,
           cache.documentID == documentID,
           cache.storageID == storageID {
            if pendingLineEdits.count == 1 {
                let edit = pendingLineEdits.removeFirst()
                let updated = cache.index.updating(textView.string,
                                                   editedRange: edit.range,
                                                   changeInLength: edit.changeInLength)
                lineIndexCache = LineIndexCache(documentID: documentID,
                                                storageID: storageID,
                                                index: updated)
                return updated
            }
            if pendingLineEdits.isEmpty, cache.index.textLength == storage.length {
                return cache.index
            }
        }

        pendingLineEdits.removeAll()
        let index = LineIndex(textView.string)
        lineIndexCache = LineIndexCache(documentID: documentID,
                                        storageID: storageID,
                                        index: index)
        return index
    }

    /// Records one character edit for the line-index splice. Bounded like the
    /// status bar's queue: two coalesced edits already mean a full rebuild is
    /// cheaper than replaying imaginary intermediate text.
    func recordPendingLineEdit(range: NSRange, changeInLength: Int) {
        pendingLineEdits.append(PendingLineEdit(range: range,
                                                changeInLength: changeInLength))
        if pendingLineEdits.count > 2 {
            pendingLineEdits.removeFirst(pendingLineEdits.count - 2)
        }
    }

    /// Used when no tab is selected, so the text view always has a storage.
    let unboundStorage = NSTextStorage()

    /// Default and minimum body-font point sizes. Zoom is expressed as a
    /// multiplier over the base (preference) font, so these keep the persisted
    /// multiplier independent of the user's chosen font size.
    static let defaultFontSize: CGFloat = 13
    static let minimumFontSize: CGFloat = 8

    /// The unzoomed font chosen by preferences. `bodyFont` is the rendered font
    /// after the bound document's zoom multiplier is applied.
    var baseFont = NSFont.monospacedSystemFont(ofSize: defaultFontSize, weight: .regular)

    /// The editor's body font. A document's NSTextStorage has no font of its
    /// own, and swapping one in makes NSTextView fall back to Helvetica 12, so
    /// bind and highlighting must restore this value explicitly.
    var bodyFont = NSFont.monospacedSystemFont(ofSize: defaultFontSize, weight: .regular)

    /// Current zoom as a multiplier of the base font. Persisted per document in
    /// `DocumentModel.editorState.zoomScale`.
    var zoomScale: CGFloat {
        baseFont.pointSize > 0 ? bodyFont.pointSize / baseFont.pointSize : 1
    }

    /// Whether long lines soft-wrap. This is the inverse of the text view's
    /// horizontal resizability, exactly as View > Word Wrap and the preference
    /// have always mapped it.
    var isWordWrapEnabled: Bool {
        !textView.isHorizontallyResizable
    }

    /// Whether the focused editor is in overwrite (OVR) typing mode.
    var isOverwriteMode: Bool {
        get { textView.isOverwriteMode }
        set { textView.isOverwriteMode = newValue }
    }

    /// Flips overwrite typing on the focused editor.
    func toggleOverwriteMode() {
        textView.toggleOverwriteMode()
    }

    /// A scroll origin to re-apply after the next layout pass. AppKit only
    /// knows the new document's height once layout has run, so a restore that
    /// the clip view clamped during bind is retried here.
    var pendingScrollOffset: CGPoint?
    var pendingScrollDocumentID: UUID?

    /// Fired when the visible character range changes (scroll or resize).
    var onViewportChange: (() -> Void)?
    /// Fired when the effective light/dark appearance changes.
    var onAppearanceChange: (() -> Void)?

    var viewportObservers: [NSObjectProtocol] = []
    var pendingViewportUpdate = false

    init() {
        scrollView = NSScrollView()
        let view = MultiCaretTextView()
        textView = view
        braceHighlight = BraceHighlight(textView: view)
        smartHighlightOverlay = SmartHighlightOverlay(textView: view)
        ruler = LineNumberGutter(textView: view)
        minimap = MinimapView(textView: view, scrollView: scrollView)

        super.init(frame: .zero)
        view.host = self
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        viewportObservers.forEach { NotificationCenter.default.removeObserver($0) }
        if let selectionObserver {
            NotificationCenter.default.removeObserver(selectionObserver)
        }
        if let foldEditObserver {
            NotificationCenter.default.removeObserver(foldEditObserver)
        }
    }
}
