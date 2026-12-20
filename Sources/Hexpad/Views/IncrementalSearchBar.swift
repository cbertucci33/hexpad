import AppKit
import HexpadKit

/// N++ Incremental Search (Search > Incremental Search, Cmd+I).
///
/// A compact floating bar over the top of the focused editor. It owns its own
/// query and match list; it deliberately shares nothing with `FindBar`, so
/// opening it never rewrites the main Find query, history or match counter.
final class IncrementalSearchBar: NSView, NSSearchFieldDelegate {

    var isVisible = false

    let searchField = NSSearchField()
    let previousButton = NSButton()
    let nextButton = NSButton()
    let closeButton = NSButton()

    /// Missing pieces from the docs review (item 24): match-case, highlight-all
    /// and count toggles, an i/n counter, and an inline wrap message.
    var matchCaseButton: NSButton!
    var highlightAllButton: NSButton!
    var countButton: NSButton!
    var matchCountLabel: NSTextField!
    var wrapLabel: NSTextField!

    /// The focused pane's editor, injected by MainWindowController. The bar
    /// acts on the text view directly and never binds a document.
    weak var editorRef: EditorContainer? {
        didSet {
            // A live pane switch re-injects the editor without a show/hide
            // cycle; move the scroll observation to the new clip view and
            // rebuild the match list, which still describes the old buffer.
            guard isVisible, editorRef !== oldValue else { return }
            startObservingViewport()
            matchesRevision = -1
            if !searchField.stringValue.isEmpty {
                performSearch(select: false)
            }
        }
    }
    /// Called after `hide()` so the owner can relayout and restore focus.
    var onClose: (() -> Void)?

    private(set) var matches: [SearchMatch] = []
    private(set) var currentMatchIndex = -1
    /// True when the match list stopped at ``maximumMatchCount``. The counter
    /// appends "+" so a capped count is not mistaken for an exact total.
    private var matchesWereTruncated = false
    /// Cap on stored matches. A pathological one-character query can match
    /// hundreds of thousands of times; the bar only needs enough to navigate
    /// and paint, so it keeps the first N like Find Characters in Range caps
    /// its carets.
    private static let maximumMatchCount = 1000
    /// Temporary-attribute marker for this bar's own highlight paint. Rendering
    /// still comes from .backgroundColor; the private key records ownership so
    /// clearing here cannot erase FindBar's highlight (SMELL-3), mirroring
    /// MultiCaretTextView.tokenStyleAttribute.
    static let highlightAttribute = NSAttributedString.Key("HexpadIncrementalSearchHighlight")
    private var lastQuery = ""
    /// Debounce for live full-buffer searches in large documents, matching
    /// FindBar's policy through ``SearchBarTiming`` so both search surfaces
    /// behave the same: documents over 256 KB wait for a 150 ms pause, smaller
    /// ones search immediately.
    private var pendingSearchWorkItem: DispatchWorkItem?
    private static let debounceInterval = SearchBarTiming.debounceInterval
    /// Set while handling a field-editor command; Return must not be mistaken
    /// for a focus loss and tear the bar down.
    var isHandlingCommand = false
    var isHiding = false
    var tabSelectionObserver: NSObjectProtocol?
    var viewportObservers: [NSObjectProtocol] = []
    /// Character range whose visible band has highlight-all temporary
    /// attributes painted. Scroll only repaints the band when the viewport
    /// moves outside it, which keeps scrolling O(viewport) and never rescans
    /// the document.
    var highlightedRange: NSRange?
    var pendingHighlightRefresh = false
    var documentChangeObserver: NSObjectProtocol?
    /// `DocumentModel.textRevision` the current `matches` were computed from.
    /// A different revision means the stored ranges may no longer point at the
    /// same characters, so the list is rebuilt before it is painted or walked.
    var matchesRevision = -1

