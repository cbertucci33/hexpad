import AppKit
import HexpadKit

/// Scaled-down document overview rendered to the right of the editor.
///
/// Rendering model:
/// - One row per logical line, coloured by ``MinimapLineModel``.
/// - A viewport rectangle (and a caret line) is drawn from live text layout.
/// - Clicking or dragging scrolls the editor, centring the clicked document
///   position.
///
/// Invalidation is deliberately narrow: text changes mark the cached model
/// dirty and rebuild it on the next run-loop turn (comparing before redrawing);
/// scroll, resize, and selection changes only repaint the union of the old and
/// new overlay rectangles, never the whole minimap.
final class MinimapView: NSView {

    /// Fixed width in points.
    static let width: CGFloat = 100

    /// Left/right padding for line rows.
    static let horizontalInset: CGFloat = 6

    weak var textView: NSTextView?
    weak var scrollView: NSScrollView?
    weak var document: DocumentModel?

    /// Cached line-colour model, or `nil` before the first build.
    var cachedLineModel: MinimapLineModel?

    /// Cached line-colour model. Tests and diagnostics can inspect it.
    ///
    /// Reading this while the map is hidden builds the model on demand
    /// (tests do this); normal production reads happen only from ``draw``,
    /// which is gated on visibility, so a hidden map costs nothing.
    var lineModel: MinimapLineModel? {
        ensureModelBuilt()
        return cachedLineModel
    }

    /// Test/diagnostic hook: whether a model has been built for the bound
    /// document. A hidden map leaves this `false` until shown or inspected.
    var hasBuiltLineModel: Bool { cachedLineModel != nil }

    /// True between a text-change notification and the coalesced rebuild.
    var modelNeedsRebuild = false

    /// Test/diagnostic hook: whole-buffer line scans performed by overlay
    /// geometry. With a bound model the viewport/caret rectangles are resolved
    /// from the cached line ranges by binary search, so scroll, resize and
    /// caret frames must leave this unchanged. It only grows before a model is
    /// available (or for an unbound buffer).
    var overlayFullTextScanCount = 0

    /// Line-aligned band in the current text that the next rebuild must
    /// recompute. `nil` asks for a full rebuild, which is reserved for bind and
    /// language changes; ordinary edits merge into this band.
    var pendingEditBand: NSRange?

    /// Current palette. Assigning a different theme asks for a full redraw.
    var theme: Theme {
        didSet { needsDisplay = true }
    }

    /// Whether the document map preference is on. The view still stays hidden
    /// while no document is bound, so an empty pane never shows an empty rail.
    ///
    /// The model is only maintained while the map is visible (or has been
    /// inspected). Showing it builds once, folding in any edits recorded since
    /// it was last visible; hiding it cancels pending work.
    var isDocumentMapVisible = false {
        didSet {
            updateVisibility()
            if isDocumentMapVisible {
                let needsFullBuild = cachedLineModel == nil
                if needsFullBuild || modelNeedsRebuild {
                    rebuildModelNow(full: needsFullBuild)
                }
                needsDisplay = true
            } else {
                pendingRebuild?.cancel()
                pendingRebuild = nil
                lastViewportRect = .zero
                lastCaretRect = .zero
                overlayRectsAreCurrent = false
            }
        }
    }

    /// Set once the window controller supplies an explicit theme, so a system
    /// appearance change does not replace a user-selected Light/Dark override.
    private var hasExplicitTheme = false

    private var storageObserver: NSObjectProtocol?
    private var documentObserver: NSObjectProtocol?
    var observers: [NSObjectProtocol] = []
    var pendingRebuild: DispatchWorkItem?

    var lastViewportRect = NSRect.zero
    var lastCaretRect = NSRect.zero

    /// Set while ``lastViewportRect``/``lastCaretRect`` describe the current
    /// scroll position and text. ``invalidateOverlay`` refreshes them once per
    /// event; the following draw reuses them instead of recomputing. Any model
    /// change (line count or offsets) clears the flag so draw recomputes.
    var overlayRectsAreCurrent = false

    /// The minimap draws top-down like the text view, so Y values and line
    /// order share one direction.
    override var isFlipped: Bool { true }

