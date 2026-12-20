import AppKit
import HexpadKit

/// Shared live-search pacing for Find and Incremental Search.
///
/// Both bars run a full-buffer scan on each keystroke. Above
/// `debounceThreshold` that scan is deferred to a trailing edge so typing stays
/// responsive; below it the immediate result is cheap enough to keep counts
/// feeling instant.
enum SearchBarTiming {
    /// 256 KB. Lowered from the old per-bar 1 MB value: a 300–900 KB buffer
    /// still costs roughly 10–50 ms per typed character, which is visible.
    static let debounceThreshold = 256 * 1024

    static let debounceInterval: TimeInterval = 0.15

    static func shouldDebounce(length: Int) -> Bool {
        length > debounceThreshold
    }
}

class FindBar: NSView, NSSearchFieldDelegate {

    var isVisible = false
    /// Find opens query-only; Replace opens the same bar with the replacement
    /// row visible and focused. The mode survives hide/show and is switched by
    /// ``showFind()`` / ``showReplace()``.
    var isReplaceMode = false

    let searchField: NSSearchField
    /// Internal so the controller can focus it when Replace opens the bar.
    let replaceField: NSSearchField
    let regexButton: NSButton
    let extendedButton: NSButton
    let literalButton: NSButton
    let matchCaseButton: NSButton
    let wholeWordButton: NSButton
    let inSelectionButton: NSButton
    let matchCountLabel: NSTextField
    let wrapButton: NSButton
    let findNextButton: NSButton
    let findPrevButton: NSButton
    let replaceButton: NSButton
    let replaceAllButton: NSButton
    let closeButton: NSButton

    var currentMatchIndex = 0
    var allMatches: [SearchMatch] = []
    /// True when the match list stopped at ``maximumMatchCount`` and the buffer
    /// holds more occurrences than are stored. The counter appends "+" so a
    /// capped "1 of 1000+" cannot be mistaken for an exact total.
    var matchesWereTruncated = false
    /// Cap on stored matches. A pathological one-character query over a large
    /// buffer can match hundreds of thousands of times; the bar only needs
    /// enough to navigate and paint, so it keeps the first N like Find
    /// Characters in Range caps its carets.
    static let maximumMatchCount = 1000
    /// Temporary-attribute marker for this bar's own highlight paint. Rendering
    /// still comes from .backgroundColor; the private key records ownership so
    /// clearing here cannot erase the other search surface's highlight
    /// (SMELL-3), mirroring MultiCaretTextView.tokenStyleAttribute.
    static let highlightAttribute = NSAttributedString.Key("HexpadFindBarHighlight")
    /// Match ranges this bar painted, per layout manager, so clearing removes
    /// only its own ranges instead of sweeping .backgroundColor over the whole
    /// buffer (and over the incremental search bar's paint).
    var paintedRangesByLayoutManager: [ObjectIdentifier: [NSRange]] = [:]
    // Wrap is on by default (historical behaviour) but now switchable; the
    // other options were previously unreachable from the UI at all.
    var searchOptions: SearchOptions = [.wrapAround]
    var lastQuery = ""

    /// Literal / Extended / Regex are mutually exclusive, like Notepad++'s
    /// search-mode radios. Extended is a literal search over translated
    /// escapes, not an add-on to regex.
    enum SearchMode {
        case literal
        case extended
        case regex
    }
    var searchMode: SearchMode = .literal

    /// Original selection captured when "In selection" starts, so selecting a
    /// match does not shrink the search scope to that match on the next pass.
    var selectionScope: NSRange?
    /// The range we last selected to show a match. Used to tell "the user
    /// selected this" apart from "the find bar selected this".
    var lastSelectedMatchRange: NSRange?

    /// Document identity and text revision that `allMatches` describes. Find
    /// Next compares them and re-searches instead of trusting a list built for
    /// an older buffer (the bar can be closed while the user keeps typing).
    var matchesDocumentID: UUID?
    var matchesRevision: Int = -1

    // Notepad++-style find history. Newest first; cap at searchHistoryLimit.
    static let searchHistoryKey = "HexpadFindSearchHistory"
    /// Match case is a find-bar preference, so it survives closing the bar and
    /// relaunching the app through UserDefaults, next to the query history.
    static let matchCaseDefaultsKey = "HexpadFindMatchCase"
    static let searchHistoryLimit = 10
    var searchHistory: [String] = []
    var historyIndex: Int?

    // Observers for document changes
    var documentChangeObserver: NSObjectProtocol?
    var tabSelectionObserver: NSObjectProtocol?

    /// Debounce for live full-buffer searches in large documents. Small docs
    /// stay immediate so counts remain instant. Shared with Incremental Search
    /// through ``SearchBarTiming``.
    var pendingFindWorkItem: DispatchWorkItem?
    static let debounceInterval = SearchBarTiming.debounceInterval

    override init(frame frameRect: NSRect) {
        searchField = NSSearchField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        replaceField = NSSearchField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        regexButton = NSButton(frame: NSRect(x: 0, y: 0, width: 60, height: 24))
        extendedButton = NSButton(frame: NSRect(x: 0, y: 0, width: 78, height: 24))
        literalButton = NSButton(frame: NSRect(x: 0, y: 0, width: 60, height: 24))
        matchCaseButton = NSButton(frame: NSRect(x: 0, y: 0, width: 88, height: 24))
        wholeWordButton = NSButton(frame: NSRect(x: 0, y: 0, width: 82, height: 24))
        inSelectionButton = NSButton(frame: NSRect(x: 0, y: 0, width: 86, height: 24))
        matchCountLabel = NSTextField(labelWithString: "")
        wrapButton = NSButton(frame: NSRect(x: 0, y: 0, width: 62, height: 24))
        findNextButton = NSButton(frame: NSRect(x: 0, y: 0, width: 70, height: 24))
        findPrevButton = NSButton(frame: NSRect(x: 0, y: 0, width: 90, height: 24))
        replaceButton = NSButton(frame: NSRect(x: 0, y: 0, width: 70, height: 24))
        replaceAllButton = NSButton(frame: NSRect(x: 0, y: 0, width: 80, height: 24))
        closeButton = NSButton(frame: NSRect(x: 0, y: 0, width: 24, height: 24))

        super.init(frame: frameRect)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Direct references injected by MainWindowController. The responder-chain walks
    // are fallbacks only: sibling views (EditorContainer) never appear in the
    // responder chain, so without injection editorContainer resolved nil forever.
    weak var tabStoreRef: TabStore?
    weak var editorRef: EditorContainer?
    var isFinding = false

    var tabStore: TabStore? {
        if let tabStoreRef { return tabStoreRef }
        var responder: NSResponder? = self.nextResponder
        while let current = responder {
            if let controller = current as? MainWindowController {
                return controller.tabStore
            }
            responder = current.nextResponder
        }
        return nil
    }

    var editorContainer: EditorContainer? {
        if let editorRef { return editorRef }
        // Sibling views are not in the responder chain; walk the view hierarchy as fallback.
        if let root = window?.contentView {
            if let container = findEditorContainer(in: root) { return container }
        }
        return nil
    }

    private func findEditorContainer(in view: NSView) -> EditorContainer? {
        if let container = view as? EditorContainer { return container }
        for sub in view.subviews {
            if let container = findEditorContainer(in: sub) { return container }
        }
        return nil
    }

    deinit {
        pendingFindWorkItem?.cancel()
        if let observer = documentChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = tabSelectionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