    static let preferredHeight: CGFloat = 30

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        pendingSearchWorkItem?.cancel()
        stopObservingTabSelection()
        stopObservingViewport()
        stopObservingDocumentChanges()
    }

    // MARK: - Show / hide

    func show(initialQuery: String = "") {
        pendingSearchWorkItem?.cancel()
        pendingSearchWorkItem = nil
        isVisible = true
        isHidden = false
        isHiding = false
        searchField.stringValue = initialQuery
        matches = []
        currentMatchIndex = -1
        lastQuery = ""
        matchesRevision = -1
        clearHighlights()
        startObservingTabSelection()
        startObservingViewport()
        startObservingDocumentChanges()
        if !initialQuery.isEmpty {
            performSearch()
        }
        updateCounter()
        needsLayout = true
    }

    func hide() {
        guard !isHiding else { return }
        pendingSearchWorkItem?.cancel()
        pendingSearchWorkItem = nil
        isHiding = true
        isVisible = false
        isHidden = true

        if searchField.currentEditor() != nil {
            searchField.window?.makeFirstResponder(nil)
        }
        clearHighlights()
        matches = []
        currentMatchIndex = -1
        lastQuery = ""
        matchesRevision = -1
        wrapLabel?.stringValue = ""
        updateCounter()
        stopObservingTabSelection()
        stopObservingViewport()
        stopObservingDocumentChanges()
        isHiding = false
        onClose?()
    }

    // MARK: - Searching

    func performSearch(select: Bool = true, debounce: Bool = false) {
        pendingSearchWorkItem?.cancel()
        pendingSearchWorkItem = nil

        let query = searchField.stringValue
        // An empty query clears immediately: there is no full pass to spare and
        // a pending debounce must not resurrect results after the field empties.
        var length = 0
        if let textView = editorRef?.textView {
            length = textView.textStorage?.length ?? 0
        }
        if debounce, !query.isEmpty, SearchBarTiming.shouldDebounce(length: length) {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingSearchWorkItem = nil
                self.performSearchNow(select: select)
            }
            pendingSearchWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval,
                                          execute: work)
            return
        }

        performSearchNow(select: select)
    }

    /// Synchronous search used by the debounce's trailing edge and by every
    /// non-typing caller (toggles, show, navigation).
    private func performSearchNow(select: Bool) {
        clearHighlights()
        guard isVisible, let textView = editorRef?.textView else {
            matches = []
            matchesWereTruncated = false
            currentMatchIndex = -1
            updateCounter()
            return
        }
        let query = searchField.stringValue
        if query != lastQuery {
            currentMatchIndex = -1
            lastQuery = query
        }
        guard !query.isEmpty else {
            matches = []
            matchesWereTruncated = false
            currentMatchIndex = -1
            wrapLabel?.stringValue = ""
            updateCounter()
            return
        }
        let options: SearchOptions = matchCaseButton?.state == .on ? .caseSensitive : []
        // Ask for one past the cap so the counter can tell an exact list from a
        // truncated one; only the capped prefix is stored and painted.
        let found = SearchEngine.search(textView.string, pattern: query, options: options,
                                        limit: Self.maximumMatchCount + 1)
        matchesWereTruncated = found.count > Self.maximumMatchCount
        matches = matchesWereTruncated ? Array(found.prefix(Self.maximumMatchCount)) : found
        guard !matches.isEmpty else {
            currentMatchIndex = -1
            wrapLabel?.stringValue = ""
            updateCounter()
            return
        }
        if currentMatchIndex < 0 || currentMatchIndex >= matches.count {
            currentMatchIndex = 0
        }
        if highlightAllButton?.state == .on {
            applyHighlights(in: textView)
        }
        if select {
            revealCurrentMatch(in: textView)
        }
        wrapLabel?.stringValue = ""
        updateCounter()
    }

    func findNext() {
        guard isVisible, !matches.isEmpty else { return }
        let wrapped = matches.count > 1 && currentMatchIndex == matches.count - 1
        currentMatchIndex = (currentMatchIndex + 1) % matches.count
        if let textView = editorRef?.textView {
            revealCurrentMatch(in: textView)
        }
        if wrapped {
            wrapLabel?.stringValue = "Wrapped to top"
        } else {
            wrapLabel?.stringValue = ""
        }
        updateCounter()
    }

    func findPrevious() {
        guard isVisible, !matches.isEmpty else { return }
        let wrapped = matches.count > 1 && currentMatchIndex == 0
        currentMatchIndex = (currentMatchIndex - 1 + matches.count) % matches.count
        if let textView = editorRef?.textView {
            revealCurrentMatch(in: textView)
        }
        if wrapped {
            wrapLabel?.stringValue = "Wrapped to bottom"
        } else {
            wrapLabel?.stringValue = ""
        }
        updateCounter()
    }

    private func revealCurrentMatch(in textView: NSTextView) {
        guard matches.indices.contains(currentMatchIndex) else { return }
        let length = textView.textStorage?.length ?? 0
        let match = matches[currentMatchIndex].range
        let location = min(max(0, match.location == NSNotFound ? 0 : match.location), length)
        let range = NSRange(location: location, length: min(match.length, length - location))
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    func updateCounter() {
        guard let label = matchCountLabel else { return }
        guard countButton?.state == .on else {
            label.stringValue = ""
            label.isHidden = true
            return
        }
        label.isHidden = false
        if matches.isEmpty || currentMatchIndex < 0 {
            label.stringValue = ""
        } else {
            label.stringValue = "\(currentMatchIndex + 1)/\(matches.count)\(matchesWereTruncated ? "+" : "")"
        }
    }
}