    init(textView: NSTextView? = nil, scrollView: NSScrollView? = nil) {
        self.textView = textView
        self.scrollView = scrollView
        self.theme = HexpadTheme.forAppearance(NSAppearance.currentDrawing())
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        wantsLayer = true
        isHidden = true
        setAccessibilityElement(false)
        setAccessibilityLabel("Minimap")
        startObservingLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let storageObserver {
            NotificationCenter.default.removeObserver(storageObserver)
        }
        if let documentObserver {
            NotificationCenter.default.removeObserver(documentObserver)
        }
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        pendingRebuild?.cancel()
    }

    /// Single place that decides visibility: the preference is on and a
    /// document is bound. Unbinding therefore hides without touching the
    /// preference, and turning the preference off does not forget the document.
    private func updateVisibility() {
        isHidden = !isDocumentMapVisible || document == nil
    }

    // MARK: - Binding

    /// Same-document identity plus the model's current language and staleness.
    /// `modelNeedsRebuild`/`pendingEditBand` mean an observed edit has not yet
    /// been folded into the cache, so skipping would lose it.
    private func isBoundTo(_ document: DocumentModel?) -> Bool {
        guard let current = self.document, let document else {
            return self.document == nil && document == nil
        }
        guard current === document else { return false }
        guard !modelNeedsRebuild, pendingEditBand == nil else { return false }
        let language = Language(rawValue: document.language) ?? .plain
        // With no cached model (the normal hidden state) there is nothing to
        // invalidate; a later build reads the document's language directly.
        guard let cachedLineModel else { return true }
        return cachedLineModel.language == language
    }

    /// Points the minimap at a document. Passing `nil` hides the view, which is
    /// also how the editor container avoids reserving width for an empty tab.
    /// A bound document only appears when the document map preference is on.
    ///
    /// Re-binding the same document is skipped unless its language changed or
    /// an edit is still waiting to be folded into the cached model; the model
    /// observes that buffer incrementally, so a full rebuild would be pure
    /// duplicate work.
    func bind(to document: DocumentModel?, force: Bool = false) {
        if !force, isBoundTo(document) { return }
        if let storageObserver {
            NotificationCenter.default.removeObserver(storageObserver)
            self.storageObserver = nil
        }
        if let documentObserver {
            NotificationCenter.default.removeObserver(documentObserver)
            self.documentObserver = nil
        }

        self.document = document
        guard let document else {
            updateVisibility()
            pendingEditBand = nil
            pendingRebuild?.cancel()
            pendingRebuild = nil
            modelNeedsRebuild = false
            if cachedLineModel != nil {
                cachedLineModel = nil
                overlayRectsAreCurrent = false
                needsDisplay = true
            }
            return
        }

        updateVisibility()
        startObserving(document)

        // Binding happens on tab switches and language changes; both can alter
        // the dominant token type. A visible map rebuilds eagerly for the first
        // paint. A hidden map only marks itself dirty: the build is deferred
        // until it is shown (and a stale model from the previous tab is dropped
        // so it can never be drawn).
        pendingEditBand = nil
        if isDocumentMapVisible {
            rebuildModelNow(full: true)
        } else {
            pendingRebuild?.cancel()
            pendingRebuild = nil
            cachedLineModel = nil
            overlayRectsAreCurrent = false
            modelNeedsRebuild = true
        }
    }

    /// Subscribes to the bound document's text storage and change notices.
    private func startObserving(_ document: DocumentModel) {
        let center = NotificationCenter.default
        storageObserver = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification,
            object: document.textStorage,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            self.storageDidEdit(notification)
        }
        documentObserver = center.addObserver(
            forName: DocumentModel.textDidChangeNotification,
            object: document,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.scheduleModelRebuild()
        }
    }

    /// Applies the editor's current theme. Repeated calls with the same theme
    /// (the controller calls this on every keystroke) are no-ops, so they
    /// cannot force a per-keystroke redraw.
    func apply(theme: Theme) {
        hasExplicitTheme = true
        guard theme.name != self.theme.name || theme.background != self.theme.background else {
            return
        }
        self.theme = theme
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard !hasExplicitTheme else { return }
        theme = HexpadTheme.forAppearance(effectiveAppearance)
    }
}
