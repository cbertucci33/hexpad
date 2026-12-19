import AppKit
import HexpadKit

/// The resolved answer to Move to Trash's dirty-document save prompt. Passing
/// this into the trash core keeps the NSAlert as the only untested seam: tests
/// drive the core directly with `.save` / `.discard` / `.cancel`.
enum TrashPromptResolution {
    case save
    case discard
    case cancel
}

/// The resolved answer to the "file changed on disk" prompt shown before a save
/// would overwrite another program's changes. Like `TrashPromptResolution`,
/// passing the already-resolved choice into the prompt-free core keeps the
/// NSAlert as the only untested seam.
enum ExternalChangeResolution {
    case saveAnyway
    case reload
    case cancel
}

/// Bounded per-document syntax-highlighting state for split view.
///
/// The token cache and the painted viewport belong to one buffer, not to the
/// window. With two different documents in a split and sync scrolling, a single
/// shared store saw an alternating document on every wheel event: it reset its
/// tokens, cleared the other pane's band and re-tokenized the viewport each
/// time. Keeping a small LRU per document makes both panes stay warm while
/// bounding memory to `capacity` stores.
final class SyntaxHighlightCache {

    struct Entry {
        weak var document: DocumentModel?
        var lastHighlightedRange: NSRange
        let store: TokenStore
    }

    /// Documents kept warm. Split view shows two; two extra slots absorb the
    /// usual tab back-and-forth without holding a store for every open tab.
    static let defaultCapacity = 4

    let capacity: Int
    private var entries: [UUID: Entry] = [:]
    /// Least-recently-used first.
    private var order: [UUID] = []

    init(capacity: Int = SyntaxHighlightCache.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// Number of live entries (test seam).
    var count: Int {
        purgeDeallocated()
        return entries.count
    }

    func contains(_ document: DocumentModel) -> Bool {
        entries[document.id]?.document === document
    }

    /// Existing entry marked most-recently-used, or `nil` when this document
    /// has no cache yet.
    func existingEntry(for document: DocumentModel) -> Entry? {
        guard let entry = entries[document.id], entry.document === document else {
            return nil
        }
        touch(document.id)
        return entry
    }

    /// The document's entry, creating and evicting as needed.
    ///
    /// `isNew` is true only when the document was not already cached. Callers
    /// use it the way the old single-document pipeline used "document changed":
    /// a new entry starts with no painted range and a fresh token store.
    func entry(for document: DocumentModel) -> (entry: Entry, isNew: Bool) {
        if let entry = existingEntry(for: document) {
            return (entry, false)
        }

        let entry = Entry(document: document,
                          lastHighlightedRange: NSRange(location: 0, length: 0),
                          store: TokenStore(language: .plain))
        entries[document.id] = entry
        order.removeAll { $0 == document.id }
        order.append(document.id)
        evictIfNeeded()
        return (entry, true)
    }

    func setLastHighlightedRange(_ range: NSRange, for document: DocumentModel) {
        guard var entry = entries[document.id], entry.document === document else { return }
        entry.lastHighlightedRange = range
        entries[document.id] = entry
    }

    func removeAll() {
        entries.removeAll()
        order.removeAll()
    }

    private func touch(_ id: UUID) {
        order.removeAll { $0 == id }
        order.append(id)
    }

    private func evictIfNeeded() {
        purgeDeallocated()
        while entries.count > capacity, let oldest = order.first {
            order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }

    /// Drops entries whose document was closed. The entry also keeps its store
    /// alive, so pruning here is what bounds memory after tabs close.
    private func purgeDeallocated() {
        order.removeAll { id in
            guard let entry = entries[id] else { return true }
            if entry.document == nil {
                entries.removeValue(forKey: id)
                return true
            }
            return false
        }
    }
}

class MainWindowController: NSViewController {
    
    /// The two tab groups. Two independent TabStore instances (rather than one
    /// store with group membership) keep every existing command path working
    /// against "the focused store"; a tab move between groups is a document
    /// move between the two stores. Group 1 always exists; group 2 is created by
    /// View > Toggle Split View and starts empty.
    private let primaryPane = TabGroupPane(group: .primary)
    private var secondaryPane: TabGroupPane?
    private(set) var focusedGroup: TabGroup = .primary

    /// True for a window opened with File > New Window. Additional windows do
    /// not write the (single) session on their own; the app delegate merges
    /// every window into one snapshot on quit and when a window closes.
    var isAdditionalWindow = false

    /// First-bind state per group. A fresh empty pane still needs its theme and
    /// preferences applied once even when its document id is nil.
    private var hasBoundPrimaryPane = false
    private var hasBoundSecondaryPane = false

    /// The focused group's store. With the split closed this is group 1, which
    /// is exactly the old single-store behaviour.
    var tabStore: TabStore { activePane.tabStore }

    private var activePane: TabGroupPane {
        focusedGroup == .secondary ? (secondaryPane ?? primaryPane) : primaryPane
    }

    var allPanes: [TabGroupPane] {  // harness-visible (was private)
        secondaryPane.map { [primaryPane, $0] } ?? [primaryPane]
    }

    /// Panes with the focused one last, for passes whose shared end state must
    /// belong to the editor that can receive keystrokes (highlighting).
    private var panesFocusedLast: [TabGroupPane] {
        focusedGroup == .primary ? Array(allPanes.reversed()) : allPanes
    }

    var isSplitViewOpen: Bool { secondaryPane != nil }

    // MARK: - Window modes (V19e)

    /// N++ View menu parity. Always on Top is a plain window-level state.
    /// Post-It and Distraction Free hide window chrome and are expressed as a
    /// mode so `updateLayout` has one authority for bar heights and margins.
    /// Both are per-window and reset on launch (nothing is persisted).
    enum ChromeMode {
        case normal
        case postIt
        case distractionFree
    }

    private(set) var chromeMode: ChromeMode = .normal
    private(set) var isAlwaysOnTop = false

    /// Post-It chrome captured on entry, restored verbatim on exit. The saved
    /// frame is reapplied after the toolbar/style-mask edits, which otherwise
    /// make AppKit resize the window to keep the content area stable.
    private var savedWindowChrome: (toolbar: NSToolbar?,
                                    titleVisibility: NSWindow.TitleVisibility,
                                    titlebarAppearsTransparent: Bool,
                                    hadFullSizeContentView: Bool,
                                    frame: NSRect)?

    /// Watches the user leaving full screen while in Distraction Free (Escape or
    /// the green button), so the mode cannot outlive the full-screen state it
    /// depends on.
    private var windowModeObserver: NSObjectProtocol?

    var mainWindow: MainWindow?
    var recentFilesManager: RecentFilesManager?

    /// Menu/keybinding layer for the editor commands. The registry itself is
    /// Kit-owned; this controller only resolves and applies its commands to the
    /// selected document. It is one instance for the whole window, so its
    /// line-comment prefix is retargeted whenever the focused document's
    /// language changes (see ``updateEditor(forceRebind:)``).
    private var commandRegistry = CommandRegistry.default

    /// The line-comment prefix for `document`'s language, read from its lexer
    /// definition's comment metadata. `nil` (unknown or metadata-less language)
    /// makes the registry's line-comment command a no-op - no guessed fallback
    /// since P17f's no-fallback contract.
    private func commentPrefix(for document: DocumentModel?) -> String? {
        CommentPrefixResolver.lineCommentPrefix(for: document)
    }

    /// The macro being recorded (or the last one stopped). This is the one
    /// place recording state lives. `performCommand` is the single capture
    /// point that feeds it: line edits, bookmark commands, Tools (hash and
    /// date/time), Line Ops and the view-only fold/wrap commands all funnel
    /// through it, so no macro-recordable action can reach the editor without
    /// being recorded while this model is recording.
    ///
    /// Recording and replay are deliberately asymmetric for view-only commands.
    /// Text commands (everything except fold-all/unfold-all/toggle-word-wrap)
    /// replay through `MacroModel` against document state. View commands are
    /// recorded and can be replayed as no-ops only: folding and wrapping live in
    /// the editor view, not in `DocumentState`, so a replay reports those steps
    /// as skipped instead of silently pretending they ran.
    private(set) var macroRecorder = MacroModel(name: "Macro")

    /// The most recent recording or saved macro played, used by Play Last Macro.
    private(set) var lastMacro: MacroModel?

    /// Pending timer that clears a transient window-subtitle status flash.
    private var statusFlashWorkItem: DispatchWorkItem?

    /// Wave 5B — Edit > Change History. One pure Kit model per document, keyed
    /// by the document's stable id, so split panes keep independent histories
    /// and switching tabs never loses save points. The controller only feeds
    /// the models from the app's save and text-change seams.
    private var changeHistories: [UUID: ChangeHistoryModel] = [:]

    /// Suppresses the "modified" capture while a history revert writes its
    /// snapshot back into the buffer (a revert is not a fresh user edit).
    private var isRevertingHistory = false

    /// Suppresses the "modified" capture while a disk reload replaces the
    /// buffer. A reload is a new clean baseline, not an edit the user made.
    private var isReloadingDocument = false

    /// The text view backing the focused document. Exposed for menu
    /// validation/action tests in the app test bundle.
    var editorTextView: NSTextView? { editorContainer?.textView }

    /// The focused editor, exposed for menu validation and app tests that need
    /// to inspect the multi-caret state a Search command produced.
    var focusedEditor: EditorContainer? { editorContainer }

    /// The current find query. These commands deliberately reuse the FindBar's
    /// field the same way `showDocumentSearchResults` does; they do not own a
    /// second query store.
    var findQuery: String { findBar?.searchField.stringValue ?? "" }

    /// Whether the macro recorder is currently appending commands.
    var isRecordingMacro: Bool { macroRecorder.isRecording }
    
    // Subviews. The focused group's views are reached through these computed
    // names, so the existing command paths follow focus without a second copy
    // of each action.
    var editorContainer: EditorContainer? { activePane.editor }
    /// Exposed for app tests (chrome-mode layout assertions); nothing outside
    /// this controller may mutate it.
    private(set) var statusBar: StatusBar?
    /// Exposed for app tests (find-bar counts/highlight behaviour) and refreshed
    /// only through `refreshChrome`'s injected refs.
    private(set) var findBar: FindBar?
    /// Search > Incremental Search (Cmd+I). A separate bar with its own query,
    /// deliberately isolated from `findBar`'s field/history/match list.
    private(set) var incrementalSearchBar: IncrementalSearchBar?
    private var dividerView: NSView?
    /// Routes clicks in either group's editor/tab bar to ``focusGroup(_:)``.
    private var mouseDownMonitor: Any?

    /// Reused document switcher overlay (N++ style). Created on first use so a
    /// window with no documents never pays for it.
    private var docSwitcherController: DocSwitcherWindowController?

    /// Word completion popup and its transient state. Created on first use;
    /// `wordCompletionPrefixRange` is the UTF-16 range before the caret being
    /// completed, so acceptance can replace exactly the typed prefix.
    private var wordCompletionPopupController: WordCompletionPopupController?
    private var wordCompletionCandidates: [String] = []
    private var wordCompletionSelectedIndex = 0
    private var wordCompletionPrefixRange = NSRange(location: NSNotFound, length: 0)
    /// The prefix text that produced `wordCompletionCandidates`; acceptance
    /// refuses to overwrite when the buffer no longer matches it.
    private var wordCompletionPrefix: String = ""
    /// Set while accepting a candidate: the resulting `textDidChange` must
    /// not immediately re-show suggestions for the completed word.
    private var wordCompletionSuppressNextRefresh = false

    /// Call-tip popup and its transient state. Created on first use;
    /// `callTipAnchorRange` is the UTF-16 range of the function name through
    /// its opening `(` that the current tip was computed for.
    private var callTipPopupController: CallTipPopupController?
    private var callTipSignatures: [FunctionSignature] = []
    private var callTipSelectedIndex = 0
    private var callTipAnchorRange = NSRange(location: NSNotFound, length: 0)

    /// View > Synchronize Scrolling. Defaults to on and is remembered in
    /// UserDefaults, alongside the other view-only state that is not part of
    /// the document/session model.
    private(set) var synchronizeScrolling: Bool = {
        UserDefaults.standard.object(forKey: "synchronizeScrolling") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "synchronizeScrolling")
    }()

    /// View > Synchronize Across Views. While on, the zoom commands step every
    /// open editor together; while off they only reach the focused editor, as
    /// they always have. Persisted and defaulted like `synchronizeScrolling`.
    private(set) var synchronizeZoom: Bool = {
        UserDefaults.standard.object(forKey: "synchronizeZoom") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "synchronizeZoom")
    }()

    /// Re-entrancy guard for the leader/follower scroll pair. Set while the
    /// follower is being scrolled; the follower's own coalesced viewport
    /// notification is ignored, so one wheel event cannot bounce between panes.
    private var isPropagatingScroll = false

    /// Single reusable Function List panel. The View item is nil-targeted, so
    /// this controller owns both the toggle and the no-document validation.
    private var functionListController: FunctionListWindowController?
    /// Docked Function List sidebar on the left edge of the content view. Its
    /// visibility is session-only state, deliberately not a preference.
    private var functionListSidebar: FunctionListSidebarView?
    private var dockedFunctionListVisible = false
    /// Single reusable Document List panel (N++ View > Document List).
    private var documentListController: DocumentListWindowController?
    /// Reusable Open Folder as Workspace listing panel. v1 is a flat recursive
    /// list; tree expansion, watching and persistence are deferred.
    private var workspacePanelController: WorkspacePanelController?
    /// Debounces outline rebuilds while typing. The panel is a view of the
    /// document, so bursts of edits should produce one model scan, not one per
    /// keystroke.
    private var functionListRefreshWorkItem: DispatchWorkItem?
    /// Block-based observer token for NSTextView selection changes; drives the
    /// status bar's live Ln/Col display.
    private var textSelectionObserver: NSObjectProtocol?

    // Syntax highlighting pipeline: one sparse token cache for the selected
    // document, plus the last attributed range, so a keystroke or scroll never
    // resets the whole buffer.
    //
    // Token style edits are remapped as they arrive (the ranges are model
    // state), but the temporary-attribute repaint that follows is layout work.
    // It must not run inside `NSTextStorage`'s own editing pass, so the repaint
    // is coalesced to the next run-loop turn, one pass per burst of edits.
    private var pendingTokenStyleDocuments: Set<UUID> = []
    private var tokenStyleApplyScheduled = false

    /// Harness-visible so tests can assert per-document retention; the
    /// controller is its only production writer.
    let syntaxHighlightCache = SyntaxHighlightCache()
    private var docThemeNames: [UUID: String] = [:]
    private var pendingEditRange: NSRange?

    /// Re-entrancy guard for Auto-close. Inserting the pair calls back into
    /// `shouldChangeTextIn`, which must not auto-close the pair a second time.
    private var isInsertingAutoClose = false

    /// Persisted user preferences. Loaded once at controller creation and kept
    /// current by the `.preferencesDidChange` observer, so every bind and
    /// re-highlight reads one value instead of the file.
    private(set) var preferences = PreferencesStore.load()

    /// Periodic backup timer; non-nil only while periodic backup is enabled.
    /// Internal (not private) so app tests can fire/inspect it.
    var periodicBackupTimer: Timer?

    /// Most-recently-used tab order for the focused group. Document ids (not
    /// indices) so closing or reordering tabs cannot silently retarget an
    /// entry. Used only when `preferences.mruTabSwitching` is on.
    private var mruOrder = MRUOrder<UUID>()
    
    // MARK: - Init
    
    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    init(window: MainWindow) {
        self.mainWindow = window
        super.init(nibName: nil, bundle: nil)
    }
    
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        setupUI()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        addNewTab()
        setupNotificationObservers()
        startFileWatching()
        updatePeriodicBackupTimer()
    }

    deinit {
        periodicBackupTimer?.invalidate()
        periodicBackupTimer = nil
        stopFileWatching()
        statusFlashWorkItem?.cancel()
        statusFlashWorkItem = nil
        if let monitor = mouseDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
        NotificationCenter.default.removeObserver(self)
        if let observer = textSelectionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = windowModeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    private func setupNotificationObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleTabCloseRequested(_:)), name: NSNotification.Name("TabCloseRequested"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDocumentModified(_:)), name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        // Programmatic edits (find/replace, line ops, reloads) mutate the shared
        // storage directly, so they never reach the NSTextView delegate. Watch
        // the model to refresh highlighting, dirty dots, and the status bar.
        NotificationCenter.default.addObserver(self, selector: #selector(handleModelTextChange(_:)), name: DocumentModel.textDidChangeNotification, object: nil)
        // Token style ranges are offsets, so every character edit must move
        // them: typing, programmatic edits, undo and multi-caret all reach this
        // storage notice. Watching the storage (rather than only the text
        // delegate) keeps the ranges aligned with the buffer the model owns.
        NotificationCenter.default.addObserver(self, selector: #selector(handleTokenStyleEdit(_:)), name: NSTextStorage.didProcessEditingNotification, object: nil)
        // Any close path (menu toggle, Escape, × button) must restore the
        // editor to full height. Previously nothing observed this notice.
        NotificationCenter.default.addObserver(self, selector: #selector(handleFindBarClosed(_:)), name: NSNotification.Name("FindBarClosed"), object: nil)
        // Preferences are saved from their own window; the controller applies
        // them to whichever editor is on screen, so a change made there is not
        // lost on the next tab switch.
        NotificationCenter.default.addObserver(self, selector: #selector(handlePreferencesDidChange(_:)), name: .preferencesDidChange, object: nil)
        // Style Configurator saves/deletes/imports user themes without touching
        // preferences. Repaint every open pane from the new theme files.
        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeDidChange(_:)), name: .hexpadThemeDidChange, object: nil)
        // Live Ln/Col: caret moves (arrows, clicks, typing, find navigation,
        // programmatic selection) all post this notification from the text view.
        textSelectionObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("NSTextViewDidChangeSelectionNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateStatusBar()
        }
        // Clicking in either group focuses it. A local monitor is enough here
        // because the groups are siblings in this window; the event still runs
        // its normal dispatch afterwards, so caret placement is unaffected.
        mouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.noteMouseDownForFocus(event)
            return event
        }
        // Distraction Free relies on the system full-screen transition. If the
        // user leaves full screen some other way (Escape, green button), the
        // mode must not stay on with chrome hidden in a windowed frame.
        windowModeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleWindowDidExitFullScreen(notification)
        }
        // The completion popup is a non-key panel; when this window resigns
        // key status it must not linger over another window's editor.
        NotificationCenter.default.addObserver(self, selector: #selector(handleWindowDidResignKey(_:)), name: NSWindow.didResignKeyNotification, object: nil)
    }

    @objc private func handleWindowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === view.window else { return }
        dismissWordCompletion()
        dismissCallTip()
    }

    /// Focuses the group whose tab bar or editor contains the click. Clicks on
    /// the shared chrome (find bar, status bar, divider) leave focus alone, so
    /// the find bar keeps acting on the group the user last edited.
    private func noteMouseDownForFocus(_ event: NSEvent) {
        guard isSplitViewOpen, let window = view.window, event.window === window else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        if primaryPane.editor.frame.contains(point) || primaryPane.tabScrollView.frame.contains(point) {
            focusGroup(.primary)
        } else if let secondary = secondaryPane,
                  secondary.editor.frame.contains(point) || secondary.tabScrollView.frame.contains(point) {
            focusGroup(.secondary)
        }
    }

    @objc private func handleFindBarClosed(_ notification: Notification) {
        updateLayout()
        if let editor = editorContainer {
            view.window?.makeFirstResponder(editor.textView)
        }
    }

    /// Applies a live preference change to the selected editor.
    ///
    /// This is the single live-apply path: `PreferencesStore` posts
    /// `.preferencesDidChange` with the normalized value, and observers apply
    /// that value directly. Nothing re-reads the file or applies preferences a
    /// second time, so font, wrap, and theme can never be applied twice or in
    /// two different orders.
    ///
    /// Font and theme are global editor settings. Word wrap is still owned by
    /// each document (`DocumentModel.editorState`), so changing the preference
    /// goes through ``EditorContainer/setWordWrapEnabled(_:)``, which writes the
    /// value through to the selected tab, making it that tab's explicit value;
    /// other tabs keep their own state and new tabs use the preference as their
    /// default.
    @objc private func handlePreferencesDidChange(_ notification: Notification) {
        guard let updated = notification.object as? Preferences else { return }
        let previous = preferences
        // The notification object is the value the store normalized before
        // writing, so this is the applied truth; do not re-read from disk.
        preferences = updated.normalized()
        guard previous != preferences else { return }

        // Font and wrap are per editor container; theme is applied through the
        // highlighting pass. Every open group is updated so switching groups
        // never shows a stale font or palette.
        for pane in allPanes {
            pane.editor.setBodyFont(PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                                    size: preferences.fontSize))

            if previous.wordWrap != preferences.wordWrap {
                // Write-through: the container persists the new value on its
                // bound document. A direct text view or model write here would
                // be a second, order-dependent path.
                pane.editor.setWordWrapEnabled(preferences.wordWrap)
            }

            if previous.minimapVisible != preferences.minimapVisible {
                // The document map is global, not per document, so every pane
                // picks up the change immediately (including the unfocused
                // split group).
                pane.editor.setMinimapVisible(preferences.minimapVisible)
            }

            if previous.showWhitespace != preferences.showWhitespace
                || previous.showEOL != preferences.showEOL
                || previous.showIndentGuide != preferences.showIndentGuide
                || previous.tabSize != preferences.tabSize {
                // Show Symbol options are global and viewport-rendered, so the
                // same push covers every tab and the unfocused split group.
                pane.editor.setShowSymbols(showWhitespace: preferences.showWhitespace,
                                           showEOL: preferences.showEOL,
                                           showIndentGuide: preferences.showIndentGuide,
                                           tabSize: preferences.tabSize)
            }

            if previous.smartHighlightEnabled != preferences.smartHighlightEnabled
                || previous.matchTagHighlightEnabled != preferences.matchTagHighlightEnabled {
                pane.editor.smartHighlightEnabled = preferences.smartHighlightEnabled
                pane.editor.matchTagHighlightEnabled = preferences.matchTagHighlightEnabled
            }

            if previous.currentLineIndicator != preferences.currentLineIndicator
                || previous.currentLineFrameWidth != preferences.currentLineFrameWidth
                || previous.caretWidth != preferences.caretWidth
                || previous.caretStyle != preferences.caretStyle {
                pane.editor.setCaretAndCurrentLineAppearance(
                    currentLineIndicator: CurrentLineIndicator(rawValue: preferences.currentLineIndicator) ?? .none,
                    currentLineFrameWidth: preferences.currentLineFrameWidth,
                    caretWidth: preferences.caretWidth,
                    caretStyle: CaretStyle(rawValue: preferences.caretStyle) ?? .line)
            }
        }

        if previous.theme != preferences.theme {
            for pane in panesFocusedLast {
                if let doc = pane.tabStore.selectedDocument {
                    rehighlightAll(in: pane.editor, document: doc)
                }
            }
        }

        // Tab bar chrome is applied live: hiding reserves no layout slot, and
        // the interaction/label options take effect on the next reload.
        if previous.showTabBar != preferences.showTabBar {
            updateLayout()
        }
        if previous.showTabBar != preferences.showTabBar
            || previous.lockTabBar != preferences.lockTabBar
            || previous.doubleClickTabCloses != preferences.doubleClickTabCloses
            || previous.maxTabLabelLength != preferences.maxTabLabelLength {
            refreshTabBar()
        }
        if !preferences.wordCompletionEnabled {
            dismissWordCompletion()
        }
        dismissCallTip()
        if previous.periodicBackupEnabled != preferences.periodicBackupEnabled
            || previous.periodicBackupIntervalMinutes != preferences.periodicBackupIntervalMinutes {
            updatePeriodicBackupTimer()
        }
    }

    /// Repaints every open editor after the Style Configurator saves, deletes,
    /// or imports a user theme. `applyPreferences()` refreshes the active
    /// document; the remaining panes are re-tokenized so a split window does
    /// not keep the previous palette in its unfocused group.
    @objc private func handleThemeDidChange(_ notification: Notification) {
        applyPreferences()
        for pane in allPanes where pane !== activePane {
            guard let doc = pane.tabStore.selectedDocument else { continue }
            rehighlightAll(in: pane.editor, document: doc)
        }
    }

    // MARK: - Backup

    /// (Re)starts the periodic backup timer from the current preferences,
    /// cancelling any existing timer. When periodic backup is off the timer
    /// stays cancelled. Starting also takes an immediate snapshot pass so
    /// dirty buffers are protected without waiting a full interval.
    func updatePeriodicBackupTimer() {
        periodicBackupTimer?.invalidate()
        periodicBackupTimer = nil
        guard preferences.periodicBackupEnabled else { return }
        let minutes = preferences.normalized().periodicBackupIntervalMinutes
        let timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60),
                                         repeats: true) { [weak self] _ in
            self?.performPeriodicBackup()
        }
        periodicBackupTimer = timer
        performPeriodicBackup()
    }

    /// Stops the periodic backup timer, if running.
    func stopPeriodicBackupTimer() {
        periodicBackupTimer?.invalidate()
        periodicBackupTimer = nil
    }

    /// Starts the periodic backup timer from the current preferences.
    func startPeriodicBackupTimer() {
        updatePeriodicBackupTimer()
    }

    /// Snapshots every dirty, non-empty buffer; removes stale snapshots for
    /// clean (or emptied) buffers.
    func performPeriodicBackup() {
        guard preferences.periodicBackupEnabled else {
            stopPeriodicBackupTimer()
            return
        }
        var seen: Set<UUID> = []
        for doc in allPanes.flatMap({ $0.tabStore.documents }) {
            guard seen.insert(doc.id).inserted else { continue }
            if doc.unsavedChanges && !doc.text.isEmpty {
                try? BackupManager.writePeriodicSnapshot(documentID: doc.id, text: doc.text)
            } else {
                BackupManager.removePeriodicSnapshot(documentID: doc.id)
            }
        }
    }

    private func backupBeforeSaveIfEnabled(fileURL: URL?) {
        guard preferences.backupOnSaveEnabled, let fileURL else { return }
        try? BackupManager.backupBeforeSave(fileURL: fileURL)
    }
    
    @objc private func handleTabCloseRequested(_ notification: Notification) {
        // The close button can live in either group's bar. Focus that group
        // first so the index and the save prompt act on its store.
        if let sourceBar = notification.userInfo?["tabBar"] as? TabBarView {
            if let secondaryPane, sourceBar === secondaryPane.tabBar {
                focusGroup(.secondary)
            } else if sourceBar === primaryPane.tabBar {
                focusGroup(.primary)
            }
        }
        guard let userInfo = notification.userInfo,
              let index = userInfo["index"] as? Int else { return }
        guard tabStore.count > 0, index >= 0, index < tabStore.count else { return }
        // Resolve the index to its document right here, at prompt time. The
        // sheet below can outlive the strip it opened on, so the close has to
        // land on this document wherever it is by then — not on whatever sits
        // at this index once the sheet dismisses.
        let doc = tabStore.documents[index]
        
        if doc.unsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            
            alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
                DispatchQueue.main.async {
                    switch response {
                    case .alertFirstButtonReturn: // Save
                        // Untitled docs need a save panel; doc.save() throws
                        // noFilePath for them. Only close once the save succeeded
                        // (or the user actually picked a destination).
                        if doc.isUntitled {
                            self.saveAsAndClose(doc)
                        } else {
                            // A failed write (or a cancelled/reload external-
                            // change prompt) must leave the tab open, exactly
                            // like the bulk-close sweep.
                            guard self.saveDocument(doc) else { return }
                            self.closeDocument(doc)
                        }
                    case .alertSecondButtonReturn: // Don't Save
                        self.closeDocument(doc)
                    case .alertThirdButtonReturn: // Cancel
                        break
                    default:
                        break
                    }
                }
            }
        } else {
            closeDocument(doc)
        }
    }
    
    @objc private func handleDocumentModified(_ notification: Notification) {
        // Persist the session on the same notice that refreshes the tab dots.
        // SessionStore coalesces bursts into one write, so this is not a
        // write per change.
        scheduleSessionSave()
        refreshDirtyIndicators()
        updateStatusBar()
        updateWindowTitle()
    }

    /// Keeps token style ranges aligned with character edits.
    ///
    /// Mirrors ``EditorContainer``'s bookmark remapping: NSTextStorage reports
    /// the post-edit range plus the length delta, which gives the pre-edit
    /// ``FoldTextEdit``. A whole-buffer replacement has no meaningful range
    /// mapping, so the styles are revalidated (clipped/dropped) instead.
    @objc private func handleTokenStyleEdit(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage,
              storage.editedMask.contains(.editedCharacters) else { return }

        let documents = allPanes.flatMap { $0.tabStore.documents }
        // Identity check only: a lazily restored tab has no storage yet, and
        // this notification fires for the bound buffer. Reading `textStorage`
        // here would materialize every open tab on the first keystroke.
        guard let doc = documents.first(where: { $0.textStorageIfLoaded === storage }),
              !doc.editorState.tokenStyleState.isEmpty else { return }

        let insertedLength = storage.editedRange.length
        let replacedLength = max(0, insertedLength - storage.changeInLength)
        let edit = FoldTextEdit(location: storage.editedRange.location,
                                replacedLength: replacedLength,
                                insertedLength: insertedLength)
        let oldLength = storage.length - storage.changeInLength

        if edit.location == 0, edit.replacedLength > 0, edit.replacedLength >= oldLength {
            doc.editorState.tokenStyleState = doc.editorState.tokenStyleState
                .revalidated(in: doc.text)
        } else {
            doc.editorState.tokenStyleState = doc.editorState.tokenStyleState
                .remapped(from: doc.text, for: edit, to: doc.text)
        }

        // The remap above is pure range bookkeeping. `applyTokenStyles` writes
        // temporary attributes, which is layout work: doing it here would re-enter
        // TextKit from inside its editing notification. Defer it to the next
        // run-loop turn and let a burst of edits share one repaint.
        scheduleTokenStyleApply(for: doc)
    }

    /// Coalesces token-style repaints after character edits.
    ///
    /// The state has already been remapped synchronously by
    /// ``handleTokenStyleEdit(_:)``, so the deferred pass only reads the latest
    /// state; an edit later in the same turn is folded into the same repaint.
    private func scheduleTokenStyleApply(for doc: DocumentModel) {
        pendingTokenStyleDocuments.insert(doc.id)
        guard !tokenStyleApplyScheduled else { return }
        tokenStyleApplyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.tokenStyleApplyScheduled = false
            let pending = self.pendingTokenStyleDocuments
            self.pendingTokenStyleDocuments.removeAll()
            for id in pending {
                guard let doc = self.allPanes
                    .flatMap({ $0.tabStore.documents })
                    .first(where: { $0.id == id }),
                      let pane = self.allPanes.first(where: {
                          $0.editor.textView.textStorage === doc.textStorage
                      }) else { continue }
                // The typing path may already have repainted this state after
                // the edit (it compares the applied state too). Skip that case
                // so a keystroke never pays for two full-buffer rewrites.
                guard pane.editor.textView.tokenStyleState != doc.editorState.tokenStyleState
                else { continue }
                pane.editor.textView.applyTokenStyles(doc.editorState.tokenStyleState,
                                                      theme: self.theme(for: pane.editor))
            }
        }
    }

    @objc private func handleModelTextChange(_ notification: Notification) {
        guard let doc = notification.object as? DocumentModel else { return }

        // Wave 5B: the one "modified" capture seam. Typing republishes this
        // notice from textDidChange with the edited range; programmatic edits
        // post it from the model without one. Coalescing into one menu row per
        // burst lives in ChangeHistoryModel; every edit still advances its
        // since-save count.
        let editedRange = (notification.userInfo?["editedRange"] as? NSValue)?.rangeValue
        recordTextMutation(for: doc, editedRange: editedRange)

        // Typing reaches this path too (NSTextViewDelegate republishes the
        // model notice), so this is the keystroke-driven session save. The
        // store's debounce collapses a typing burst into one write.
        scheduleSessionSave()

        // The Function List is a view of the same buffer: coalesce outline
        // rebuilds here, before the typing-specific early return below, so both
        // typing and programmatic edits keep it live.
        scheduleFunctionListUpdate()

        // Typing posts this notice from textDidChange after it has already
        // incrementally re-highlighted and refreshed the chrome. Handling it
        // again here would tokenize the same edit twice and refresh the tab
        // bar/status bar twice per keystroke. Other observers (FindBar gets
        // the original notification directly) still see the change.
        if notification.userInfo?["editedRange"] != nil {
            return
        }

        if doc === tabStore.selectedDocument, let editor = editorContainer {
            // Programmatic edits (find/replace, line ops, reloads) can replace
            // the whole buffer. Forget the theme record so the next pass
            // re-attributes the full storage, not just the visible band.
            docThemeNames.removeValue(forKey: doc.id)
            applySyntaxHighlighting(to: editor, for: doc, forceReset: true)
        }
        // Tab dirty dots, the status bar, and FindBar counts all key off this.
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
    }
    
    // MARK: - UI Setup
    
    private func setupUI() {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // Group 1. A pane owns its tab bar, scroll view and editor, so opening
        // group 2 later is the same construction plus a divider.
        view.addSubview(primaryPane.tabScrollView)
        view.addSubview(primaryPane.editor)
        wire(primaryPane)
        
        let status = StatusBar()
        view.addSubview(status)
        statusBar = status
        status.autoresizingMask = [.width, .maxYMargin]
        status.onToggleOverwriteMode = { [weak self] in
            self?.toggleOverwriteMode()
        }
        
        let find = FindBar()
        view.addSubview(find)
        findBar = find
        find.tabStoreRef = primaryPane.tabStore
        find.editorRef = primaryPane.editor
        find.setupObservers()

        let incremental = IncrementalSearchBar()
        incremental.onClose = { [weak self] in
            self?.incrementalSearchBarDidHide()
        }
        view.addSubview(incremental)
        incrementalSearchBar = incremental

        updateLayout()
    }

    /// Connects a pane's editor and tab bar to the controller. Shared by both
    /// groups so they cannot drift in what they wire.
    private func wire(_ pane: TabGroupPane) {
        pane.editor.textView.delegate = self
        let group = pane.group
        pane.editor.onViewportChange = { [weak self] in
            self?.handleViewportChange(in: group)
        }
        pane.editor.onAppearanceChange = { [weak self] in
            self?.handleAppearanceChange()
        }

        let ruler = pane.editor.ruler as? LineNumberGutter
        ruler?.setClickHandler { [weak self] charIndex, anchorCharIndex in
            self?.selectCharacter(charIndex, anchorCharIndex: anchorCharIndex)
        }
        ruler?.onToggleFold = { [weak self] line in
            _ = self?.editorContainer?.toggleFold(atLine: line)
        }
        ruler?.onExpandFoldSubtree = { [weak self] line in
            _ = self?.editorContainer?.expandFoldSubtree(atLine: line)
        }
        ruler?.onCollapseFoldSubtree = { [weak self] line in
            _ = self?.editorContainer?.collapseFoldSubtree(atLine: line)
        }

        pane.tabBar.onFocus = { [weak self] in
            self?.focusGroup(group)
        }
        pane.tabBar.onChange = { [weak self] in
            self?.handlePaneTabChange()
        }
        pane.tabBar.onNewTabRequested = { [weak self] in self?.addNewTab() }
        pane.tabBar.onSwitchTab = { [weak self] direction in
            if direction > 0 { self?.selectNextTab() } else { self?.selectPreviousTab() }
        }
        pane.tabBar.contextMenuProvider = { [weak self] index in
            guard let self else { return nil }
            // Every action and every validation reads the focused group's
            // activePane store. Focus this pane *before* building the menu so
            // a right-click in the other split group acts on that tab.
            self.focusGroup(group)
            return self.buildTabContextMenu(for: index)
        }
    }

    /// Notepad++'s tab context menu, built from the very same selectors and
    /// targets the File/View menus use. Delegate actions are explicitly
    /// targeted so `HexpadAppDelegate.validateMenuItem` (close scopes,
    /// containing-folder) owns their grey-out; controller actions stay
    /// nil-targeted so `MainWindowController.validateMenuItem` owns theirs.
    func buildTabContextMenu(for index: Int,
                             delegate: HexpadAppDelegate? = nil) -> NSMenu {
        let delegate = delegate ?? (NSApp.delegate as? HexpadAppDelegate)
        // `index` identifies the clicked tab for the caller; every action
        // itself runs against the focused group's selected document.
        let menu = NSMenu(title: "Tab")

        func delegateItem(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = delegate
            return item
        }
        func responderItem(_ title: String, _ action: Selector) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: "")
        }

        // Close group.
        menu.addItem(delegateItem("Close Tab", #selector(HexpadAppDelegate.closeTab)))
        menu.addItem(delegateItem("Close All Tabs", #selector(HexpadAppDelegate.closeAllTabs)))
        menu.addItem(delegateItem("Close All but Active Document",
                                  #selector(HexpadAppDelegate.closeAllButActiveDocument)))
        menu.addItem(delegateItem("Close All to the Left",
                                  #selector(HexpadAppDelegate.closeAllDocumentsToLeft)))
        menu.addItem(delegateItem("Close All to the Right",
                                  #selector(HexpadAppDelegate.closeAllDocumentsToRight)))
        menu.addItem(delegateItem("Close All Unchanged",
                                  #selector(HexpadAppDelegate.closeAllUnchangedDocuments)))

        menu.addItem(.separator())

        // Save / reload / print group. Rename… and Save a Copy As are the
        // same-day-shipped File-menu commands; delegate-targeted like Save /
        // Save As above so their validation and confirmations run through
        // HexpadAppDelegate.
        menu.addItem(delegateItem("Save", #selector(HexpadAppDelegate.saveFile)))
        menu.addItem(delegateItem("Save As...", #selector(HexpadAppDelegate.saveAsFile)))
        menu.addItem(delegateItem("Rename…", #selector(HexpadAppDelegate.renameFile(_:))))
        menu.addItem(delegateItem("Save a Copy As",
                                  #selector(HexpadAppDelegate.saveACopyAs(_:))))
        menu.addItem(responderItem("Reload from Disk",
                                   #selector(MainWindowController.reloadActiveDocument(_:))))
        menu.addItem(responderItem("Print…",
                                   #selector(MainWindowController.printDocument(_:))))

        menu.addItem(.separator())

        // Open Containing Folder group, identical leaves to File menu.
        let containingItem = NSMenuItem(title: "Open Containing Folder",
                                        action: nil,
                                        keyEquivalent: "")
        let containingMenu = NSMenu(title: "Open Containing Folder")
        containingMenu.addItem(responderItem(
            "Finder", #selector(HexpadAppDelegate.openContainingFolderInFinder(_:))))
        containingMenu.addItem(responderItem(
            "Terminal", #selector(HexpadAppDelegate.openContainingFolderInTerminal(_:))))
        containingItem.submenu = containingMenu
        menu.addItem(containingItem)

        menu.addItem(.separator())

        // Move group: Move to Trash is the File-menu command (delegate-targeted
        // like the other save/close items).
        menu.addItem(responderItem("Move to Other View",
                                   #selector(MainWindowController.moveToOtherView(_:))))
        // Clone to Other View only exists while the other view is open —
        // mirrors Move's validation but hides the item entirely when split is
        // closed (TabContextMenuTests pin the exact closed-split contents).
        if isSplitViewOpen {
            menu.addItem(responderItem("Clone to Other View",
                                       #selector(MainWindowController.cloneDocumentToOtherView(_:))))
        }
        menu.addItem(responderItem("Move Tab to Start",
                                   #selector(MainWindowController.moveTabToStart(_:))))
        menu.addItem(responderItem("Move Tab to End",
                                   #selector(MainWindowController.moveTabToEnd(_:))))
        menu.addItem(delegateItem("Move to Trash",
                                  #selector(HexpadAppDelegate.moveToTrash(_:))))

        // Notepad++ puts Read-Only near the end of the tab menu. The item is a
        // checkmarked toggle of the focused document; its state is read here so
        // the next hover shows the right value.
        let readOnlyItem = delegateItem("Read-Only",
                                        #selector(HexpadAppDelegate.toggleReadOnly))
        readOnlyItem.state = tabStore.selectedDocument?.isReadOnly == true ? .on : .off
        menu.addItem(readOnlyItem)

        menu.addItem(.separator())
        // Sort By: the same submenu builder as Window > Sort By — same ten
        // commands and representedObject/tag encoding — so the controller's
        // sortDocumentsBy(_:) handles them identically.
        menu.addItem(TabSortMenu.makeItem())
        return menu
    }
    
    private func updateLayout() {
        guard let status = statusBar else { return }

        // Post-It and Distraction Free collapse the tab bar and status bar to
        // zero height: the layout slot disappears, not just the paint. The
        // views themselves are untouched apart from visibility. The Settings
        // "Show tab bar" preference collapses only the tab bar the same way.
        let chromeHidden = chromeMode != .normal
        let distractionFree = chromeMode == .distractionFree
        let tabBarVisible = !chromeHidden && preferences.showTabBar
        let tabBarHeight: CGFloat = tabBarVisible ? 32 : 0
        let statusHeight: CGFloat = chromeHidden ? 0 : 22

        // The find bar is a tool, but "only the editor" includes it while chrome
        // is hidden. Its own `isVisible` flag is preserved so leaving the mode
        // restores exactly what the user had open.
        let findVisible = !chromeHidden && (findBar?.isVisible ?? false)
        findBar?.isHidden = !findVisible
        let findHeight = findBar?.preferredHeight(for: view.bounds.width) ?? 36
        let topInset = tabBarHeight + (findVisible ? findHeight : 0)
        let height = view.bounds.height
        let width = view.bounds.width

        // The docked Function List reserves its width on the left. Like the
        // find bar it yields to the chrome-less modes without losing its own
        // visibility flag, so leaving Post-It/Distraction Free restores it.
        // Everything below (split halves, divider, find bar) keeps working
        // from the reduced content width.
        let functionListVisible = !chromeHidden && isFunctionListSidebarVisible
        let functionListWidth = functionListVisible ? FunctionListSidebarView.preferredWidth : 0

        // Distraction Free pads the text column ~15% on each side (N++'s wide
        // margins). The inset applies to the whole content area, so a split
        // view keeps both groups side by side inside the margins.
        let horizontalInset = distractionFree ? floor(width * 0.15) : 0
        let contentX = horizontalInset + functionListWidth
        let contentWidth = max(0, width - horizontalInset * 2 - functionListWidth)

        if let sidebar = functionListSidebar {
            sidebar.isHidden = !functionListVisible
            sidebar.frame = functionListVisible
                ? NSRect(x: horizontalInset,
                         y: statusHeight,
                         width: functionListWidth,
                         height: max(0, height - statusHeight))
                : .zero
        }

        // The divider is one point of chrome between the two groups. Keeping
        // the single-group widths untouched when the split is closed preserves
        // the original layout math exactly.
        let dividerWidth: CGFloat = isSplitViewOpen ? 1 : 0
        let primaryWidth = isSplitViewOpen
            ? max(0, floor((contentWidth - dividerWidth) / 2))
            : contentWidth

        layoutPane(primaryPane,
                   x: contentX,
                   width: primaryWidth,
                   height: height,
                   topInset: topInset,
                   statusHeight: statusHeight,
                   tabBarHeight: tabBarHeight,
                   hidesTabBar: !tabBarVisible)

        let editorTop = height - topInset
        let editorHeight = max(editorTop - statusHeight, 100)

        if let secondary = secondaryPane {
            let x = contentX + primaryWidth + dividerWidth
            layoutPane(secondary,
                       x: x,
                       width: max(0, contentWidth - primaryWidth - dividerWidth),
                       height: height,
                       topInset: topInset,
                       statusHeight: statusHeight,
                       tabBarHeight: tabBarHeight,
                       hidesTabBar: !tabBarVisible)
            dividerView?.isHidden = false
            dividerView?.frame = NSRect(x: contentX + primaryWidth,
                                        y: statusHeight,
                                        width: dividerWidth,
                                        height: editorHeight)
        } else {
            dividerView?.isHidden = true
        }

        findBar?.frame = findVisible
            ? NSRect(x: contentX,
                     y: max(statusHeight, height - topInset),
                     width: contentWidth,
                     height: findHeight)
            : .zero

        // Incremental search floats over the focused editor's top-right corner
        // instead of reserving layout space, so opening it never reflows text.
        if let incremental = incrementalSearchBar {
            incremental.isHidden = chromeHidden || !incremental.isVisible
            if incremental.isVisible && !chromeHidden {
                let editorFrame = activePane.editor.frame
                let barWidth = min(380, max(220, editorFrame.width - 16))
                incremental.frame = NSRect(x: editorFrame.maxX - barWidth - 8,
                                           y: max(statusHeight, editorFrame.maxY - IncrementalSearchBar.preferredHeight - 6),
                                           width: barWidth,
                                           height: IncrementalSearchBar.preferredHeight)
            }
        }

        status.isHidden = chromeHidden
        status.frame = chromeHidden
            ? .zero
            : NSRect(x: 0, y: 0, width: width, height: statusHeight)
    }

    /// Lays out one group's tab bar and editor inside its horizontal slice.
    /// `hidesTabBar` zeroes the tab bar container's slot: the bar keeps its own
    /// frame so tab buttons stay correctly sized when the mode ends.
    private func layoutPane(_ pane: TabGroupPane,
                            x: CGFloat,
                            width: CGFloat,
                            height: CGFloat,
                            topInset: CGFloat,
                            statusHeight: CGFloat,
                            tabBarHeight: CGFloat,
                            hidesTabBar: Bool) {
        if hidesTabBar {
            pane.tabScrollView.frame = .zero
            pane.tabScrollView.isHidden = true
            pane.tabBar.isHidden = true
        } else {
            pane.tabScrollView.isHidden = false
            pane.tabBar.isHidden = false
            pane.tabScrollView.frame = NSRect(x: x,
                                              y: max(0, height - tabBarHeight),
                                              width: width,
                                              height: tabBarHeight)
            pane.tabBar.frame.size.height = tabBarHeight
            pane.tabBar.fitWidthToClip()
            pane.tabBar.updateOverflowState()
        }

        let editorTop = height - topInset
        let editorHeight = max(editorTop - statusHeight, 100)
        pane.editor.frame = NSRect(x: x,
                                   y: statusHeight,
                                   width: width,
                                   height: editorHeight)
    }

    /// Resizing the window used to leave every subview at its launch frame
    /// (all autoresizingMask 0, updateLayout only ran on toggle), so the tab bar
    /// and find bar ended up above the visible content area.
    override func viewDidLayout() {
        super.viewDidLayout()
        updateLayout()
    }
    
    // MARK: - Tab Management
    
    func addNewTab() {
        let doc = DocumentModel(text: "",
                                encoding: preferences.defaultEncoding,
                                eolType: preferences.defaultEOL)
        // The preference is the default for a document that has no persisted
        // editor state of its own. Restored tabs keep the state the session
        // stored; this only seeds newly created buffers. The same applies to
        // the encoding and line endings chosen in Settings > Editor.
        doc.wordWrapEnabled = preferences.wordWrap
        tabStore.addDocument(doc)
        refreshTabBar()
        noteTabActivated()
        updateEditor()
        updateStatusBar()
        postTabSelectionDidChange()
    }
    
    func openFile() {
        let panel = NSOpenPanel()
        panel.title = "Open File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // Accept any file type so users can open documents of arbitrary kind.
        
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFile(atURL: url)
    }
    
    /// Open a file from a path string (used by Open Recent menu). No-op if file doesn't exist.
    func openFile(atPath path: String) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        let url = URL(fileURLWithPath: path)
        openFile(atURL: url)
    }
    
    /// Open a file and reveal a byte/char range (Find in Files jump target).
    func openFileAt(url: URL, revealing range: NSRange) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        openFile(atURL: url)
        guard let editor = editorContainer else { return }
        let length = (editor.textView.string as NSString).length
        guard range.location <= length else { return }
        let clamped = NSRange(location: range.location, length: min(range.length, length - range.location))
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeFirstResponder(editor.textView)
    }

    private func openFile(atURL url: URL) {
        // Dedupe: if a tab already shows this file, switch to that tab instead of
        // opening a second one. A dirty buffer keeps the user's unsaved edits;
        // a clean one may have changed on disk since it was opened, so reload it
        // through the same path the external-change watcher uses before focusing.
        // Both split groups are searched: two DocumentModels for one path would
        // be two independent buffers and undo stacks for the same file.
        if let existing = existingOpenDocument(forPath: url.path) {
            let existingDoc = existing.document
            var didReload = false
            if !existingDoc.unsavedChanges {
                switch reloadDocument(existingDoc, from: url) {
                case .reloaded:
                    didReload = true
                case .unchanged:
                    break
                case .failed(let reason):
                    // The buffer was not replaced. Keep it as-is (and keep its
                    // clean baseline honest) instead of pretending the disk
                    // text was loaded.
                    showError("Failed to reload \(existingDoc.name): \(reason)")
                }
            }
            // Focus the owning group before selecting: all tab commands act on
            // the focused store, and the match may live in the other group.
            focusGroup(existing.pane.group)
            selectTab(at: existing.index)
            if didReload {
                // The reload swapped the buffer, so force the chrome to re-read
                // the new text even when the tab was already selected (selectTab
                // early-returns in that case and would skip the refresh).
                refreshTabBar()
                updateEditor(forceRebind: true)
                updateStatusBar()
            }
            recentFilesManager?.addRecent(url.path)
            return
        }

        do {
            let data = try Data(contentsOf: url)
            let encoding = EncodingDetective.detect(data)
            // Strip a leading BOM before decoding: String(data:encoding:) with
            // an explicit UTF-16LE decoder keeps U+FEFF in the buffer, which
            // showed up as a stray character at position 0.
            guard let text = EncodingDetective.decodeForEditing(data, as: encoding) else {
                // Opening a blank buffer backed by the real path would destroy
                // the file on the next save: refuse the open instead.
                showError("Failed to open file \(url.lastPathComponent): its bytes are not valid \(encoding).")
                return
            }
            // A recognized extension always wins; only unknown/plain-text
            // files are sniffed, so opening modern-language sources never
            // triggers a spurious Language Mismatch prompt.
            let finalLang = ContentSniffer.resolveLanguage(
                fileName: url.lastPathComponent,
                data: data
            )
            var resolvedName = finalLang.rawValue
            if finalLang == .plain,
               let udlName = UserDefineLangStore.languageName(forFileName: url.lastPathComponent) {
                resolvedName = udlName
            }

            let doc = DocumentModel(text: text, filePath: url, encoding: encoding)
            doc.keepsBOM = EncodingDetective.detectBOM(of: data) != nil
            doc.setLanguage(resolvedName)
            // A file opened now is a new tab: the word-wrap preference is its
            // default. A restored session keeps the per-document value.
            doc.wordWrapEnabled = preferences.wordWrap
            tabStore.addDocument(doc)
            refreshTabBar()
            updateEditor()
            updateStatusBar()
            recentFilesManager?.addRecent(url.path)
        } catch {
            showError("Failed to open file: \(error.localizedDescription)")
        }
    }
    
    /// The open tab showing `path`, searching both split groups. The focused
    /// group is searched first so a legacy state that somehow holds two tabs for
    /// one file still resolves to the one the user is looking at.
    private func existingOpenDocument(forPath path: String)
        -> (pane: TabGroupPane, index: Int, document: DocumentModel)? {
        let panes = [activePane] + allPanes.filter { $0 !== activePane }
        for pane in panes {
            if let index = pane.tabStore.documents.firstIndex(where: { $0.filePath?.path == path }) {
                return (pane, index, pane.tabStore.documents[index])
            }
        }
        return nil
    }

    // MARK: - Edit > Change History (Wave 5B)

    /// The history for `document`, created on first use. Kept here rather than
    /// on `DocumentModel` so the Kit model stays a pure, app-agnostic type.
    func history(for document: DocumentModel) -> ChangeHistoryModel {
        if let existing = changeHistories[document.id] { return existing }
        let created = ChangeHistoryModel()
        changeHistories[document.id] = created
        return created
    }

    /// Appends a save point holding the buffer text at the instant the write
    /// succeeded, then rebaselines the external-change watcher onto the file
    /// we just wrote. Every successful `save()` / `saveAs(to:)` call site below
    /// calls this; Save a Copy deliberately does not (it retargets nothing).
    func recordSavePoint(for document: DocumentModel) {
        history(for: document).recordSaved(snapshot: document.text)
        // Our own write moves the file's modification date. Without this the
        // watcher keeps its pre-save baseline (T0), sees T1 on the next tick
        // while the user has typed on, and flags our own save as an external
        // change — prompting "changed on disk" on the following save.
        // Save As retargets `filePath` before returning, so this follows the
        // document onto its new path.
        rebaselineWatcher(for: document)
    }

    /// Moves the external-change watcher's baseline to the file's current
    /// modification date. Internal so app tests can drive it directly: it is
    /// the one seam that keeps a successful write from being mistaken for
    /// another program's edit. A missing/unreadable file (or an untitled
    /// buffer) leaves the baseline untouched.
    func rebaselineWatcher(for document: DocumentModel) {
        guard let path = document.filePath?.path,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let modDate = attrs[.modificationDate] as? Date else { return }
        seenModDates[document.id] = modDate
    }

    /// The single text-mutation capture hook. Typing republishes the model's
    /// notice from `textDidChange`, and programmatic edits post it directly,
    /// so both bursts arrive here; the model's 2s window coalesces them into
    /// menu rows while the since-save log keeps every edit.
    private func recordTextMutation(for document: DocumentModel,
                                    editedRange: NSRange? = nil) {
        guard !isRevertingHistory, !isReloadingDocument else { return }
        history(for: document).recordModified(in: editedRange)
    }

    /// Edit > Change History > "Saved on …". Reverts the focused buffer to the
    /// exact snapshot and leaves it dirty: the reverted text is an older save
    /// that was never written back to disk, so the tab must still prompt to save
    /// on Close/quit and persist its modified state in the session. Comparing
    /// against the file here is not cheaply available, so dirty is the honest
    /// signal. Notifies chrome so the tab and status bar reflect the change.
    @objc func revertToHistoryEntry(_ sender: NSMenuItem) {
        guard let doc = tabStore.selectedDocument,
              let entry = sender.representedObject as? ChangeHistoryEntry,
              entry.isSaved,
              !doc.isReadOnly,
              let snapshot = history(for: doc).snapshot(for: entry) else { return }

        isRevertingHistory = true
        defer { isRevertingHistory = false }
        // replaceAllText routes through replaceCharacters, which already marks
        // the buffer dirty. Do NOT clear it: no write happened, so the tab
        // differs from its file and Close/quit must still offer to save.
        doc.replaceAllText(with: snapshot)
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: doc)
        refreshTabBar()
        updateStatusBar()
    }

    func saveFile() {
        guard let doc = tabStore.selectedDocument else { return }
        if doc.isUntitled {
            saveAsFile()
            return
        }
        // Never silently overwrite another program's version: the conflict
        // prompt decides whether to write, reload, or abort this save.
        guard applyExternalChange(externalChangeResolution(for: doc), to: doc) else { return }
        backupBeforeSaveIfEnabled(fileURL: doc.filePath)
        do {
            try doc.save()
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            doc.setModified(false)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
        }
    }

    func saveAsFile() {
        let panel = NSSavePanel()
        panel.title = "Save As"
        panel.nameFieldStringValue = tabStore.selectedDocument?.name ?? "Untitled"
        
        guard panel.runModal() == .OK, let url = panel.url else { return }
        
        guard let doc = tabStore.selectedDocument else { return }
        let oldPath = doc.filePath?.path
        backupBeforeSaveIfEnabled(fileURL: url)
        do {
            try doc.saveAs(to: url)
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            reDetectLanguageAfterSave(doc, url: url)
            recordSavePoint(for: doc)
            recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
        }
    }

    /// Re-runs language detection against the new name and contents after a
    /// Save As. Resets styling only when the resolved language actually
    /// changes, so ordinary saves stay untouched.
    private func reDetectLanguageAfterSave(_ doc: DocumentModel, url: URL) {
        let data = Data(doc.text.utf8)
        let resolved = ContentSniffer.resolveLanguage(fileName: url.lastPathComponent, data: data)
        var resolvedName = resolved.rawValue
        if resolved == .plain,
           let udlName = UserDefineLangStore.languageName(forFileName: url.lastPathComponent) {
            resolvedName = udlName
        }
        guard resolvedName != doc.language else { return }
        doc.setLanguage(resolvedName)
        docThemeNames.removeValue(forKey: doc.id)
        if tabStore.selectedDocument?.id == doc.id {
            updateEditor(forceRebind: true)
        }
    }

    // MARK: - Save a Copy / Rename (P16c)

    /// File > Save a Copy As. The save panel is the only untested seam:
    /// `saveACopy(to:)` is the URL-driven path the tests exercise.
    func saveACopyAs() {
        let panel = NSSavePanel()
        panel.title = "Save a Copy As"
        panel.nameFieldStringValue = tabStore.selectedDocument?.name ?? "Untitled"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveACopy(to: url)
    }

    /// Writes the focused buffer to `url` with the exact bytes a normal Save
    /// would emit, without retargeting the document. No path/name change, no
    /// dirty reset, no recents update: the tab stays the untouched original.
    func saveACopy(to url: URL) {
        guard let doc = tabStore.selectedDocument else { return }
        do {
            try writeDocumentBytes(of: doc, to: url)
        } catch {
            showError("Failed to save a copy: \(error.localizedDescription)")
        }
    }

    /// Byte-faithful write for Save a Copy As. The model's `encodedData()` is
    /// private to HexpadKit, so we route a throwaway snapshot (same text, save
    /// encoding, EOL style and BOM flag) through the model's own `saveAs(to:)`.
    /// That reuses the identical encoding/BOM/EOL write helper used by Save and
    /// Save As while leaving the live document's state completely untouched.
    func writeDocumentBytes(of doc: DocumentModel, to url: URL) throws {
        let snapshot = DocumentModel(text: doc.text,
                                     filePath: doc.filePath,
                                     encoding: doc.encoding,
                                     eolType: doc.eolType)
        snapshot.name = doc.name
        snapshot.keepsBOM = doc.keepsBOM
        if snapshot.saveEncoding != doc.saveEncoding {
            try snapshot.convertEncoding(to: doc.saveEncoding)
        }
        try snapshot.saveAs(to: url)
    }

    /// File > Rename…. Uses an NSSavePanel seeded with the current name; the
    /// panel is the only untested seam (`renameSelectedDocument(to:)` is the
    /// URL-driven core).
    func renameFile() {
        let panel = NSSavePanel()
        panel.title = "Rename"
        panel.nameFieldStringValue = tabStore.selectedDocument?.name ?? "Untitled"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        renameSelectedDocument(to: url)
    }

    /// Moves a file-backed document's file on disk and retargets the open tab
    /// in place: new path/name, the bytes that were already on disk (a rename
    /// never saves the buffer) and a saved modification date that still matches
    /// them, while a dirty buffer stays dirty (N++ semantics). Untitled
    /// documents follow the ordinary Save As path and simply gain a path and
    /// name. The tab is never closed, even though the logic overlaps
    /// `saveAsAndClose`.
    func renameSelectedDocument(to url: URL) {
        guard let doc = tabStore.selectedDocument else { return }

        if doc.isUntitled {
            let oldPath = doc.filePath?.path
            backupBeforeSaveIfEnabled(fileURL: url)
            do {
                try doc.saveAs(to: url)
                BackupManager.removePeriodicSnapshot(documentID: doc.id)
                recordSavePoint(for: doc)
                recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
                NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
                refreshTabBar()
                updateStatusBar()
            } catch {
                showError("Failed to save file: \(error.localizedDescription)")
            }
            return
        }

        guard let oldURL = doc.filePath, oldURL.path != url.path else { return }

        let wasDirty = doc.unsavedChanges
        let hadPendingConversion = doc.hasPendingSaveConversion
        // The pending "Convert to" is one shared flag for two kinds; capture
        // which one is waiting so the restore below puts back the same kind.
        let pendingSaveEncoding = doc.saveEncoding
        let pendingEOLType = doc.eolType
        do {
            // A rename must not silently save the buffer: capture the bytes
            // already on disk first. `saveAs(to:)` is the model's only public
            // way to retarget filePath, so let it update path/name, then put
            // the captured bytes straight back under the new name.
            let savedBytes = try Data(contentsOf: oldURL)
            let attrs = try? FileManager.default.attributesOfItem(atPath: oldURL.path)
            let modDate = attrs?[.modificationDate] as? Date
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            // Copy rather than move: the original stays at the old path until
            // the new name holds those bytes again, so no failure in between
            // can leave the buffer's bytes as the only copy on disk.
            try FileManager.default.copyItem(at: oldURL, to: url)
            do {
                try doc.saveAs(to: url)
            } catch {
                // saveAs writes before it retargets: the tab still points at
                // the old path, so drop the copy and leave disk as it was.
                try? FileManager.default.removeItem(at: url)
                throw error
            }
            do {
                try savedBytes.write(to: url, options: .atomic)
            } catch {
                // The original bytes are still at the old path: free the
                // buffer's copy and move them into place, so a failed write
                // cannot leave the unsaved buffer on disk while we report it.
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: oldURL, to: url)
            }
            // The new name holds the original bytes again, so their
            // modification date belongs with them: the external-change watcher
            // and Sort by Saved Date both read it, and a rename is not a
            // change on disk. Best effort — the rename has already happened.
            if let modDate {
                try? FileManager.default.setAttributes([.modificationDate: modDate],
                                                      ofItemAtPath: url.path)
            }
            // The watcher is keyed by document id and the baseline moves with
            // the path. A rename saves nothing, so this cannot go through
            // recordSavePoint (that would invent a save point), but the old
            // path's baseline must follow the bytes to the new one.
            rebaselineWatcher(for: doc)
            if FileManager.default.fileExists(atPath: oldURL.path) {
                try FileManager.default.removeItem(at: oldURL)
            }
            if wasDirty {
                // The bytes under the new name are the old ones, not the
                // buffer, so the document stays dirty: clearing it would rebase
                // the saved baseline onto unsaved text.
                doc.setModified(true)
            } else {
                // Only a clean buffer's bytes match what is on disk, so this is
                // the one case allowed to clear dirty — it also refreshes the
                // saved date from the renamed file.
                doc.setModified(false)
            }
            if hadPendingConversion {
                // Restore the conversion in the kind it was waiting: saveAs
                // cleared the shared pending flag, while the encode/EOL targets
                // it points at survive, so an encoding conversion must not come
                // back as an EOL conversion.
                if pendingSaveEncoding != doc.encoding {
                    try? doc.convertEncoding(to: pendingSaveEncoding)
                }
                if !doc.hasPendingSaveConversion {
                    // EOL kind — or convertEncoding refused to re-validate the
                    // target: put the shared flag back so the conversion is
                    // not silently dropped.
                    doc.convertEOL(to: pendingEOLType)
                }
            }

            recentFilesManager?.replaceRecent(oldPath: oldURL.path, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
        } catch {
            showError("Failed to rename file: \(error.localizedDescription)")
        }
    }
    
    // MARK: - External Change Conflicts

    /// Answers the conflict when `doc`'s backing file changed on disk while the
    /// buffer held unsaved edits. Documents without the flag always save: the
    /// prompt must not appear on the ordinary path. `externalChangeResolver`
    /// answers headlessly; otherwise the user gets Save Anyway / Reload / Cancel.
    func externalChangeResolution(for doc: DocumentModel) -> ExternalChangeResolution {
        guard doc.hasExternalChange else { return .saveAnyway }
        // Tail mode owns the conflict: the watcher reloads the file and this
        // path must never surprise the user with the "changed on disk" alert.
        // The watcher always runs (there is only the Tools > Monitor File tail
        // toggle now), so skipping the prompt can never silently write over an
        // unseen disk edit on a tailed document.
        if isFileMonitoring(doc) { return .saveAnyway }
        if let externalChangeResolver {
            return externalChangeResolver(doc)
        }

        let alert = NSAlert()
        alert.messageText = "\(doc.name) changed on disk"
        alert.informativeText = "This file changed on disk while you were editing. Saving now will overwrite those changes."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save Anyway")
        alert.addButton(withTitle: "Reload")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .saveAnyway
        case .alertSecondButtonReturn: return .reload
        default: return .cancel
        }
    }

    /// Prompt-free core of the conflict decision: applies `resolution` before a
    /// save and returns true when the caller should write the buffer. `.reload`
    /// swaps in the on-disk text through the existing reload path (which keeps
    /// bookmarks and folds) and skips the write; `.cancel` skips the write and
    /// leaves the buffer untouched.
    @discardableResult
    func applyExternalChange(_ resolution: ExternalChangeResolution,
                             to doc: DocumentModel) -> Bool {
        switch resolution {
        case .saveAnyway:
            return true
        case .cancel:
            return false
        case .reload:
            // Reload either swaps in the disk text or fails with a message.
            // Either way this save is abandoned, so the buffer is never
            // overwritten with text the user did not choose; on failure
            // reloadDocumentFromDisk leaves the buffer dirty.
            _ = reloadDocumentFromDisk(doc)
            return false
        }
    }

    // MARK: - Save All

    /// File > Save All. Writes every dirty file-backed document in both tab
    /// groups through the ordinary save path. Untitled buffers are skipped
    /// (saving one needs a name, so that remains a per-tab Save As); a failed
    /// write does not stop the sweep and all failures are reported afterwards.
    /// The menu item stays enabled even with nothing dirty, like N++.
    ///
    /// Dialog-free: this is the signature headless tests drive. Interactive
    /// callers (File > Save All, the quit prompt) use
    /// ``saveAllDocuments(quitting:failures:)`` and surface the messages
    /// themselves.
    @discardableResult
    func saveAllDocuments() -> Bool {
        var ignoredFailures: [String] = []
        return saveAllDocuments(quitting: false, failures: &ignoredFailures)
    }

    /// Dialog-free core behind Save All: performs the sweep, appends one
    /// message per failed write to `failures`, and returns whether every write
    /// landed. No modal here — a headless test would block forever — so the
    /// interactive callers show the alert after this returns. The one exception
    /// is a document whose file changed on disk: ``externalChangeResolution(for:)``
    /// asks before overwriting, and Cancel skips that document (aborting the
    /// whole sweep only when `quitting`, so quit keeps its abort semantics).
    @discardableResult
    func saveAllDocuments(quitting: Bool, failures: inout [String]) -> Bool {
        var saveFailures: [String] = []
        var savedAny = false
        var cancelled = false

        for doc in allPanes.flatMap({ $0.tabStore.documents }) {
            guard doc.unsavedChanges else { continue }
            if doc.filePath != nil {
                let resolution = externalChangeResolution(for: doc)
                if applyExternalChange(resolution, to: doc) {
                    backupBeforeSaveIfEnabled(fileURL: doc.filePath)
                    do {
                        try doc.save()
                        BackupManager.removePeriodicSnapshot(documentID: doc.id)
                        recordSavePoint(for: doc)
                        savedAny = true
                    } catch {
                        saveFailures.append("\(doc.name): \(error.localizedDescription)")
                    }
                } else if case .cancel = resolution {
                    // Abort this doc; a quit sweep must also abort, while an
                    // ordinary Save All keeps going with the remaining docs.
                    cancelled = true
                    if quitting { break }
                }
            } else {
                // Untitled: prompt for a destination.
                let panel = NSSavePanel()
                panel.title = "Save As"
                panel.nameFieldStringValue = doc.name
                guard panel.runModal() == .OK, let url = panel.url else {
                    cancelled = true
                    if quitting { break }
                    continue
                }
                if saveDocument(doc, to: url) {
                    savedAny = true
                } else {
                    saveFailures.append("\(doc.name): save failed")
                }
            }
        }

        failures.append(contentsOf: saveFailures)

        guard savedAny || !saveFailures.isEmpty else {
            return !cancelled
        }
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        refreshTabBar()
        updateStatusBar()

        return !cancelled && saveFailures.isEmpty
    }

    /// URL-driven core behind Save All's untitled branch: writes `doc` to `url`,
    /// retargets the tab, updates recents and clears dirty state. Returns true
    /// on success. No panel, no close.
    @discardableResult
    func saveDocument(_ doc: DocumentModel, to url: URL) -> Bool {
        let oldPath = doc.filePath?.path
        backupBeforeSaveIfEnabled(fileURL: url)
        do {
            try doc.saveAs(to: url)
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            reDetectLanguageAfterSave(doc, url: url)
            recordSavePoint(for: doc)
            recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
            return true
        } catch {
            // No modal here: this helper runs inside Save All sweeps and
            // headless tests, where a modal NSAlert blocks the main thread.
            // Callers (saveAllDocuments) collect and surface failures.
            return false
        }
    }

    /// Alias matching the untitled-save naming used by some callers/tests.
    @discardableResult
    func saveUntitledDocument(_ doc: DocumentModel, to url: URL) -> Bool {
        saveDocument(doc, to: url)
    }

    // MARK: - Workspace

    /// File > Open Folder as Workspace…. Picks a folder and shows a flat,
    /// recursively built list of text-ish files. Double-clicking a row opens
    /// it in the focused group's editor through the normal open path.
    func openFolderAsWorkspace() {
        let panel = NSOpenPanel()
        panel.title = "Open Folder as Workspace"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let workspace: WorkspacePanelController
        if let existing = workspacePanelController {
            existing.update(rootURL: url)
            workspace = existing
        } else {
            let created = WorkspacePanelController(rootURL: url)
            created.onOpenFile = { [weak self] path in
                guard let self else { return }
                self.openFile(atPath: path)
                self.view.window?.makeKeyAndOrderFront(nil)
            }
            workspacePanelController = created
            workspace = created
        }
        workspace.showWindow(nil)
        workspace.window?.makeKeyAndOrderFront(nil)
    }

    /// Ensures a workspace panel exists, reusing the existing one.
    private func ensureWorkspacePanel() -> WorkspacePanelController {
        if let existing = workspacePanelController {
            return existing
        }
        let created = WorkspacePanelController(rootURL: URL(fileURLWithPath: NSHomeDirectory()), performInitialScan: false)
        created.onOpenFile = { [weak self] path in
            guard let self else { return }
            self.openFile(atPath: path)
            self.view.window?.makeKeyAndOrderFront(nil)
        }
        workspacePanelController = created
        return created
    }

    /// File > Open Project Workspace…. Picks a .wkspc file and shows it in the
    /// workspace panel. Malformed XML shows an alert and leaves the current tree intact.
    @objc func openProjectWorkspace() {
        let panel = NSOpenPanel()
        panel.title = "Open Project Workspace"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedFileTypes = ["wkspc"]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let loaded = try ProjectWorkspace.load(from: url)
            let workspace = ensureWorkspacePanel()
            // Replacing the tree throws away unsaved project edits: ask first.
            guard workspace.confirmReplacingWorkspace() else { return }
            workspace.show(workspace: loaded, url: url)
            workspace.showWindow(nil)
            workspace.window?.makeKeyAndOrderFront(nil)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not open project workspace"
            alert.informativeText = "The file is not a valid .wkspc workspace.\n\n\(error.localizedDescription)"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    /// File > Save Project Workspace…. Writes the current project workspace to a picked .wkspc.
    @objc func saveProjectWorkspace() {
        guard let panelController = workspacePanelController, panelController.hasProjectWorkspace else {
            NSSound.beep()
            return
        }
        let savePanel = NSSavePanel()
        savePanel.title = "Save Project Workspace"
        savePanel.allowedFileTypes = ["wkspc"]
        savePanel.nameFieldStringValue = panelController.suggestedWorkspaceFileName
        guard savePanel.runModal() == .OK, let url = savePanel.url else { return }
        do {
            try panelController.saveWorkspace(to: url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not save project workspace"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    // MARK: - Workspace panel toggle (Wave 6)

    /// View > Folder as Workspace. Toggles the existing workspace panel:
    /// hides it when visible, otherwise opens the picker and shows it (the
    /// openFolderAsWorkspace path). No panel yet + cancel = no-op.
    @objc func toggleWorkspacePanel(_ sender: Any?) {
        if let panel = workspacePanelController, panel.window?.isVisible == true {
            panel.close()
            return
        }
        openFolderAsWorkspace()
    }

    /// The toggle is enabled whenever the app can show the panel (always);
    /// the checkmark reflects live panel visibility.
    func isWorkspacePanelVisible() -> Bool {
        workspacePanelController?.window?.isVisible == true
    }

    /// Test seam (WorkspaceToggleTests): inject a panel without the modal
    /// picker.
    func setWorkspacePanelControllerForTest(_ panel: WorkspacePanelController) {
        workspacePanelController = panel
    }

    // MARK: - Reload from Disk

    /// File > Reload from Disk. Reuses the external-change reload path. A clean
    /// buffer reloads silently; a dirty one asks before discarding edits.
    /// Validation disables the item when the focused tab has no file.
    @objc func reloadActiveDocument(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }

        if doc.unsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Discard unsaved changes to \(doc.name)?"
            alert.informativeText = "The file will be reloaded from disk and your unsaved edits will be lost."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Reload")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        // The shared body surfaces a read/decode failure and leaves the buffer
        // (and its dirty flag) untouched, so a failed reload never discards the
        // edits the user just agreed to drop.
        reloadDocumentFromDisk(doc)
    }

    // MARK: - Print

    /// File > Print… (Cmd+P). Prints the focused group's current document
    /// using a custom paginated view so headers, footers and line numbers line
    /// up with the printed text.
    ///
    /// Notepad++ behaviour: if the editor has a non-empty selection, printing
    /// is selection-only. There is deliberately no prompt; the selection's
    /// presence is the choice.
    @objc func printDocument(_ sender: Any?) {
        printCurrentDocument(showsPrintPanel: true)
    }

    /// P16c-1: File > Print Now. Same paginated document/canvas as Print…, but
    /// the print panel is skipped so the focused document goes straight to the
    /// configured printer (Notepad++ semantics).
    @objc func printDocumentNow(_ sender: Any?) {
        printCurrentDocument(showsPrintPanel: false)
    }

    /// Shared print pipeline. The only difference between Print… and Print Now
    /// is whether AppKit shows the print panel; selection-only printing and the
    /// line-numbered `PrintDocumentView` are identical for both.
    private func printCurrentDocument(showsPrintPanel: Bool) {
        guard let doc = tabStore.selectedDocument,
              let editor = editorContainer else { return }

        let nsText = doc.text as NSString
        let selection = editor.textView.selectedRange
        let safeSelection = NSIntersectionRange(selection,
                                                NSRange(location: 0, length: nsText.length))

        let text: String
        let firstLine: Int
        if safeSelection.length > 0 {
            text = nsText.substring(with: safeSelection)
            // Keep printed line numbers aligned with the editor for a
            // selection: the prefix's newline count is the preceding line
            // count, so the selection starts on line count.
            let prefix = nsText.substring(to: safeSelection.location)
            firstLine = prefix.components(separatedBy: "\n").count
        } else {
            text = doc.text
            firstLine = 1
        }

        let printView = PrintDocumentView(text: text,
                                          font: editor.bodyFont,
                                          fileName: doc.name,
                                          filePath: doc.filePath?.path,
                                          showsLineNumbers: true,
                                          firstLineNumber: firstLine)

        let info = NSPrintInfo()
        info.paperSize = PrintDocumentView.pageSize
        info.orientation = .portrait
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.scalingFactor = 1
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false

        let operation = NSPrintOperation(view: printView, printInfo: info)
        operation.showsPrintPanel = showsPrintPanel
        operation.showsProgressPanel = true

        if let window = view.window ?? mainWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    /// Print… and Print Now both need a selected document.
    func canPrintDocument() -> Bool {
        tabStore.selectedDocument != nil
    }
    
    // MARK: - Move to Trash (P16d-1)
    
    /// File > Move to Trash. Notepad++ closes the tab *and* sends the backing
    /// file to the Trash. The dirty-document alert is the only untested seam:
    /// it produces a `TrashPromptResolution` and the work happens in
    /// `trashDocument(_:resolution:)`, which tests can drive headlessly.
    func trashSelectedDocument() {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }
        
        let resolution: TrashPromptResolution
        if doc.unsavedChanges {
            // Same three choices, in the same order, as the Close Tab prompt.
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: resolution = .save
            case .alertSecondButtonReturn: resolution = .discard
            default: resolution = .cancel
            }
        } else {
            resolution = .discard
        }
        
        trashDocument(doc, resolution: resolution)
    }
    
    /// Prompt-free core of Move to Trash. `resolution` is the already-resolved
    /// answer to the save question (`.discard` for a clean document). Returns
    /// true only when the file was trashed and the tab was closed; Cancel, a
    /// failed save, a failed trash, or an untitled document all leave the tab
    /// and the file untouched.
    @discardableResult
    func trashDocument(_ doc: DocumentModel, resolution: TrashPromptResolution) -> Bool {
        // Validation disables the item for untitled buffers; guard anyway so a
        // direct call can never invent a path or close the wrong tab.
        guard let oldURL = doc.filePath else { return false }
        
        if doc.unsavedChanges {
            switch resolution {
            case .cancel:
                return false
            case .discard:
                break
            case .save:
                // Save first, and only trash if that write succeeded. Trashing
                // a file whose unsaved edits were never written would lose them.
                guard saveDocument(doc) else { return false }
            }
        }
        
        do {
            try FileManager.default.trashItem(at: oldURL, resultingItemURL: nil)
        } catch {
            showError("Failed to move file to Trash: \(error.localizedDescription)")
            return false
        }
        
        // The document is clean (saved or deliberately discarded) and the file
        // is gone, so close through the exact internal path Close Tab uses.
        // No prompt here: re-running it would ask about a file we just trashed.
        if let index = tabStore.documents.firstIndex(where: { $0 === doc }) {
            closeTabAtIndex(index)
        }
        return true
    }
    
    func closeSelectedTab() {
        guard tabStore.count > 0 else { return }
        // Capture the document, not `tabStore.selectedIndex`: the prompt below
        // runs as a sheet and the strip can change while it is up. Closing by
        // identity lands on this document wherever it is now (or nowhere, if it
        // was already closed) instead of on whatever is selected when the sheet
        // dismisses.
        guard let doc = tabStore.selectedDocument else { return }
        
        if doc.unsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            
            alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
                DispatchQueue.main.async {
                    switch response {
                    case .alertFirstButtonReturn: // Save
                        // Untitled docs need a save panel; doc.save() throws
                        // noFilePath for them. Only close once the save succeeded
                        // (or the user actually picked a destination).
                        if doc.isUntitled {
                            self.saveAsAndClose(doc)
                        } else {
                            // A failed write (or a cancelled/reload external-
                            // change prompt) must leave the tab open, exactly
                            // like the bulk-close sweep.
                            guard self.saveDocument(doc) else { return }
                            self.closeDocument(doc)
                        }
                    case .alertSecondButtonReturn: // Don't Save
                        self.closeDocument(doc)
                    case .alertThirdButtonReturn: // Cancel
                        break
                    default:
                        break
                    }
                }
            }
        } else {
            closeDocument(doc)
        }
    }

    /// Save-as flow used by the close prompt for untitled docs: close the tab
    /// only when the user picked a destination and the write succeeded.
    ///
    /// Returns false when the panel was cancelled or the write failed, so a
    /// multi-tab sweep can halt instead of silently moving on.
    @discardableResult
    private func saveAsAndClose(_ doc: DocumentModel) -> Bool {
        let panel = NSSavePanel()
        panel.title = "Save As"
        panel.nameFieldStringValue = doc.name

        guard panel.runModal() == .OK, let url = panel.url else { return false }
        backupBeforeSaveIfEnabled(fileURL: url)
        do {
            let oldPath = doc.filePath?.path
            try doc.saveAs(to: url)
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            recentFilesManager?.replaceRecent(oldPath: oldPath, newPath: url.path)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
            // Close the document we just saved, not whatever tab happens to
            // be selected now (the save panel can change focus/selection).
            if let index = tabStore.documents.firstIndex(where: { $0 === doc }) {
                closeTabAtIndex(index)
            }
            return true
        } catch {
            showError("Failed to save file: \(error.localizedDescription)")
            return false
        }
    }
    
    /// Saves `doc` through the ordinary path and reports whether the write
    /// succeeded. Move to Trash needs that answer: a failed save must abort the
    /// trash rather than lose unsaved edits. Every Close caller guards it too
    /// (single-tab prompts, the bulk-close sweep and session load), so a failed
    /// or cancelled save leaves the tab open instead of dropping the buffer.
    /// A file that changed on disk asks first through the same conflict prompt
    /// as Save; Cancel or Reload leaves the buffer unsaved and returns false.
    @discardableResult
    func saveDocument(_ doc: DocumentModel) -> Bool {
        guard applyExternalChange(externalChangeResolution(for: doc), to: doc) else {
            return false
        }
        backupBeforeSaveIfEnabled(fileURL: doc.filePath)
        do {
            try doc.save()
            BackupManager.removePeriodicSnapshot(documentID: doc.id)
            recordSavePoint(for: doc)
            doc.setModified(false)
            NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
            refreshTabBar()
            updateStatusBar()
            return true
        } catch {
            // No modal for write failures: this runs in Close All sweeps and
            // headless tests, where a modal NSAlert blocks the main thread.
            // Returning false makes closeDocumentsInOrder abort the sweep
            // (data preserved).
            return false
        }
    }

    func closeTabAtIndex(_ index: Int) {
        guard tabStore.count > 0 else { return }
        let closed = (index >= 0 && index < tabStore.count) ? tabStore.documents[index] : nil
        tabStore.removeDocument(at: index)
        refreshTabBar()
        updateEditor()
        updateStatusBar()
        postTabSelectionDidChange()

        // Forget per-document caches (fold/bookmark models, theme tags, watcher
        // baselines) once the document is no longer open anywhere, so a long
        // session cannot retain every closed tab's state.
        if let closed,
           !allPanes.contains(where: { $0.tabStore.documents.contains { $0 === closed } }) {
            allPanes.forEach { $0.editor.forgetDocumentState(for: closed.id) }
            docThemeNames.removeValue(forKey: closed.id)
            seenModDates.removeValue(forKey: closed.id)
        }

        // Change histories and tail-monitoring flags are keyed by document id,
        // not by tab object, so they get their own "last one out" check. The
        // same document can be open in both split groups under one id; only
        // clear these once no group holds that id.
        if let closed {
            pruneIDKeyedCaches(for: closed)
        }

        // Refill only when the whole window is empty: closing one group's last
        // tab while the other group still has documents leaves that group empty
        // instead of spawning a tab the user did not ask for.
        if tabStore.count == 0 && allPanes.allSatisfy({ $0.tabStore.isEmpty }) {
            focusedGroup = .primary
            addNewTab()
        }
    }

    /// Drops the id-keyed per-document caches — change histories and tail
    /// monitoring — once no group still holds a document with that id. Shared by
    /// the close sweep and session load so both paths agree on when the state is
    /// really gone; a document that is still open anywhere keeps its history.
    private func pruneIDKeyedCaches(for doc: DocumentModel) {
        guard !allPanes.contains(where: { $0.tabStore.documents.contains { $0.id == doc.id } })
        else { return }
        changeHistories.removeValue(forKey: doc.id)
        BackupManager.removePeriodicSnapshot(documentID: doc.id)
        let wasTailMonitored = fileMonitoringIDs.remove(doc.id) != nil
        if wasTailMonitored, watchTimer != nil, fileMonitoringIDs.isEmpty {
            // Back to the ordinary poll cadence once the last tailed tab closes.
            startFileWatching()
        }
    }

    /// Closes `doc` in whichever group owns it. Focus follows the document so
    /// the normal close path (index, selection, chrome, empty-group handling)
    /// applies even while the other group was focused.
    func closeDocument(_ doc: DocumentModel) {
        guard let pane = allPanes.first(where: { $0.tabStore.documents.contains { $0 === doc } }),
              let index = pane.tabStore.documents.firstIndex(where: { $0 === doc }) else { return }
        focusGroup(pane.group)
        closeTabAtIndex(index)
    }
    
    func closeAllTabs() {
        // "All tabs" is window-scoped: close both split groups. Each group is
        // walked back-to-front so removing a higher index never shifts a lower
        // one into an already-processed slot.
        var queue: [(pane: TabGroupPane, doc: DocumentModel)] = []
        for pane in allPanes {
            queue.append(contentsOf: pane.tabStore.documents.reversed().map { (pane, $0) })
        }
        guard !queue.isEmpty else {
            addNewTab()
            return
        }
        closeDocumentsInOrder(queue)
    }

    /// File > Close Multiple Documents. Scope is resolved against the focused
    /// group's tab order; the sweep itself reuses the Close All prompt/close
    /// loop so each dirty document asks individually and Cancel stops the rest.
    func closeMultipleDocuments(_ scope: TabCloseScope) {
        let targets = tabStore.documents(matching: scope)
        guard !targets.isEmpty else { return }
        let pane = activePane
        closeDocumentsInOrder(targets.map { (pane, $0) })
    }

    /// Whether a Close Multiple Documents variant has anything to act on.
    func canCloseMultipleDocuments(_ scope: TabCloseScope) -> Bool {
        switch scope {
        case .unchanged:
            return tabStore.documents.contains { !$0.unsavedChanges }
        case .allButActive, .allButPinned, .toLeftOfActive, .toRightOfActive:
            return tabStore.count > 1
        }
    }

    /// Shared bulk-close sweep. Dirty docs get the same save prompt as a single
    /// close; Cancel stops the sweep and leaves the remaining tabs open.
    func closeDocumentsInOrder(_ queue: [(pane: TabGroupPane, doc: DocumentModel)]) {
        var index = 0
        var shouldContinueClosing = true

        func closeNextTab() {
            guard shouldContinueClosing, index < queue.count else { return }
            let (pane, doc) = queue[index]
            // The document may already be gone (closed while a sheet ran).
            guard pane.tabStore.documents.contains(where: { $0 === doc }) else {
                index += 1
                closeNextTab()
                return
            }

            if doc.unsavedChanges {
                let alert = NSAlert()
                alert.messageText = "Save changes to \(doc.name)?"
                alert.informativeText = "You have unsaved changes to this document."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Save")
                alert.addButton(withTitle: "Don't Save")
                alert.addButton(withTitle: "Cancel")
                
                alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
                    DispatchQueue.main.async {
                        switch response {
                        case .alertFirstButtonReturn: // Save
                            // Untitled docs need a save panel; doc.save() throws
                            // noFilePath for them. Only close once the save succeeded
                            // (or the user actually picked a destination). A
                            // cancelled panel must stop the whole sweep.
                            if doc.isUntitled {
                                self.focusGroup(pane.group)
                                guard self.saveAsAndClose(doc) else {
                                    shouldContinueClosing = false
                                    return
                                }
                            } else {
                                guard self.saveDocument(doc) else {
                                    shouldContinueClosing = false
                                    return
                                }
                                self.closeDocument(doc)
                            }
                            index += 1
                            closeNextTab()
                        case .alertSecondButtonReturn: // Don't Save
                            self.closeDocument(doc)
                            index += 1
                            closeNextTab()
                        case .alertThirdButtonReturn: // Cancel
                            shouldContinueClosing = false
                        default:
                            shouldContinueClosing = false
                        }
                    }
                }
            } else {
                closeDocument(doc)
                index += 1
                closeNextTab()
            }
        }
        
        closeNextTab()
    }

    /// Selects a tab by index and refreshes the editor/chrome. All menu and
    /// keyboard tab navigation funnels through here so undo stacks and
    /// per-document editor state are rebound exactly like a tab-bar click.
    func selectTab(at index: Int) {
        guard index >= 0, index < tabStore.count else { return }
        guard index != tabStore.selectedIndex else { return }
        tabStore.selectDocument(at: index)
        refreshTabBar()
        noteTabActivated()
        updateEditor()
        updateStatusBar()
        // Every tab-switch path shares this notice (FindBar and the tab bars
        // observe it). Posting only from the tab-bar click path left the find
        // bar's counts and highlights on the previous document after
        // Cmd+Shift+] / Cmd+1-9 / the document switcher / Open.
        postTabSelectionDidChange()
    }

    /// Announces that the focused group's selected tab changed. Kept in one
    /// place so programmatic and mouse-driven selection cannot drift again.
    private func postTabSelectionDidChange() {
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"),
                                        object: nil)
    }

    /// Wraps forward through the open tabs. Disabled with fewer than two tabs
    /// by menu validation, but still safe to call directly.
    ///
    /// With MRU tab switching on, "next" means the previously used tab rather
    /// than the positional neighbor. The stack is a simplification: it records
    /// activations only, so holding the chord toggles the two most recent tabs
    /// instead of cycling through every tab in usage order.
    func selectNextTab() {
        guard tabStore.count > 1 else { return }
        if preferences.mruTabSwitching,
           let current = tabStore.selectedDocument,
           let target = mruOrder.next(after: current.id),
           let index = tabStore.documents.firstIndex(where: { $0.id == target }) {
            selectTab(at: index)
            return
        }
        selectTab(at: (tabStore.selectedIndex + 1) % tabStore.count)
    }

    /// Wraps backward through the open tabs; with MRU on, it walks the stack in
    /// the other direction.
    func selectPreviousTab() {
        guard tabStore.count > 1 else { return }
        if preferences.mruTabSwitching,
           let current = tabStore.selectedDocument,
           let target = mruOrder.previous(after: current.id),
           let index = tabStore.documents.firstIndex(where: { $0.id == target }) {
            selectTab(at: index)
            return
        }
        selectTab(at: (tabStore.selectedIndex - 1 + tabStore.count) % tabStore.count)
    }

    @objc func selectNextTab(_ sender: Any?) {
        selectNextTab()
    }

    @objc func selectPreviousTab(_ sender: Any?) {
        selectPreviousTab()
    }

    /// Handles the Cmd+1..9 menu items; the item tag holds the 1-based tab
    /// number so one action covers all nine shortcuts.
    @objc func selectTabByNumber(_ sender: NSMenuItem) {
        selectTab(at: sender.tag - 1)
    }

    /// Selects the tab at a zero-based index and moves first responder into the
    /// focused group's editor. Unlike ``selectTab(at:)`` this also focuses the
    /// editor when the requested tab is already selected, because the View > Tab
    /// items are also used to return to the buffer being edited.
    func selectNthTab(_ index: Int) {
        guard index >= 0, index < tabStore.count else { return }
        selectTab(at: index)
        view.window?.makeFirstResponder(editorContainer?.textView)
    }

    /// Handles View > Tab > 1st..9th Tab. The item tag holds the 1-based tab
    /// number, matching the Window menu's Tab 1..9 items. Named apart from the
    /// index-taking overload so the selector stays unambiguous.
    @objc func selectNthTabFromMenu(_ sender: NSMenuItem) {
        selectNthTab(sender.tag - 1)
    }

    @objc func selectFirstTab(_ sender: Any?) {
        selectNthTab(0)
    }

    @objc func selectLastTab(_ sender: Any?) {
        selectNthTab(tabStore.count - 1)
    }

    /// View > Tab > Move Tab to Start. Tab order is window chrome, not buffer
    /// state, so this deliberately skips the undo stack and the session's
    /// document payload; only the on-screen order changes.
    @objc func moveTabToStart(_ sender: Any?) {
        moveSelectedTab(to: 0)
    }

    /// View > Tab > Move Tab to End.
    @objc func moveTabToEnd(_ sender: Any?) {
        moveSelectedTab(to: tabStore.count - 1)
    }

    /// Reorders the focused group's tabs, keeping the moved document selected.
    /// Delegates to the bar's single reorder path (the same one drag-reorder
    /// and Option+wheel use), which follows the selected document to its new
    /// slot, reloads the bar, posts the selection notice and calls `onChange`
    /// for the editor rebind. The bar owns the `lockTabBar` guard, so a locked
    /// bar refuses this direct/keyboard invocation too.
    private func moveSelectedTab(to destination: Int) {
        let source = tabStore.selectedIndex
        guard tabStore.count > 1, source >= 0, source != destination else { return }
        activePane.tabBar.moveTab(from: source, to: destination)
    }

    /// Window > Sort By. The menu item's `representedObject` is the sort key's
    /// raw value (`name|path|type|length|modified`) and its tag is 1 for
    /// ascending, 0 for descending. Reordering tabs is window chrome, so this
    /// deliberately skips the undo stack just like `moveSelectedTab`.
    @objc func sortDocumentsBy(_ sender: NSMenuItem) {
        guard let key = TabSortKey(rawValue: sender.representedObject as? String ?? "") else { return }
        tabStore.sortDocuments(by: key, ascending: sender.tag == 1)
        refreshTabBar()
        // Sorting changes every tab's index, including the selected document's,
        // so the FindBar and both tab bars need the same notice a move posts.
        postTabSelectionDidChange()
    }
    
    func refreshTabBar() {
        allPanes.forEach { pane in
            // Interaction and caption options are live: the bar re-reads them
            // on every reload, and the notification handler calls this path.
            pane.tabBar.lockTabBar = preferences.lockTabBar
            pane.tabBar.doubleClickTabCloses = preferences.doubleClickTabCloses
            pane.tabBar.maxTabLabelLength = preferences.maxTabLabelLength
            pane.tabBar.closeButtonVisibility = preferences.closeButtonVisibility
            pane.tabBar.reloadTabs()
        }
        synchronizeMRU()
        refreshDocumentList()
    }

    /// Keeps the MRU stack aligned with the focused store (closed tabs pruned,
    /// new tabs appended in positional order).
    private func synchronizeMRU() {
        mruOrder.synchronize(with: tabStore.documents.map(\.id))
    }

    /// Records the focused group's selected tab as most recently used.
    private func noteTabActivated() {
        synchronizeMRU()
        guard let doc = tabStore.selectedDocument else { return }
        mruOrder.touch(doc.id)
    }
    
    func updateEditor(forceRebind: Bool = false) {
        // Tab switches, rebinds and focus changes funnel through here; a
        // completion list belongs to the document and caret it was computed
        // for, so it never survives a rebind.
        dismissWordCompletion()
        dismissCallTip()
        bindChangedPanes(force: forceRebind)
        // Tab switches, language changes and focus changes all land here. The
        // registry is shared across documents, so retarget its comment command
        // to the focused document's language before any command can run.
        commandRegistry.updatedLineCommentPrefix(
            commentPrefix(for: activePane.tabStore.selectedDocument)
        )
        refreshChrome()
        // The Edit > Read-Only checkmark belongs to the focused document; a tab
        // or pane switch must refresh it even if the menu has not reopened.
        refreshReadOnlyMenuCheckmarks()
    }

    /// Pushes the focused document's read-only flag to the delegate-owned Edit
    /// menu items. The delegate is the menu target, so it owns the checkmarks;
    /// this controller only tells it when focus/state may have moved.
    private func refreshReadOnlyMenuCheckmarks() {
        (NSApp.delegate as? HexpadAppDelegate)?.updateReadOnlyCheckmarks()
    }

    /// Binds only panes whose selected document actually changed. Focus
    /// changes and chrome refreshes therefore never rescan unchanged buffers.
    private func bindChangedPanes(force: Bool) {
        for pane in allPanes {
            let doc = pane.tabStore.selectedDocument
            let everBound = pane.group == .primary ? hasBoundPrimaryPane : hasBoundSecondaryPane
            let languageChanged = pane.editor.boundLanguage != doc?.language
            if force || !everBound || pane.boundDocument?.id != doc?.id || languageChanged {
                bind(pane, force: force)
            }
        }
    }

    /// Binds one group's editor to its store's selected document. The document
    /// owns the storage, undo stack and editor state, so two panes never share
    /// selection, scroll, dirty state or text.
    private func bind(_ pane: TabGroupPane, force: Bool) {
        if pane.group == .primary {
            hasBoundPrimaryPane = true
        } else {
            hasBoundSecondaryPane = true
        }
        if let doc = pane.tabStore.selectedDocument {
            pane.boundDocument = doc
            // bind() captures the outgoing document's caret/scroll/wrap/zoom
            // and applies the incoming document's state. Same-document binds
            // are skipped inside the container unless `force` asks for a real
            // re-adoption (language change, reload).
            pane.editor.bind(to: doc, force: force)
            // Font is a global preference; wrap comes from the document once
            // it exists. bind() has already restored the caret, so nothing
            // here can clobber a restored selection.
            applyPreferences(to: pane.editor, for: doc)
            pane.editor.apply(theme: theme(for: pane.editor))
        } else {
            pane.boundDocument = nil
            pane.editor.bind(to: nil, force: force)
            applyPreferences(to: pane.editor, for: nil)
            pane.editor.apply(theme: theme(for: pane.editor))
        }
    }

    /// Updates the shared chrome and repaints the focused pane's visible band.
    /// Does no document binding, so focus changes stay O(visible).
    private func refreshChrome() {
        let pane = activePane
        findBar?.tabStoreRef = pane.tabStore
        findBar?.editorRef = pane.editor
        incrementalSearchBar?.editorRef = pane.editor

        if let doc = pane.tabStore.selectedDocument {
            // This runs on every focus change, including a click between split
            // panes showing the same document. Only a language change
            // invalidates that document's token store; a same-document refresh
            // reuses it instead of re-tokenizing the visible band.
            let languageName = doc.language
            let cachedLanguageName = syntaxHighlightCache.existingEntry(for: doc)?.store.languageName
            let needsReset = cachedLanguageName == nil || cachedLanguageName != languageName
            applySyntaxHighlighting(to: pane.editor, for: doc, forceReset: needsReset)
        } else {
            syntaxHighlightCache.removeAll()
        }

        updateStatusBar()
        updateWindowTitle()
        // Tab/language changes replace the outline rather than editing it, so
        // this path is not debounced. A no-op when the panel is closed.
        refreshFunctionListImmediately()
        refreshDocumentList()
    }

    /// Refreshes after a tab bar mutates its own store (click, reorder, or a
    /// cross-group drag). The bar has already reloaded itself; only the
    /// changed pane needs binding.
    private func handlePaneTabChange() {
        noteTabActivated()
        updateEditor()
    }

    /// Makes `group` the focused group. Find and every Tools/Text command act
    /// on the focused group's selected document, so that is the only state a
    /// focus change needs to move.
    func focusGroup(_ group: TabGroup) {
        if group == .secondary && secondaryPane == nil { return }
        guard group != focusedGroup else { return }
        // The incremental bar highlights the focused editor with temporary
        // attributes; close it while the old editor is still injected so those
        // highlights are cleared from the buffer they belong to.
        incrementalSearchBar?.hide()
        focusedGroup = group
        noteTabActivated()
        // Bind first, then refresh chrome. A focus change can be the first thing
        // to happen after a store's selection moved (Move to Other View and a
        // cross-group drop both select the incoming tab before focusing its
        // group), so highlighting the new document against the pane's previous
        // storage would index past the old buffer. updateEditor is
        // bind-guarded: an unchanged pane costs no document work.
        updateEditor()
        if findBar?.isVisible == true {
            findBar?.performFind()
        }
    }

    /// Typing: update only existing dirty dots. No reload, no full-text
    /// comparison per tab.
    private func refreshDirtyIndicators() {
        allPanes.forEach { $0.tabBar.updateDirtyIndicators() }
    }

    /// The pane whose editor owns `textView`. Used by undo routing so a text
    /// view in either group resolves against its own bound document.
    private func pane(containing textView: NSTextView) -> TabGroupPane? {
        allPanes.first { $0.editor.textView === textView }
    }

    // MARK: - Document switcher

    /// View > Document Switcher… (Cmd+Tab). Lists every tab in both groups.
    @objc func showDocumentSwitcher(_ sender: Any?) {
        guard canShowDocumentSwitcher(), let parent = view.window else { return }

        let switcher = docSwitcherController ?? DocSwitcherWindowController()
        docSwitcherController = switcher
        switcher.onChoose = { [weak self] item in
            self?.switchToDocument(item)
        }
        switcher.onCancel = { [weak self] in
            self?.returnFocusAfterSwitcher()
        }
        switcher.show(over: parent,
                      items: documentSwitcherItems(),
                      selectedDocumentID: activePane.tabStore.selectedDocument?.id)
    }

    /// The switcher needs at least one document in either group.
    func canShowDocumentSwitcher() -> Bool {
        allPanes.contains { !$0.tabStore.isEmpty }
    }

    /// Every open tab in tab order, group 1 first. The overlay only renders
    /// this list; selection and focus stay in this controller.
    private func documentSwitcherItems() -> [DocSwitcherItem] {
        allPanes.flatMap { pane in
            pane.tabStore.documents.map { doc in
                DocSwitcherItem(documentID: doc.id,
                                 name: doc.name,
                                 directory: doc.filePath?.deletingLastPathComponent().path ?? "Unsaved",
                                 group: pane.group)
            }
        }
    }

    /// Resolves the chosen identity against its group's store, selects it there
    /// through the normal tab path, and leaves focus in that group.
    private func switchToDocument(_ item: DocSwitcherItem) {
        guard let pane = pane(for: item.group),
              let index = pane.tabStore.documents.firstIndex(where: { $0.id == item.documentID }) else {
            returnFocusAfterSwitcher()
            return
        }
        focusGroup(item.group)
        selectTab(at: index)
        returnFocusAfterSwitcher()
    }

    /// Closes the overlay's key status and hands the keyboard back to the
    /// focused group's editor. Called for both Enter and Escape paths.
    private func returnFocusAfterSwitcher() {
        view.window?.makeKey()
        view.window?.makeFirstResponder(activePane.editor.textView)
    }

    // MARK: - Window modes (V19e)

    private var windowForModes: NSWindow? { view.window ?? mainWindow }

    /// View > Always on Top. A window-level toggle: floating above other apps
    /// when on, ordinary level when off. Per-window and not persisted, exactly
    /// like Notepad++ (each new window starts normal).
    @objc func toggleAlwaysOnTop(_ sender: Any?) {
        isAlwaysOnTop.toggle()
        windowForModes?.level = isAlwaysOnTop ? .floating : .normal
    }

    /// View > Post-It. Hides the title/toolbar/tab bar/status bar and keeps the
    /// window frame untouched, leaving only the editor. The menu bar stays (so
    /// this same item, or Escape, can leave the mode), and tab switching still
    /// works through the Window menu shortcuts.
    @objc func togglePostIt(_ sender: Any?) {
        applyChromeMode(chromeMode == .postIt ? .normal : .postIt)
    }

    /// View > Distraction Free Mode. Full screen plus hidden chrome plus wide
    /// text margins. Reuses the system full-screen transition behind the
    /// existing Window > Enter Full Screen item rather than reimplementing it.
    @objc func toggleDistractionFreeMode(_ sender: Any?) {
        applyChromeMode(chromeMode == .distractionFree ? .normal : .distractionFree)
    }

    /// Escape leaves Post-It, matching N++'s Post-It key. This runs only when no
    /// inner responder (find bar, incremental search, multi-caret) already
    /// consumed the key; the other modes keep their existing Escape behaviour.
    override func cancelOperation(_ sender: Any?) {
        if chromeMode == .postIt {
            applyChromeMode(.normal)
            return
        }
        super.cancelOperation(sender)
    }

    /// Single path for every mode transition. Post-It and Distraction Free are
    /// mutually exclusive: leaving a mode restores its chrome (and full-screen
    /// state) before the next one is entered, so entering one exits the other.
    /// Full screen entered independently through Window > Enter Full Screen is
    /// left alone; only Distraction Free owns that transition.
    private func applyChromeMode(_ mode: ChromeMode) {
        guard mode != chromeMode else { return }
        let window = windowForModes

        if chromeMode == .postIt {
            restorePostItChrome(on: window)
        }
        if chromeMode == .distractionFree {
            exitFullScreenIfNeeded(window)
        }

        chromeMode = mode

        switch mode {
        case .normal:
            break
        case .postIt:
            // Post-It is a windowed mode: a window already in full screen is
            // returned to its ordinary frame first (asynchronously).
            exitFullScreenIfNeeded(window)
            enterPostItChrome(on: window)
        case .distractionFree:
            enterFullScreenIfNeeded(window)
        }

        updateLayout()
    }

    private func enterFullScreenIfNeeded(_ window: NSWindow?) {
        guard let window, window.isVisible,
              !window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
    }

    private func exitFullScreenIfNeeded(_ window: NSWindow?) {
        guard let window, window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
    }

    /// Hides the title bar controls' contents and the toolbar without dropping
    /// `.titled` (which would lose the traffic lights and window behaviours).
    /// `fullSizeContentView` lets the editor occupy the title-bar band, so the
    /// content area fills the same window frame.
    private func enterPostItChrome(on window: NSWindow?) {
        guard let window else { return }
        if savedWindowChrome == nil {
            savedWindowChrome = (window.toolbar,
                                 window.titleVisibility,
                                 window.titlebarAppearsTransparent,
                                 window.styleMask.contains(.fullSizeContentView),
                                 window.frame)
        }
        window.toolbar = nil
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Removing the toolbar changes the content layout and AppKit resizes
        // the window around it; put the frame back so Post-It keeps its size.
        if let saved = savedWindowChrome {
            window.setFrame(saved.frame, display: false)
        }
    }

    private func restorePostItChrome(on window: NSWindow?) {
        guard let window, let saved = savedWindowChrome else { return }
        window.toolbar = saved.toolbar
        if !saved.hadFullSizeContentView {
            window.styleMask.remove(.fullSizeContentView)
        }
        window.titleVisibility = saved.titleVisibility
        window.titlebarAppearsTransparent = saved.titlebarAppearsTransparent
        window.setFrame(saved.frame, display: false)
        savedWindowChrome = nil
    }

    private func handleWindowDidExitFullScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === windowForModes,
              chromeMode == .distractionFree else { return }
        chromeMode = .normal
        updateLayout()
    }

    // MARK: - Split view

    /// View > Toggle Split View. Opens or closes the second group.
    @objc func toggleSplitView(_ sender: Any?) {
        if isSplitViewOpen {
            closeSplitView()
        } else {
            openSplitView()
        }
    }

    /// View > Synchronize Scrolling. Inert while the split is closed (the menu
    /// item is disabled); the setting itself is remembered for next launch.
    @objc func toggleSynchronizeScrolling(_ sender: Any?) {
        synchronizeScrolling.toggle()
        UserDefaults.standard.set(synchronizeScrolling, forKey: "synchronizeScrolling")
    }

    /// View > Synchronize Across Views. Toggles the per-window zoom-sync
    /// setting; the zoom commands read it on each invocation, so there is no
    /// live effect beyond future zoom calls. Inert while the split is closed
    /// (the menu item is disabled), like Synchronize Scrolling.
    @objc func toggleZoomSynchronize(_ sender: Any?) {
        synchronizeZoom.toggle()
        UserDefaults.standard.set(synchronizeZoom, forKey: "synchronizeZoom")
    }

    /// View > Move to Other View. Moves the focused group's selected tab into
    /// the other group and leaves focus there. Live caret/scroll is captured
    /// first; dirty state, undo stack and editor state travel with the
    /// DocumentModel, and the transfer reuses the drag path's store move.
    @objc func moveToOtherView(_ sender: Any?) {
        guard canMoveToOtherView(),
              let receiving = pane(for: focusedGroup == .primary ? .secondary : .primary) else { return }

        let source = activePane
        let index = source.tabStore.selectedIndex
        guard index >= 0, index < source.tabStore.count else { return }
        let doc = source.tabStore.documents[index]

        // The document stores caret/scroll/wrap/zoom; capture the live values
        // before the pane unbinds so the receiving editor restores them.
        source.editor.captureEditorState()
        source.tabBar.transferTab(at: index,
                                  doc: doc,
                                  to: receiving.tabBar,
                                  at: receiving.tabStore.count)
        focusGroup(receiving.group)
    }

    /// Opens group 2. It starts empty by design: the user drags tabs into it.
    func openSplitView() {
        guard secondaryPane == nil else { return }
        let pane = TabGroupPane(group: .secondary)
        secondaryPane = pane

        view.addSubview(pane.tabScrollView)
        view.addSubview(pane.editor)
        wire(pane)

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.separatorColor.cgColor
        view.addSubview(divider)
        dividerView = divider

        pane.tabBar.siblingTabBar = primaryPane.tabBar
        primaryPane.tabBar.siblingTabBar = pane.tabBar

        updateLayout()
        updateEditor()
    }

    /// Closes group 2 and returns its tabs to group 1. Documents are never
    /// discarded: a group close is a layout change, not a close-all.
    func closeSplitView() {
        guard let pane = secondaryPane else { return }

        pane.editor.bind(to: nil)
        pane.boundDocument = nil

        let docs = pane.tabStore.documents
        let previousSelection = primaryPane.tabStore.selectedIndex
        pane.tabStore.closeAll()
        primaryPane.tabStore.documents.append(contentsOf: docs)
        if !primaryPane.tabStore.documents.isEmpty {
            primaryPane.tabStore.selectedIndex = min(previousSelection,
                                                     primaryPane.tabStore.documents.count - 1)
        }

        pane.tabBar.siblingTabBar = nil
        primaryPane.tabBar.siblingTabBar = nil
        pane.tabScrollView.removeFromSuperview()
        pane.editor.removeFromSuperview()
        dividerView?.removeFromSuperview()
        dividerView = nil
        secondaryPane = nil
        focusedGroup = .primary
        findBar?.tabStoreRef = primaryPane.tabStore
        findBar?.editorRef = primaryPane.editor

        updateLayout()
        refreshTabBar()
        updateEditor()
    }

    /// Restores documents into the secondary (split) group, opening the split
    /// if needed. Used by session restore; does not discard existing primary
    /// tabs. The primary group keeps focus.
    func restoreSecondaryGroup(documents: [DocumentModel], selectedIndex: Int) {
        guard !documents.isEmpty else { return }
        if secondaryPane == nil {
            openSplitView()
        }
        guard let secondaryPane else { return }
        secondaryPane.tabStore.documents = documents
        secondaryPane.tabStore.selectedIndex = min(max(0, selectedIndex),
                                                   documents.count - 1)
        secondaryPane.editor.bind(to: secondaryPane.tabStore.selectedDocument)
        secondaryPane.boundDocument = secondaryPane.tabStore.selectedDocument
        applyPreferences(to: secondaryPane.editor, for: secondaryPane.tabStore.selectedDocument)
        if let doc = secondaryPane.tabStore.selectedDocument {
            applySyntaxHighlighting(to: secondaryPane.editor, for: doc, forceReset: true)
        }
        refreshTabBar()
        updateStatusBar()
    }

    /// Move to Other View needs an open split and a tab in the focused group.
    func canMoveToOtherView() -> Bool {
        isSplitViewOpen && tabStore.selectedDocument != nil
    }

    // MARK: - Clone to Other View

    /// View/Tab-menu > Clone to Other View (N++ parity; docs review item 16).
    /// Duplicates the focused document's tab into the OTHER split group: same
    /// file and content, independent buffer state (new id, zero caret, no
    /// undo stack). Per-document state (language, line endings, BOM flag,
    /// pending save conversion, tab color, read-only, wrap, zoom, dirty)
    /// copies; live caret/scroll does not. `DocumentModel(cloneOf:)` owns the
    /// field list so cloning and its tests cannot drift apart.
    @objc func cloneDocumentToOtherView(_ sender: Any?) {
        guard canCloneToOtherView(),
              let doc = tabStore.selectedDocument,
              let receiving = pane(for: focusedGroup == .primary ? .secondary : .primary) else { return }
        let clone = DocumentModel(cloneOf: doc)
        receiving.tabStore.addDocument(clone)
        refreshTabBar()
        receiving.tabBar.reloadTabs()
        focusGroup(receiving.group)
    }

    /// Clone needs the same preconditions as Move plus a document.
    func canCloneToOtherView() -> Bool {
        canMoveToOtherView()
    }

    /// Synchronized scrolling only has meaning while both groups are open.
    func canSynchronizeScrolling() -> Bool {
        isSplitViewOpen
    }

    /// Applies the persisted font, word-wrap and document-map defaults to the
    /// bound editor.
    ///
    /// Font is a global preference and always wins. Word wrap is per document:
    /// `bind()` has already applied `editorState.wordWrapEnabled`, which is
    /// authoritative once the tab exists. Only an unbound editor uses the
    /// preference directly (and new documents are seeded from it at creation).
    /// The document map is global, so it is applied on every bind and restore
    /// without being written into any document's state.
    private func applyPreferences(to editor: EditorContainer, for document: DocumentModel?) {
        editor.setBodyFont(PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                            size: preferences.fontSize))
        editor.setWordWrapEnabled(document?.wordWrapEnabled ?? preferences.wordWrap)
        editor.setMinimapVisible(preferences.minimapVisible)
        // Show Symbol options are global and stateless per document, so every
        // bind re-applies them without writing anything back to the tab.
        editor.setShowSymbols(showWhitespace: preferences.showWhitespace,
                              showEOL: preferences.showEOL,
                              showIndentGuide: preferences.showIndentGuide,
                              tabSize: preferences.tabSize)
        editor.smartHighlightEnabled = preferences.smartHighlightEnabled
        editor.matchTagHighlightEnabled = preferences.matchTagHighlightEnabled
        editor.setCaretAndCurrentLineAppearance(
            currentLineIndicator: CurrentLineIndicator(rawValue: preferences.currentLineIndicator) ?? .none,
            currentLineFrameWidth: preferences.currentLineFrameWidth,
            caretWidth: preferences.caretWidth,
            caretStyle: CaretStyle(rawValue: preferences.caretStyle) ?? .line)
    }

    /// Re-applies persisted preferences to the editors. The app delegate calls
    /// this once at launch, after session restore; tab binds use the same
    /// helper so startup and switching cannot disagree.
    func applyPreferences() {
        for pane in allPanes {
            applyPreferences(to: pane.editor, for: pane.tabStore.selectedDocument)
        }
        if let doc = tabStore.selectedDocument {
            rehighlightAll(in: activePane.editor, document: doc)
        }
    }
    
    // MARK: - Syntax highlighting

    /// Highlights only the visible line band (plus a margin). Typing passes the
    /// edited range so the token cache re-tokenizes that line band only;
    /// programmatic edits force a viewport rebuild.
    private func applySyntaxHighlighting(to editor: EditorContainer,
                                         for doc: DocumentModel,
                                         editedRange: NSRange? = nil,
                                         forceReset: Bool = false) {
        let textStorage = editor.textView.textStorage
        guard let textStorage else { return }
        // The editor must already be showing this document's buffer. Every
        // caller either binds first or works on the focused pane; a mismatch
        // here would paint offsets from `doc` onto a different (possibly
        // shorter) storage and raise NSRangeException, so refuse instead.
        guard textStorage === doc.textStorage else { return }

        let text = doc.text
        let textLength = (text as NSString).length
        let theme = theme(for: editor)
        editor.apply(theme: theme)
        // Temporary-attribute backgrounds are independent of the text-storage
        // attribute rewrite below, but they must be re-applied when the theme
        // (and therefore the palette) can have changed, on a forced reset, or
        // when this view is showing a different state. The storage observer
        // (`handleTokenStyleEdit`) has already remapped this edit's state by the
        // time typing reaches here, and may have queued its repaint for the next
        // turn; comparing catches that queued work here instead of repeating a
        // whole-buffer temporary-attribute rewrite once per keystroke.
        let tokenStylesNeedApply = forceReset
            || docThemeNames[doc.id] != theme.name
            || editor.textView.tokenStyleState != doc.editorState.tokenStyleState
        if tokenStylesNeedApply {
            editor.textView.applyTokenStyles(doc.editorState.tokenStyleState, theme: theme)
        }

        // Per-document state: alternating split panes (or tabs) each keep their
        // own token store and painted band. A document entering the cache for
        // the first time is the equivalent of the old "document changed" path.
        let cached = syntaxHighlightCache.entry(for: doc)
        let syntaxStore = cached.entry.store
        let docChanged = cached.isNew
        var lastHighlightedRange = cached.entry.lastHighlightedRange
        if docChanged {
            lastHighlightedRange = NSRange(location: 0, length: 0)
        }

        let languageName = doc.language
        let isPlainLanguage = languageName == Language.plain.rawValue
        // The store's own language is part of the staleness check: a cache
        // tokenized for another grammar can hold colours outside the band this
        // pass will paint, even when the external theme tag still matches.
        let languageChanged = syntaxStore.languageName != languageName

        // A cold document, a forced reset, a language change, or an appearance
        // change cannot know which characters still carry old colours, so reset
        // the whole storage once. Switching to an already-themed tab and the
        // per-keystroke path never do this.
        if docChanged || forceReset || languageChanged || docThemeNames[doc.id] != theme.name {
            // Set the store's language first: the pass below tokenizes for it,
            // and the condition above already captured the previous value.
            syntaxStore.reset(languageName: languageName)
            textStorage.beginEditing()
            textStorage.setAttributes([
                .font: editor.bodyFont,
                .foregroundColor: theme.foreground
            ], range: NSRange(location: 0, length: textLength))
            textStorage.endEditing()
            docThemeNames[doc.id] = theme.name
            lastHighlightedRange = NSRange(location: 0, length: 0)
            syntaxHighlightCache.setLastHighlightedRange(lastHighlightedRange, for: doc)
        }

        // Plain Text = no token colors, but keep the editor's monospaced font:
        // an unattributed shared storage would render as Helvetica.
        guard !isPlainLanguage else {
            clearHighlighting(in: textStorage, range: lastHighlightedRange,
                              theme: theme, font: editor.bodyFont, textLength: textLength)
            lastHighlightedRange = NSRange(location: 0, length: 0)
            syntaxHighlightCache.setLastHighlightedRange(lastHighlightedRange, for: doc)
            syntaxStore.reset(languageName: Language.plain.rawValue)
            return
        }

        if let editedRange {
            syntaxStore.update(text: text, languageName: languageName, editedRange: editedRange)
        } else if syntaxStore.textLength != textLength {
            syntaxStore.reset(languageName: languageName)
        }

        let visibleRange = editor.visibleCharacterRange()
        let target = syntaxStore.ensureTokens(for: text, range: visibleRange)

        textStorage.beginEditing()
        // Reset the previous viewport before painting the new one so stale
        // colours cannot survive outside the current band.
        if lastHighlightedRange.length > 0 {
            let previous = clipped(lastHighlightedRange, to: textLength)
            if previous.length > 0 {
                textStorage.setAttributes([
                    .font: editor.bodyFont,
                    .foregroundColor: theme.foreground
                ], range: previous)
            }
        }
        if target.length > 0 {
            let safeTarget = clipped(target, to: textLength)
            textStorage.setAttributes([
                .font: editor.bodyFont,
                .foregroundColor: theme.foreground
            ], range: safeTarget)

            for token in syntaxStore.tokens(in: safeTarget) {
                guard token.type != .whitespace, token.type != .plain else { continue }
                let tokenRange = clipped(token.range, to: textLength)
                guard tokenRange.length > 0 else { continue }
                textStorage.addAttribute(.foregroundColor,
                                         value: SyntaxTokenizer.color(for: token.type, theme: theme),
                                         range: tokenRange)
            }
        }
        textStorage.endEditing()
        lastHighlightedRange = target
        syntaxHighlightCache.setLastHighlightedRange(target, for: doc)
    }

    private func pane(for group: TabGroup) -> TabGroupPane? {
        group == .primary ? primaryPane : secondaryPane
    }

    /// Shared viewport hook: keep the incremental highlighting current for the
    /// pane that actually scrolled, then (when enabled and split) drive the
    /// other editor to the same fractional vertical offset.
    private func handleViewportChange(in group: TabGroup) {
        refreshVisibleHighlighting(in: group)
        synchronizeScroll(from: group)
    }

    /// Leader/follower scroll sync. Whichever pane moved is the leader for that
    /// event; the follower is scrolled to the same fraction of its own maximum
    /// vertical offset, so documents of different lengths stay aligned.
    private func synchronizeScroll(from group: TabGroup) {
        guard isSplitViewOpen,
              synchronizeScrolling,
              !isPropagatingScroll,
              let source = pane(for: group),
              let target = pane(for: group == .primary ? .secondary : .primary),
              source.tabStore.selectedDocument != nil,
              target.tabStore.selectedDocument != nil,
              let fraction = verticalScrollFraction(in: source.editor) else { return }

        let clip = target.editor.scrollView.contentView
        let documentHeight = target.editor.scrollView.documentView?.bounds.height ?? 0
        let maxY = max(0, documentHeight - clip.bounds.height)
        let targetY = fraction * maxY

        isPropagatingScroll = true
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: targetY))
        target.editor.scrollView.reflectScrolledClipView(clip)
        // The follower's viewport notification is coalesced on the next main
        // queue turn; clearing after that turn keeps it from echoing back.
        DispatchQueue.main.async { [weak self] in
            self?.isPropagatingScroll = false
        }
    }

    /// Current vertical position as a 0...1 fraction of the scrollable range.
    /// `nil` when the document cannot scroll vertically at all.
    private func verticalScrollFraction(in editor: EditorContainer) -> CGFloat? {
        let clip = editor.scrollView.contentView
        let documentHeight = editor.scrollView.documentView?.bounds.height ?? 0
        let maxY = documentHeight - clip.bounds.height
        guard maxY > 0.5 else { return nil }
        return min(max(clip.bounds.origin.y / maxY, 0), 1)
    }

    /// Scroll/resize hook: only re-run the pipeline when the viewport leaves
    /// the band that is already highlighted.
    ///
    /// Uses the pane that scrolled, not the focused one: a mouse wheel over the
    /// other split group (which does not change first responder) must still
    /// tokenize the lines it brings into view.
    private func refreshVisibleHighlighting(in group: TabGroup) {
        guard let pane = pane(for: group),
              let doc = pane.tabStore.selectedDocument else { return }
        let editor = pane.editor
        // The pane must already show this document's buffer; a focus/selection
        // ordering hole must never paint this document's offsets onto another
        // storage (applySyntaxHighlighting refuses that too).
        guard editor.textView.textStorage === doc.textStorage else { return }

        let textLength = doc.textStorage.length
        let visible = clipped(editor.visibleCharacterRange(), to: textLength)
        if let cached = syntaxHighlightCache.existingEntry(for: doc),
           cached.lastHighlightedRange.length > 0,
           visible.location >= cached.lastHighlightedRange.location,
           NSMaxRange(visible) <= NSMaxRange(cached.lastHighlightedRange) {
            return
        }
        applySyntaxHighlighting(to: editor, for: doc)
    }

    /// The theme used for token colors.
    ///
    /// Preferences are the persisted source of truth. System (the default)
    /// resolves through ``HexpadTheme/forAppearance(_:)`` against the editor's
    /// effective appearance at apply time, so a fresh install in dark mode
    /// paints the dark palette instead of white-on-white. An explicit
    /// Light/Dark/Classic/Monokai choice wins over the appearance. Re-resolution
    /// happens on every bind and appearance change; the saved preference is not
    /// rewritten.
    private func theme(for editor: EditorContainer) -> Theme {
        ThemeStore.resolvedTheme(preference: preferences.theme,
                                 appearance: editor.effectiveAppearance)
    }

    /// Re-resolves the palette after macOS light/dark switches. System follows
    /// the new appearance; explicit themes repaint identically (and are cheap
    /// to reapply because the cached theme record was invalidated).
    private func handleAppearanceChange() {
        for pane in panesFocusedLast {
            guard let doc = pane.tabStore.selectedDocument else { continue }
            rehighlightAll(in: pane.editor, document: doc)
        }
    }

    /// Repaints every token in the bound document with the current theme.
    /// Theme is global, not per document, so all cached theme records are
    /// invalidated and the visible band is re-tokenized once. Other documents'
    /// token caches survive: tokens describe grammar, not colours.
    private func rehighlightAll(in editor: EditorContainer, document: DocumentModel) {
        docThemeNames.removeAll()
        applySyntaxHighlighting(to: editor, for: document, forceReset: true)
    }

    private func clearHighlighting(in textStorage: NSTextStorage,
                                   range: NSRange,
                                   theme: Theme,
                                   font: NSFont,
                                   textLength: Int) {
        let safe = clipped(range, to: textLength)
        guard safe.length > 0 else { return }
        textStorage.beginEditing()
        textStorage.setAttributes([.font: font, .foregroundColor: theme.foreground], range: safe)
        textStorage.endEditing()
    }

    private func clipped(_ range: NSRange, to length: Int) -> NSRange {
        let location = min(max(0, range.location), length)
        let available = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), available))
    }
    
    func updateStatusBar() {
        guard let status = statusBar, let editor = editorContainer else { return }
        let doc = tabStore.selectedDocument
        status.update(with: doc, textView: editor.textView)
    }

    /// Flips overwrite typing for the focused editor, driven by the status
    /// bar's INS/OVR field and the Search > Toggle Overwrite Mode command.
    /// Session-only UI state on the shared text view: no preference and no
    /// per-document persistence.
    @objc func toggleOverwriteMode(_ sender: Any? = nil) {
        guard let editor = editorContainer else { return }
        editor.toggleOverwriteMode()
        updateStatusBar()
        // The mode field is a label, so it never becomes first responder;
        // restoring the editor explicitly keeps the next keystroke in the
        // buffer, now in the new mode.
        view.window?.makeFirstResponder(editor.textView)
    }
    
    // MARK: - Window title / edited state
    
    /// Keeps the window title and edited flag in sync with the selected
    /// document using the AppKit document-window convention: the title is the
    /// document's filename (or "Untitled" when none), and `documentEdited` is
    /// set while the buffer has unsaved changes so the window shows the native
    /// edited indicator.
    func updateWindowTitle() {
        guard let window = mainWindow else { return }
        let doc = tabStore.selectedDocument
        window.representedURL = doc?.filePath
        window.title = doc?.name ?? "Untitled"
        window.isDocumentEdited = doc?.unsavedChanges ?? false
    }
    
    // MARK: - Find
    
    /// Search > Find and the toolbar Find button: opens the bar query-only.
    /// Clicking Find again (or while replace mode is open) returns to the
    /// find-only mode; only a second click in the same mode closes the bar.
    func toggleFindBar() {
        guard let find = findBar else { return }
        if find.isVisible, !find.isReplaceMode {
            find.hide()
        } else {
            find.showFind()
            // showFind() seeds from history/selection and performs one search.
            view.window?.makeFirstResponder(find.searchField)
        }
        updateLayout()
    }

    /// Toolbar Replace: same bar as Find, opened with the replacement field
    /// visible. The menu's Find item deliberately keeps its toggleFindBar
    /// wiring; this is a separate entry point with its own selector.
    func toggleReplaceBar() {
        guard let find = findBar else { return }
        if find.isVisible, find.isReplaceMode {
            find.hide()
        } else {
            find.showReplace()
            view.window?.makeFirstResponder(find.replaceField)
        }
        updateLayout()
    }
    
    func findNext() {
        findBar?.findNext()
    }
    
    func findPrevious() {
        findBar?.findPrevious()
    }

    // MARK: - Incremental Search (Cmd+I)

    /// Search > Incremental Search. Opens/closes the floating incremental bar
    /// over the focused editor. The bar owns its query and match list, so the
    /// main FindBar's field, history and match counter are untouched.
    @objc func toggleIncrementalSearch(_ sender: Any?) {
        guard let bar = incrementalSearchBar else { return }
        if bar.isVisible {
            hideIncrementalSearch()
        } else {
            showIncrementalSearch()
        }
    }

    private func showIncrementalSearch() {
        guard let bar = incrementalSearchBar else { return }
        bar.editorRef = editorContainer
        // Seed from the editor selection like N++'s incremental search; an
        // empty bar is also fine, the user just types.
        var seed = ""
        if let editor = editorContainer, editor.textView.selectedRange.length > 0 {
            seed = (editor.textView.string as NSString)
                .substring(with: editor.textView.selectedRange)
        }
        bar.show(initialQuery: seed)
        updateLayout()
        view.window?.makeFirstResponder(bar.searchField)
    }

    /// Closes the bar from any caller. The bar's `onClose` hook relayouts.
    func hideIncrementalSearch() {
        incrementalSearchBar?.hide()
    }

    /// Called by the bar after it hides itself (Escape, focus loss, tab
    /// switch). Relayout so the overlay leaves no slot, and return focus to
    /// the editor when this window is active.
    private func incrementalSearchBarDidHide() {
        updateLayout()
        if view.window?.isKeyWindow == true, let textView = editorTextView {
            view.window?.makeFirstResponder(textView)
        }
    }

    // MARK: - Select and Find / Find (Volatile)

    /// The range Select and Find / volatile find act on: the editor selection,
    /// or the word at the caret when the selection is empty. nil means the
    /// command no-ops (there is no query to derive), which is also why the menu
    /// validation can stay enabled.
    private func selectionSearchAnchor() -> NSRange? {
        guard let textView = editorTextView else { return nil }
        return SearchEngine.selectionSearchRange(text: textView.string,
                                                  selection: textView.selectedRange)
    }

    private func selectionSearchTerm(_ anchor: NSRange, in textView: NSTextView) -> String {
        (textView.string as NSString).substring(with: anchor)
    }

    /// Search > Select and Find Next. Seeds the find bar with the current
    /// selection (or word at the caret) and selects the following match.
    @objc func selectAndFindNext(_ sender: Any?) {
        performSelectAndFind(forward: true)
    }

    /// Search > Select and Find Previous. See `selectAndFindNext`.
    @objc func selectAndFindPrevious(_ sender: Any?) {
        performSelectAndFind(forward: false)
    }

    /// Search > Find (Volatile) Next. One-shot search of the selection; leaves
    /// the find bar's query and history alone.
    @objc func findVolatileNext(_ sender: Any?) {
        performVolatileFind(forward: true)
    }

    /// Search > Find (Volatile) Previous. See `findVolatileNext`.
    @objc func findVolatilePrevious(_ sender: Any?) {
        performVolatileFind(forward: false)
    }

    private func performSelectAndFind(forward: Bool) {
        guard let find = findBar, let textView = editorTextView,
              let anchor = selectionSearchAnchor() else { return }
        find.selectAndFind(selectionSearchTerm(anchor, in: textView),
                           direction: forward ? .next : .previous,
                           anchor: anchor)
    }

    private func performVolatileFind(forward: Bool) {
        guard let find = findBar, let textView = editorTextView,
              let anchor = selectionSearchAnchor() else { return }
        find.findVolatile(selectionSearchTerm(anchor, in: textView),
                          direction: forward ? .next : .previous,
                          anchor: anchor)
    }

    // MARK: - Find All (open documents)

    /// Results window for Find All in Current/All Opened Documents. Created on
    /// first use and reused; the file-mode instance stays app-owned in
    /// HexpadAppDelegate, so the two modes never share window state.
    private(set) var searchResultsController: FindInFilesWindowController?

    /// Menu validation: the focused buffer must have text to search.
    func canFindAllInCurrentDocument() -> Bool {
        (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
    }

    /// Menu validation: at least one document open in either split group.
    func canFindAllInAllOpenedDocuments() -> Bool {
        allPanes.contains { $0.tabStore.count > 0 }
    }

    /// Search > Find All in Current Document. The find bar owns the query and
    /// mode flags; the controller owns the results window and the jump back.
    @objc func findAllInCurrentDocument(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument,
              prepareFindAllQuery(),
              let matches = findBar?.findAllInCurrentDocument(doc) else { return }
        showDocumentSearchResults([DocumentSearchGroup(document: doc, matches: matches)])
    }

    /// Search > Find All in All Opened Documents. Every buffer in both groups
    /// is searched, untitled ones included (they are real text buffers). Only
    /// files with hits are listed, matching N++'s per-file grouping.
    @objc func findAllInAllOpenedDocuments(_ sender: Any?) {
        let docs = allPanes.flatMap { $0.tabStore.documents }
        guard !docs.isEmpty, prepareFindAllQuery(),
              let results = findBar?.findAllInAllOpenedDocuments(docs) else { return }
        let groups = results.compactMap { doc, matches in
            matches.isEmpty ? nil : DocumentSearchGroup(document: doc, matches: matches)
        }
        showDocumentSearchResults(groups)
    }

    /// Ensures the bar holds a query before Find All runs. Empty bar: show it,
    /// seed from the editor selection when there is one (the same convenience
    /// as Cmd+F), and let the user press the menu item again if still empty.
    @discardableResult
    private func prepareFindAllQuery() -> Bool {
        guard let find = findBar else { return false }
        if !find.isVisible {
            find.show()
            updateLayout()
        }
        view.window?.makeFirstResponder(find.searchField)
        return !find.searchField.stringValue.isEmpty
    }

    private func showDocumentSearchResults(_ groups: [DocumentSearchGroup]) {
        let controller = searchResultsController ?? makeSearchResultsController()
        let query = findBar?.searchField.stringValue ?? ""
        controller.showDocumentResults(groups: groups,
                                       searchDescription: "\"\(query)\"")
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private func makeSearchResultsController() -> FindInFilesWindowController {
        let controller = FindInFilesWindowController()
        controller.onOpenDocumentMatch = { [weak self] document, range in
            self?.navigateToDocumentMatch(document, range: range)
        }
        searchResultsController = controller
        return controller
    }

    // MARK: - Search result navigation

    /// Search > Next Result (F4). The results window owns the flat row model;
    /// this passthrough lets the menu item work from the main window too.
    /// Hidden or absent results window: no-op.
    @objc func nextSearchResult(_ sender: Any?) {
        guard searchResultsController?.window?.isVisible == true else { return }
        searchResultsController?.nextResult()
    }

    /// Search > Previous Result (Shift+F4). See `nextSearchResult`.
    @objc func previousSearchResult(_ sender: Any?) {
        guard searchResultsController?.window?.isVisible == true else { return }
        searchResultsController?.previousResult()
    }

    // MARK: - Bracket matching

    /// Search > Go to Matching Brace. The focused editor resolves the caret's
    /// language and selects the matching bracket; it no-ops when there is no
    /// adjacent bracket or no match.
    @objc func goToMatchingBrace(_ sender: Any?) {
        editorContainer?.goToMatchingBrace()
    }

    /// Search > Select All In-between. The focused editor selects the text
    /// strictly between the paired brackets at the caret.
    @objc func selectAllInBetweenBraces(_ sender: Any?) {
        editorContainer?.selectAllInBetweenBraces()
    }

    /// Jumps to a document-search hit: activate the owning tab/group first (the
    /// hit may be in the unfocused split group), reveal folded regions, then
    /// select and scroll the exact match range.
    func navigateToDocumentMatch(_ document: DocumentModel, range: NSRange) {
        guard let target = locateDocument(document) else { return }
        focusGroup(target.pane.group)
        selectTab(at: target.index)

        let editor = target.pane.editor
        let length = (editor.textView.string as NSString).length
        guard range.location != NSNotFound, range.location <= length else { return }
        let clamped = NSRange(location: range.location,
                              length: min(range.length, length - range.location))
        editor.reveal(location: clamped.location)
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }

    /// Identity lookup across both groups; a document belongs to exactly one
    /// tab store, so the first match is authoritative.
    private func locateDocument(_ document: DocumentModel) -> (pane: TabGroupPane, index: Int)? {
        for pane in allPanes {
            if let index = pane.tabStore.documents.firstIndex(where: { $0 === document }) {
                return (pane, index)
            }
        }
        return nil
    }
    
    // MARK: - Function List

    /// Whether any Function List surface is on screen. The refresh path uses
    /// this so the outline stays live for the docked sidebar and the floating
    /// panel alike.
    var isFunctionListVisible: Bool {
        isFunctionListSidebarVisible || isFloatingFunctionListVisible
    }

    /// Whether the docked sidebar is showing. Menu validation reads this for
    /// the View > Function List checkmark.
    var isFunctionListSidebarVisible: Bool { dockedFunctionListVisible }

    /// Whether the reusable floating panel is on screen.
    var isFloatingFunctionListVisible: Bool {
        functionListController?.window?.isVisible ?? false
    }

    /// View > Function List. Shows or hides the docked sidebar. The item is
    /// nil-targeted so this method is both the action and (through
    /// `validateMenuItem`) the enabled state.
    ///
    /// When the floating panel is open it takes priority: this toggles it
    /// closed rather than leaving two Function Lists on screen. The sidebar's
    /// own state is untouched by that branch, so the next invocation hides it
    /// if it was also showing.
    @objc func toggleFunctionList(_ sender: Any?) {
        guard tabStore.selectedDocument != nil else { return }

        if isFloatingFunctionListVisible {
            functionListController?.close()
            return
        }

        setFunctionListSidebarVisible(!dockedFunctionListVisible)
    }

    /// View > Function List (Floating Window). The original reusable panel,
    /// kept as its own command now that the plain Function List item docks.
    @objc func toggleFloatingFunctionList(_ sender: Any?) {
        guard tabStore.selectedDocument != nil else { return }

        if isFloatingFunctionListVisible {
            functionListController?.close()
            return
        }

        let controller = functionListController ?? makeFunctionListController()
        // Always rebuild on open: the panel may have been closed while the
        // document changed, and a one-shot refresh is cheaper than keeping it
        // live in the background.
        controller.update(document: tabStore.selectedDocument)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.focusTable()
    }

    /// Function List menu validation: no document means no outline.
    func canShowFunctionList() -> Bool {
        tabStore.selectedDocument != nil
    }

    /// Shows or hides the docked sidebar and reserves/releases its width. The
    /// view stays in the hierarchy while hidden (cheap to re-show, and the
    /// session keeps its expansion state); layout decides whether it occupies
    /// space.
    private func setFunctionListSidebarVisible(_ visible: Bool) {
        guard visible != dockedFunctionListVisible else { return }
        dockedFunctionListVisible = visible

        if visible {
            let sidebar = functionListSidebar ?? makeFunctionListSidebar()
            functionListSidebar = sidebar
            if sidebar.superview == nil {
                view.addSubview(sidebar)
            }
            sidebar.isHidden = false
            sidebar.update(document: tabStore.selectedDocument)
        } else {
            functionListSidebar?.isHidden = true
        }

        updateLayout()
    }

    /// Moves the editor to `symbol` and highlights its name range. This is the
    /// same selection + scroll path Find in Files uses; the range comes from
    /// the model untouched and is only clamped for safety.
    func navigateToSymbol(_ symbol: FunctionSymbol) {
        guard let editor = editorContainer else { return }
        let length = (editor.textView.string as NSString).length
        guard symbol.range.location != NSNotFound,
              symbol.range.location <= length else { return }
        let clamped = NSRange(location: symbol.range.location,
                              length: min(symbol.range.length,
                                          length - symbol.range.location))
        // Open any collapsed ancestor fold first: otherwise Fold All would
        // leave the caret on a hidden range and the symbol line would not be
        // visible when we scroll to it.
        editor.reveal(location: clamped.location)
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }

    private func makeFunctionListController() -> FunctionListWindowController {
        let controller = FunctionListWindowController()
        controller.onSelectSymbol = { [weak self] symbol in
            self?.navigateToSymbol(symbol)
        }
        functionListController = controller
        return controller
    }

    private func makeFunctionListSidebar() -> FunctionListSidebarView {
        let sidebar = FunctionListSidebarView()
        sidebar.onSelectSymbol = { [weak self] symbol in
            self?.navigateToSymbol(symbol)
        }
        sidebar.onClose = { [weak self] in
            self?.setFunctionListSidebarVisible(false)
        }
        return sidebar
    }

    /// Pushes the selected document into whichever Function List surfaces are
    /// open. Closed surfaces are skipped so a refresh never pays for a model
    /// scan whose output cannot be seen; a nil document clears an open one.
    private func updateVisibleFunctionLists() {
        let document = tabStore.selectedDocument
        if isFloatingFunctionListVisible {
            functionListController?.update(document: document)
        }
        if isFunctionListSidebarVisible {
            functionListSidebar?.update(document: document)
        }
    }

    /// Coalesced rebuild for keystroke and programmatic-edit notifications.
    /// Does nothing while every Function List surface is hidden, so the
    /// model's regex scan only runs when its output can be seen.
    private func scheduleFunctionListUpdate() {
        guard isFunctionListVisible else { return }
        functionListRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isFunctionListVisible else { return }
            self.updateVisibleFunctionLists()
        }
        functionListRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    /// Immediate rebuild used by tab switches and language changes. The panel
    /// and sidebar skip the work when the text/language are unchanged, so this
    /// cannot double-scan the same buffer.
    private func refreshFunctionListImmediately() {
        functionListRefreshWorkItem?.cancel()
        functionListRefreshWorkItem = nil
        guard isFunctionListVisible else { return }
        updateVisibleFunctionLists()
    }

    // MARK: - Document List

    /// Whether the reusable panel is currently on screen. Menu validation uses
    /// this to keep the View item's checkmark in step with the window.
    var isDocumentListVisible: Bool {
        documentListController?.window?.isVisible ?? false
    }

    /// View > Document List. Shows or hides the panel listing every open document.
    @objc func toggleDocumentList(_ sender: Any?) {
        if let controller = documentListController, controller.window?.isVisible == true {
            controller.close()
            return
        }

        let controller = documentListController ?? makeDocumentListController()
        refreshDocumentList(using: controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.focusTable()
    }

    /// Builds the reusable Document List panel and wires selection.
    func makeDocumentListController() -> DocumentListWindowController {
        let controller = DocumentListWindowController()
        controller.onSelect = { [weak self] documentID in
            guard let self else { return }
            for pane in self.allPanes {
                if let index = pane.tabStore.documents.firstIndex(where: { $0.id == documentID }) {
                    self.focusGroup(pane.group)
                    self.selectTab(at: index)
                    self.view.window?.makeKeyAndOrderFront(nil)
                    if let editor = self.editorContainer {
                        self.view.window?.makeFirstResponder(editor.textView)
                    }
                    return
                }
            }
        }
        documentListController = controller
        return controller
    }

    /// Rebuilds the Document List when it is visible so it tracks tab changes,
    /// renames, and moves.
    func refreshDocumentList() {
        guard let controller = documentListController, isDocumentListVisible else { return }
        refreshDocumentList(using: controller)
    }

    private func refreshDocumentList(using controller: DocumentListWindowController) {
        let items = allPanes.flatMap { pane in
            pane.tabStore.documents.map { doc in
                DocumentListItem(documentID: doc.id,
                                 name: doc.name,
                                 path: doc.filePath?.path ?? "")
            }
        }
        controller.update(items: items)
    }

    // MARK: - Run command

    /// Single reusable Run… panel. The Run menu item is nil-targeted, so this
    /// controller owns both the action and the no-document validation.
    private var runCommandController: RunCommandWindowController?

    /// Run > Run… (F5). The panel itself is display-only: it never writes to
    /// the document or its undo stack, it only reads the current file path and
    /// caret line to fill `$(...)` placeholders.
    @objc func showRunCommandDialog(_ sender: Any?) {
        guard canRunCommand() else { return }
        let controller = runCommandPanel()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    /// Lazily creates (and then always returns) the one Run… panel. Internal so
    /// app tests can assert the single-instance contract without showing it.
    func runCommandPanel() -> RunCommandWindowController {
        if let runCommandController { return runCommandController }

        let controller = RunCommandWindowController()
        // Resolved on every Run press against the tab that is selected then.
        controller.contextProvider = { [weak self] in
            self?.currentCommandContext() ?? ExternalCommandContext()
        }
        runCommandController = controller
        return controller
    }

    /// The placeholder context for the selected document at this instant.
    /// Uses `LineIndex` like the status bar, so `$(CURRENT_LINE)` matches the
    /// Ln label; an untitled buffer simply has no file path.
    func currentCommandContext() -> ExternalCommandContext {
        guard let doc = tabStore.selectedDocument else { return ExternalCommandContext() }
        let caret = editorContainer?.textView.selectedRange.location ?? 0
        return RunCommandWindowController.context(for: doc, caretLocation: caret)
    }

    /// Run… needs a document; the panel's placeholders are defined relative to
    /// one, and validation disables the menu item with none open.
    func canRunCommand() -> Bool {
        tabStore.selectedDocument != nil
    }

    // MARK: - Column Editor (P17g-3)

    /// One reusable Column Editor panel. The Search menu item is nil-targeted,
    /// so this controller owns the action, the validation and the apply path;
    /// the panel itself only collects parameters and reports them via `onApply`.
    private var columnEditorPanelController: ColumnEditorDialog?

    /// Lazily creates (and then always returns) the one Column Editor panel.
    /// Internal so app tests can inspect its wiring without showing it.
    func columnEditorDialog() -> ColumnEditorDialog {
        if let columnEditorPanelController { return columnEditorPanelController }
        let dialog = ColumnEditorDialog()
        dialog.onApply = { [weak self] parameters in
            self?.focusedEditor?.applyColumnEditor(text: parameters.textValue,
                                                   numbers: parameters.numbers)
        }
        columnEditorPanelController = dialog
        return dialog
    }

    /// Search > Column Editor… (N++ Alt+C). Without a column selection there
    /// are no rows to insert into, so the menu item stays disabled.
    @objc func showColumnEditor(_ sender: Any?) {
        guard canShowColumnEditor() else { return }
        let dialog = columnEditorDialog()
        dialog.showWindow(nil)
        dialog.window?.makeKeyAndOrderFront(nil)
    }

    func canShowColumnEditor() -> Bool {
        guard let doc = tabStore.selectedDocument, !doc.isReadOnly else { return false }
        return focusedEditor?.hasColumnSelection ?? false
    }

    // MARK: - External change monitoring

    /// Watches open files for on-disk edits by other programs. Spec requires a
    /// reload path; the model had no file monitoring at all. A clean buffer
    /// reloads silently, a dirty buffer keeps its edits and flags the tab.
    private var watchTimer: Timer?
    private var seenModDates: [UUID: Date] = [:]

    /// Documents explicitly in tail-follow mode (Tools > Monitor File). This is
    /// the single monitoring surface: the watcher still detects changes for
    /// every open file, but a document in this set reloads even while dirty and
    /// follows appended text to the bottom of the view.
    private var fileMonitoringIDs: Set<UUID> = []

    /// Test seam for the external-change save prompt, which would block a
    /// headless test on `runModal()`. Production leaves this nil and answers
    /// through the NSAlert in ``externalChangeResolution(for:)``.
    var externalChangeResolver: ((DocumentModel) -> ExternalChangeResolution)?

    /// True while `doc` is in tail-follow mode (Tools > Monitor File).
    func isFileMonitoring(_ doc: DocumentModel) -> Bool {
        fileMonitoringIDs.contains(doc.id)
    }

    /// Explicitly enables/disables tail-follow mode for one document.
    ///
    /// Enabling records the file's current mtime as the watcher baseline, so
    /// switching tail mode on never immediately reloads an edit that happened
    /// earlier. The poll interval shortens while any document is tailed.
    func setFileMonitoring(_ monitoring: Bool, for doc: DocumentModel) {
        if monitoring {
            fileMonitoringIDs.insert(doc.id)
            if let path = doc.filePath?.path,
               let attrs = try? FileManager.default.attributesOfItem(atPath: path),
               let modDate = attrs[.modificationDate] as? Date {
                seenModDates[doc.id] = modDate
            }
        } else {
            fileMonitoringIDs.remove(doc.id)
        }
        if watchTimer != nil {
            startFileWatching()
        }
    }

    /// Tools > Monitor File. The menu item is nil-targeted so validation can
    /// disable it for untitled buffers and draw the per-document checkmark.
    @objc func toggleFileMonitoring(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }
        setFileMonitoring(!isFileMonitoring(doc), for: doc)
        refreshTabBar()
        updateEditor()
        updateStatusBar()
    }

    /// Cadence the watcher would use right now: tail mode needs a short poll to
    /// feel live, while ordinary external-change detection keeps the cheaper
    /// shipped cadence. Internal rather than inspecting the private `Timer`, so
    /// tests can pin the 0.5 / 2.0 rule and the last-tailed-tab restoration.
    func currentWatchInterval() -> TimeInterval {
        fileMonitoringIDs.isEmpty ? 2.0 : 0.5
    }

    private func startFileWatching() {
        stopFileWatching()
        let interval = currentWatchInterval()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.checkExternalChanges()
        }
        timer.tolerance = interval / 4
        watchTimer = timer
    }

    private func stopFileWatching() {
        watchTimer?.invalidate()
        watchTimer = nil
    }

    /// Outcome of comparing a file-backed document's buffer with its on-disk
    /// text. `.failed` is deliberately distinct from `.unchanged`: when the
    /// bytes cannot be read or decoded the buffer was NOT replaced, so callers
    /// must not treat it as proof that disk matches memory.
    private enum DiskReloadResult {
        case reloaded
        case unchanged
        case failed(String)
    }

    /// Reloads a clean file-backed document's buffer from disk through the
    /// shared storage, making the on-disk text the clean baseline. The result
    /// distinguishes "already matches the buffer" from "could not read/decode
    /// the file": only `.reloaded` replaced the buffer and only `.unchanged`
    /// proves it already equals disk. On `.failed` the buffer is left exactly
    /// as it was, dirty state included.
    ///
    /// `registersUndo` is `true` for explicit reloads (File > Reload, opening
    /// an already-open clean file) and `false` for watcher-driven reloads: a
    /// tailed log is replaced many times a second, and each undo entry retains
    /// a full copy of the previous buffer. A watcher reload also
    /// clears the document's existing undo stack, because those entries were
    /// registered against the buffer it just replaced.
    private func reloadDocument(_ doc: DocumentModel,
                                from url: URL,
                                registersUndo: Bool = true) -> DiskReloadResult {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .failed("could not read the file: \(error.localizedDescription)")
        }
        // Same decode as openFile: the document's own encoding, with a leading
        // BOM stripped, so UTF-16/CP1252 files reload correctly.
        guard let text = EncodingDetective.decodeForEditing(data, as: doc.encoding) else {
            return .failed("its bytes are not valid \(doc.encoding).")
        }
        guard text != doc.text else { return .unchanged }
        doc.keepsBOM = EncodingDetective.detectBOM(of: data) != nil
        // Reload through the shared buffer: the visible editor updates
        // immediately and reloadText makes the on-disk text the clean
        // baseline in the same notification. The notice is synchronous, so
        // the flag hides this non-user edit from the change-history seam;
        // clearing the since-save log keeps the history's dirty view
        // consistent with the now-clean document.
        isReloadingDocument = true
        doc.reloadText(text, registersUndo: registersUndo)
        isReloadingDocument = false
        if !registersUndo {
            // A watcher-driven reload replaces the whole buffer, so undo
            // closures registered before it capture ranges (and text) from a
            // buffer that no longer exists. Applying one after the reload would
            // silently edit the new text at those stale offsets. The reload is
            // a new baseline: drop the old stack instead of leaving it live.
            doc.undoManager.removeAllActions()
        }
        changeHistories[doc.id]?.markSaved()
        return .reloaded
    }

    /// Shared body of File > Reload and the external-change prompt's Reload
    /// choice. The caller has already got the user's consent; this refreshes
    /// the buffer from disk, rebaselines the watcher, and repaints chrome.
    /// `reloadText` preserves bookmarks and folds by design.
    ///
    /// Returns false only when the disk text could not be loaded. In that case
    /// the buffer (and its dirty flag) is untouched, the error is surfaced, and
    /// the watcher baseline is left alone so a later tick can retry.
    @discardableResult
    private func reloadDocumentFromDisk(_ doc: DocumentModel) -> Bool {
        guard let url = doc.filePath else { return false }
        guard FileManager.default.fileExists(atPath: url.path) else {
            showError("The file no longer exists on disk.")
            return false
        }

        switch reloadDocument(doc, from: url) {
        case .reloaded:
            break
        case .unchanged:
            // The on-disk text already matches the buffer. After a confirmed
            // discard that still means dropping the dirty baseline.
            doc.setModified(false)
        case .failed(let reason):
            // The buffer was NOT replaced. Keep it dirty: clearing dirty here
            // would pretend the edits reached disk and a later save would
            // silently destroy them.
            showError("Failed to reload \(doc.name): \(reason)")
            return false
        }

        // The explicit reload supersedes this tick's external-change signal.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let modDate = attrs[.modificationDate] as? Date {
            seenModDates[doc.id] = modDate
        }

        refreshTabBar()
        updateEditor(forceRebind: true)
        updateStatusBar()
        return true
    }

    /// Internal for app tests: exercises the same watcher path the timer runs.
    func checkExternalChanges() {
        for doc in allPanes.flatMap({ $0.tabStore.documents }) {
            guard let path = doc.filePath?.path else { continue }
            // One monitoring surface: the watcher follows every open file.
            // Tools > Monitor File only adds tail-follow semantics below; there
            // is no per-document opt-out that could strand a checkmarked toggle
            // between a watcher that refuses to reload and a save path that
            // silently overwrites an unseen disk edit.
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            guard let modDate = attrs?[.modificationDate] as? Date else { continue }

            // First sighting normally records the baseline, no reload. A
            // restored document is the exception: it carries the modification
            // date it was saved at, so comparing against that detects an edit
            // another program made while the app was closed. Without this the
            // current date became the baseline and the next save silently
            // overwrote that edit. New documents and old sessions without the
            // saved date keep the plain baseline behaviour.
            let previous = seenModDates[doc.id] ?? doc.savedModificationDate
            guard let previous else {
                seenModDates[doc.id] = modDate
                continue
            }
            guard modDate > previous else {
                // At (or behind) the baseline. Recording the current date
                // gives a restored document a baseline after this first look;
                // for an existing baseline it is the same date.
                seenModDates[doc.id] = modDate
                continue
            }

            if isFileMonitoring(doc) {
                // Tools > Monitor File: tail -f semantics. Suppress the
                // dirty-buffer conflict prompt and take the on-disk text
                // instead. Reloading a dirty buffer is deliberate here; the
                // reload is not an undo step (P-10) because appends repeat.
                let followsEnd = isViewportAtDocumentEnd(doc)
                let previousLength = (doc.text as NSString).length
                let previousSelection = tailSelection(of: doc)
                guard FileManager.default.fileExists(atPath: path) else { continue }
                switch reloadDocument(doc, from: URL(fileURLWithPath: path),
                                      registersUndo: false) {
                case .reloaded:
                    seenModDates[doc.id] = modDate
                    // P-09: an append must NOT force a rebind. The document
                    // owns the storage the bound editor is already showing, so
                    // the text is live; a forced bind rebuilt folds, bookmarks
                    // and hidden lines and recaptured/reapplied editor state on
                    // every 0.5 s tick. The model's change notice already
                    // re-highlights the active buffer, updates the function
                    // list, tab dots and window title, so only the parked
                    // caret/scroll needs correction here.
                    //
                    // `previousSelection` is nil when no pane has this document
                    // selected: nothing is on screen, so no editor is bound to
                    // it and there is nothing to rebind. The shared storage is
                    // current and the next bind adopts it.
                    if let previousSelection {
                        // Put the whole parked state back first (the setter
                        // clamps a shrunk buffer and keeps non-empty and
                        // multi-caret selections), then let the tail rule move
                        // a lone end-of-buffer caret forward.
                        restoreParkedCaret(doc, previousSelection: previousSelection)
                        if followsEnd {
                            followDocumentEnd(doc,
                                              previousLength: previousLength,
                                              previousSelection: previousSelection)
                        }
                    }
                case .unchanged:
                    seenModDates[doc.id] = modDate
                case .failed:
                    // As below: keep the old baseline so the next tick retries.
                    continue
                }
                continue
            }

            if doc.unsavedChanges {
                // Dirty buffer: keep the user's edits. setModified(true) used
                // to stand here, but it is a no-op once the document is
                // already dirty. Record the conflict explicitly instead and
                // refresh the chrome so the tab keeps showing its dirty state.
                // Move the baseline forward too, so the conflict is not
                // re-announced every tick.
                seenModDates[doc.id] = modDate
                doc.noteExternalChange()
                NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
                continue
            }
            guard FileManager.default.fileExists(atPath: path) else { continue }
            // Watcher-driven, not user-initiated: do not add a full-buffer
            // undo entry for a change the user did not make (P-10).
            switch reloadDocument(doc, from: URL(fileURLWithPath: path),
                                  registersUndo: false) {
            case .reloaded:
                seenModDates[doc.id] = modDate
                if allPanes.contains(where: { $0.tabStore.selectedDocument === doc }) {
                    updateEditor(forceRebind: true)
                }
            case .unchanged:
                seenModDates[doc.id] = modDate
            case .failed:
                // Leave the baseline at the previous date so a transient read
                // or decode failure is retried on the next tick. Never alert
                // from the watcher.
                continue
            }
        }
    }

    /// True when `doc` is selected in a pane whose viewport is at the bottom.
    /// A missing or not-yet-laid-out editor counts as the end, so a headless
    /// window still follows appends instead of silently doing nothing.
    ///
    /// Uses the scroll view's `documentVisibleRect` (the visible slice in
    /// document coordinates) rather than the clip view's own bounds, and takes
    /// the content height from the layout manager when the text view's frame
    /// has been resized to the viewport. The editor sets
    /// `textView.autoresizingMask = [.width, .height]`, which can make
    /// `textView.frame.maxY` track the clip height; reading only that frame
    /// would then make every viewport look bottom-pinned and yank a user who
    /// is reading scrollback to the new end (P-14).
    func isViewportAtDocumentEnd(_ doc: DocumentModel) -> Bool {
        guard let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc })
        else { return false }
        let textView = pane.editor.textView
        let scrollView = pane.editor.scrollView
        let clip = scrollView.contentView
        let contentBottom = documentContentBottom(of: textView,
                                                  viewportHeight: clip.bounds.height)
        guard contentBottom > clip.bounds.height else { return true }
        return scrollView.documentVisibleRect.maxY >= contentBottom - 4
    }

    /// Bottom of the laid-out text in document-view coordinates. The text
    /// view's frame is normally content-sized, but its `.height` autoresizing
    /// mask can collapse it to the viewport; the layout manager's used rect is
    /// the content height in that case.
    private func documentContentBottom(of textView: NSTextView,
                                       viewportHeight: CGFloat) -> CGFloat {
        var bottom = textView.frame.maxY
        guard bottom <= viewportHeight + 4,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return bottom }
        let used = layoutManager.usedRect(for: container)
        bottom = max(bottom,
                     textView.textContainerOrigin.y
                        + used.maxY
                        + textView.textContainerInset.height)
        return bottom
    }

    /// The selected pane's full caret state before a tail reload, or nil when
    /// the document is not the visible tab (nothing to follow).
    /// The container's mirrored state is what carries a non-empty selection and
    /// any extra carets; the single-caret case still prefers the text view's
    /// live range because a programmatic `setSelectedRange` is authoritative
    /// even before the selection notification reaches the container.
    private func tailSelection(of doc: DocumentModel) -> MultiCaretState? {
        guard let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc }),
              pane.boundDocument === doc
        else { return nil }
        let state = pane.editor.multiCaretState
        guard state.count > 1 else {
            return MultiCaretState(caret: pane.editor.textView.selectedRange)
        }
        return state
    }

    /// After a tail reload, keep a bottom-pinned viewport at the new end. The
    /// caret follows only when it sat at the old end, so a caret parked in the
    /// middle of the buffer stays put. A user who scrolled up is untouched.
    private func followDocumentEnd(_ doc: DocumentModel,
                                   previousLength: Int,
                                   previousSelection: MultiCaretState?) {
        guard let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc }),
              pane.boundDocument === doc
        else { return }
        let textView = pane.editor.textView
        let length = (doc.text as NSString).length
        if let previousSelection,
           previousSelection.count == 1,
           let caret = previousSelection.primaryCaret,
           caret.length == 0,
           caret.location >= previousLength {
            textView.setSelectedRange(NSRange(location: length, length: 0))
        }
        textView.scrollRangeToVisible(NSRange(location: length, length: 0))
    }

    /// Puts the parked caret state back after a tail reload. The buffer is
    /// shared, but AppKit may still move the selection when the whole text is
    /// replaced, so a mid-buffer caret — or a non-empty selection, or a
    /// multi-caret state — is restored explicitly. `setMultiCaretState`
    /// normalizes every caret to the current buffer, so a file that shrank (log
    /// rotation) can never leave a range past the end: the long-running
    /// 30 KB-caret-on-a-2 KB-buffer crash is clamped here exactly like
    /// `applyEditorState` clamps a restored caret.
    private func restoreParkedCaret(_ doc: DocumentModel, previousSelection: MultiCaretState?) {
        guard let previousSelection,
              let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc }),
              pane.boundDocument === doc
        else { return }
        pane.editor.setMultiCaretState(previousSelection)
    }

    // MARK: - View

    /// View > Fold All. Nil-targeted so menu validation can disable it when
    /// there is no document or nothing foldable. It dispatches through
    /// ``performCommand(identifier:)`` so the action is macro-recorded like any
    /// other command.
    @objc func foldAll(_ sender: Any?) {
        performCommand(identifier: "fold-all")
    }

    /// View > Unfold All. Recorded through the same capture point as Fold All.
    @objc func unfoldAll(_ sender: Any?) {
        performCommand(identifier: "unfold-all")
    }

    /// View > Fold Current Level. Targets the innermost fold containing the
    /// caret line; separate from Unfold Current Level (no toggle preference).
    @objc func foldCurrentLevel(_ sender: Any?) {
        performCommand(identifier: "fold-current-level")
    }

    /// View > Unfold Current Level. The inverse of Fold Current Level.
    @objc func unfoldCurrentLevel(_ sender: Any?) {
        performCommand(identifier: "unfold-current-level")
    }

    /// View > Fold Level > Fold Level 1...8. The menu item's tag carries the
    /// 1-based nesting depth, like the tab-colour items.
    @objc func foldLevel(_ sender: NSMenuItem) {
        guard (1...8).contains(sender.tag) else { return }
        performCommand(identifier: "fold-level-\(sender.tag)")
    }

    /// View > Unfold Level > Unfold Level 1...8. The tag carries the depth.
    @objc func unfoldLevel(_ sender: NSMenuItem) {
        guard (1...8).contains(sender.tag) else { return }
        performCommand(identifier: "unfold-level-\(sender.tag)")
    }

    /// Every fold-level command requires an open document with at least one
    /// foldable range, matching Fold All. The level commands validate the same
    /// way whether or not that depth currently exists: depth is cheap to ask
    /// for and the action is a no-op when the document has no such level.
    func canFoldCurrentLevel() -> Bool {
        canFoldAll()
    }

    func canUnfoldCurrentLevel() -> Bool {
        canFoldAll()
    }

    func canFoldLevel(_ depth: Int) -> Bool {
        (1...8).contains(depth) && canFoldAll()
    }

    func canUnfoldLevel(_ depth: Int) -> Bool {
        (1...8).contains(depth) && canFoldAll()
    }

    /// Both fold-all commands require an open document with at least one
    /// foldable range; plain text has nothing to collapse or expand.
    func canFoldAll() -> Bool {
        tabStore.selectedDocument != nil && (editorContainer?.hasFoldableRanges ?? false)
    }

    func canUnfoldAll() -> Bool {
        canFoldAll()
    }

    /// View > Hide Lines. Hides the selected whole lines, or the caret's line
    /// when nothing is selected. Presentation-only: the buffer is untouched,
    /// so find/replace and line operations still see the hidden text.
    @objc func hideLines(_ sender: Any?) {
        _ = editorContainer?.hideSelectedLines()
    }

    /// View > Unhide Lines. Reveals the hidden block at the caret; with none
    /// there, reveals the first hidden block. The margin symbol and selecting
    /// across a block are the two targeted gestures.
    @objc func unhideLines(_ sender: Any?) {
        _ = editorContainer?.unhideSelectedLines()
    }

    /// Hiding needs a document with text. The editor refuses a hide that would
    /// leave no visible line, so validation stays simple and always enabled.
    func canHideLines() -> Bool {
        guard let doc = tabStore.selectedDocument else { return false }
        return !doc.text.isEmpty
    }

    func canUnhideLines() -> Bool {
        editorContainer?.hasHiddenLines ?? false
    }

    // MARK: - Tab colours

    /// View > Tab > Apply Color 1...5. The tag carries the 1-based colour
    /// index. Colours live on the document, so a tab moved to the other pane
    /// keeps its bar and the session restores it.
    @objc func applyTabColor(_ sender: NSMenuItem) {
        guard let doc = tabStore.selectedDocument,
              sender.tag >= 1, sender.tag <= TabColorPalette.colorCount else { return }
        doc.tabColorIndex = sender.tag
        refreshTabBar()
    }

    /// View > Tab > Remove Color. Resets the document's bar to none.
    @objc func removeTabColor(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument, doc.tabColorIndex != nil else { return }
        doc.tabColorIndex = nil
        refreshTabBar()
    }

    /// Applying a colour needs an open document; the colour itself is free.
    func canApplyTabColor() -> Bool {
        tabStore.selectedDocument != nil
    }

    /// Removing is only meaningful once a colour is set.
    func canRemoveTabColor() -> Bool {
        tabStore.selectedDocument?.tabColorIndex != nil
    }

    /// View > Word Wrap. Routes through the registry so the toggle is recorded
    /// while a macro is being captured.
    func toggleWordWrap() {
        performCommand(identifier: "toggle-word-wrap")
    }

    // MARK: - Read-Only (P16d-3)

    /// Edit > Read-Only: flip only the focused document. The editor veto reads
    /// the flag directly, so no rebind is needed; the dirty flag is untouched.
    @objc func toggleReadOnly() {
        guard let doc = tabStore.selectedDocument else { return }
        doc.setReadOnly(!doc.isReadOnly)
        refreshReadOnlyMenuCheckmarks()
    }

    /// Edit > Read-Only for All Documents: the focused document's NEW state
    /// wins, so a read-only toggle locks every tab and unlocking unlocks them.
    /// Spans both split panes, matching the other "all documents" commands.
    @objc func toggleReadOnlyForAll() {
        guard let doc = tabStore.selectedDocument else { return }
        let newState = !doc.isReadOnly
        for pane in allPanes {
            for document in pane.tabStore.documents {
                document.setReadOnly(newState)
            }
        }
        refreshReadOnlyMenuCheckmarks()
    }

    /// View > Document Map. The preference is global, so the store is the
    /// single write path: it posts `.preferencesDidChange` and
    /// `handlePreferencesDidChange` applies the new value to every pane.
    func toggleDocumentMap() {
        let visible = !preferences.minimapVisible
        try? PreferencesStore.update { $0.minimapVisible = visible }
    }

    /// View > Show Symbol > Show Space and Tab. Like Document Map, the store is
    /// the single write path: `.preferencesDidChange` pushes the new value to
    /// every pane through `handlePreferencesDidChange`.
    func toggleShowWhitespace() {
        let visible = !preferences.showWhitespace
        try? PreferencesStore.update { $0.showWhitespace = visible }
    }

    /// View > Show Symbol > Show End of Line.
    func toggleShowEOL() {
        let visible = !preferences.showEOL
        try? PreferencesStore.update { $0.showEOL = visible }
    }

    /// View > Show Symbol > Show All Characters. Notepad++ treats this as one
    /// switch for space/tab and end-of-line glyphs together: it turns both on
    /// unless both are already on.
    func toggleShowAllCharacters() {
        let enable = !(preferences.showWhitespace && preferences.showEOL)
        try? PreferencesStore.update {
            $0.showWhitespace = enable
            $0.showEOL = enable
        }
    }

    /// View > Show Symbol > Show Indent Guide.
    func toggleShowIndentGuide() {
        let visible = !preferences.showIndentGuide
        try? PreferencesStore.update { $0.showIndentGuide = visible }
    }
    
    /// Applies `adjust` to the focused editor, then — when zoom-sync is on —
    /// copies the *resulting absolute scale* to every other open editor (both
    /// split groups) instead of stepping each pane by the same delta. Zoom is
    /// persisted per document, so panes may already sit at different scales;
    /// copying the focused scale is what leaves their text the same size.
    /// With zoom-sync off only the focused editor changes, exactly as before.
    private func applyZoomAdjustment(_ adjust: (EditorContainer) -> Void) {
        guard let focused = editorContainer else {
            if synchronizeZoom {
                for pane in allPanes { adjust(pane.editor) }
            }
            return
        }
        adjust(focused)
        guard synchronizeZoom else { return }

        let scale = focused.zoomScale
        for pane in allPanes where pane.editor !== focused {
            pane.editor.setZoomScale(scale)
        }
    }

    /// View > Zoom In. With Synchronize Across Views on, every editor adopts
    /// the focused editor's resulting scale.
    func zoomIn() {
        applyZoomAdjustment { $0.adjustZoom(byPoints: 1) }
    }

    /// View > Zoom Out. With Synchronize Across Views on, every editor adopts
    /// the focused editor's resulting scale.
    func zoomOut() {
        applyZoomAdjustment { $0.adjustZoom(byPoints: -1) }
    }

    /// View > Reset Zoom. With Synchronize Across Views on, every editor resets.
    func resetZoom() {
        applyZoomAdjustment { $0.resetZoom() }
    }

    // MARK: - Summary / Document Summary

    /// Tools > Document Summary… (the dialog's single home as of P-08). The
    /// dialog itself is the pure `SummaryWindowController` report generator
    /// over a copyable sheet; the menu item is nil-targeted and validated
    /// against a focused document.
    @objc func showSummary(_ sender: Any?) {
        SummaryWindowController.showSummary(activeController: self)
    }
    
    // MARK: - Encoding

    /// Encoding entries shared by the "Encode in" and "Convert to" submenus.
    /// The name resolves through `EncodingDetective.nsEncoding(from:)`, so both
    /// spellings of the UTF-16 variants stay in one place.
    static let encodingOptions: [(title: String, name: String)] = [
        ("UTF-8", "UTF-8"),
        ("UTF-16 LE", "UTF-16LE"),
        ("UTF-16 BE", "UTF-16BE"),
        ("ASCII", "ASCII"),
        ("ISO-8859-1", "ISO-8859-1"),
        ("Windows-1252", "Windows-1252")
    ]

    /// "Encode in": reinterpret the file's raw bytes with `encoding` without
    /// transcoding. The file on disk is left untouched; the buffer becomes the
    /// faithful decode of those same bytes, so the document stays clean.
    @objc func encodeIn(_ encoding: String) {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }
        guard !doc.isReadOnly else {
            showError("This document is read-only. Edit > Read-Only to unlock it first.")
            return
        }
        guard doc.redecodeFromDisk(as: encoding) else {
            showError("This file's bytes are not valid \(encoding).")
            return
        }
        updateEditor(forceRebind: true)
        refreshTabBar()
        updateStatusBar()
    }

    /// "Convert to": retarget the next save at `encoding` and mark the document
    /// dirty. The buffer is not re-decoded, so "Encode in" and "Convert to" can
    /// mark different entries at the same time.
    @objc func convertToEncoding(_ encoding: String) {
        guard let doc = tabStore.selectedDocument else { return }
        do {
            try doc.convertEncoding(to: encoding)
        } catch {
            showError("Failed to convert to \(encoding): \(error.localizedDescription)")
            return
        }
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        refreshTabBar()
        updateStatusBar()
    }

    /// "Encode in" needs raw bytes on disk; an untitled buffer has none. It
    /// also rewrites the file on save, so a locked document stays disabled.
    func canEncodeIn(_ encoding: String) -> Bool {
        guard let doc = tabStore.selectedDocument, !doc.isReadOnly,
              let path = doc.filePath else { return false }
        return FileManager.default.fileExists(atPath: path.path)
    }

    /// "Convert to" is available only when the current text can actually be
    /// written in the target encoding (ASCII cannot hold emoji, for example),
    /// and only on an unlocked document.
    func canConvertTo(_ encoding: String) -> Bool {
        guard let doc = tabStore.selectedDocument, !doc.isReadOnly else { return false }
        return doc.canEncode(as: encoding)
    }

    /// Encoding > Line Endings: retarget the bytes the next save writes. The
    /// buffer stays LF-only, so the change is not a text edit; the document's
    /// dirty chrome is refreshed explicitly.
    func setEOL(_ eol: String) {
        guard let doc = tabStore.selectedDocument else { return }
        // "Convert to" line endings only retargets the next save: the LF-only
        // buffer is untouched, so there is no text notification to observe.
        // Refresh the dirty chrome explicitly, exactly like Convert to
        // encoding, or the tab dot, window edited flag and scheduled session
        // write would all miss the new pending conversion.
        doc.convertEOL(to: eol)
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        updateStatusBar()
    }

    // MARK: - Editor commands

    /// Whether a registry command would actually change the selected document.
    ///
    /// Menu validation uses the command's own pure transform, so "cannot apply"
    /// means the exact no-op cases: no document, an unknown identifier, or a
    /// command that would leave the buffer unchanged (move the first line up,
    /// change case with only a caret, delete an empty document, and so on).
    func canPerformCommand(identifier: String) -> Bool {
        guard let editor = editorContainer,
              let doc = tabStore.selectedDocument,
              let command = commandRegistry.command(for: identifier) else {
            return false
        }
        if command.viewExecute != nil {
            return canPerformViewCommand(identifier)
        }
        // Block comment needs the focused language's delimiter pair, which the
        // bare command does not carry. Validation therefore asks the same
        // metadata resolver the menu action uses: enabled exactly when the
        // language declares a complete pair and the document is writable, so
        // Python/Shell/JSON/Plain/Diff stay disabled rather than guessing a
        // C-family pair.
        if identifier == "toggle-block-comment" {
            return !doc.isReadOnly
                && CommentPrefixResolver.blockCommentParameter(for: doc) != nil
        }
        // The bookmarked-line commands have applicability rules that the
        // pure transform cannot express: Copy changes only the pasteboard,
        // Paste needs a clipboard the command cannot see here, and Inverse is
        // available on any non-empty document. Copy and Inverse are read-safe;
        // the three editing commands are disabled on a locked document, exactly
        // as ``commandResult`` would reject their text/bookmark result.
        switch identifier {
        case "bookmark-copy-lines":
            return !doc.bookmarkState.isEmpty
        case "bookmark-cut-lines",
             "bookmark-paste-replace-lines",
             "bookmark-remove-lines":
            return !doc.isReadOnly && !doc.bookmarkState.isEmpty
        case "bookmark-inverse":
            return !doc.text.isEmpty
        default:
            break
        }
        if let applicable = tokenStyleApplicability(identifier: identifier,
                                                    doc: doc,
                                                    editor: editor) {
            return applicable
        }
        let state = DocumentState(text: doc.text,
                                  selection: editor.textView.selectedRange,
                                  bookmarkState: doc.bookmarkState,
                                  tokenStyleState: doc.editorState.tokenStyleState)
        if let result = commandRegistry.execute(identifier, on: state), command.documentExecute != nil {
            // Read-only documents still allow selection and bookmark changes,
            // but a text or token-style mutation is a no-op there.
            guard !doc.isReadOnly || !commandMutatesDocument(from: state, to: result) else {
                return false
            }
            // Bookmark commands can change only the bookmarks or only the
            // selection; compare the whole state so those are not reported as
            // no-ops.
            return result != state
        }
        let result = command.execute(doc.text, editor.textView.selectedRange)
        return result.text != doc.text && !doc.isReadOnly
    }

    /// View commands are only applicable when the live editor can service
    /// their hook: folding needs foldable ranges, wrapping only needs an open
    /// document. The identifiers mirror ``CommandRegistry/defaultViewCommands``.
    private func canPerformViewCommand(_ identifier: String) -> Bool {
        switch identifier {
        case "select-all-occurrences",
             "multi-select-next-ignore-case",
             "multi-select-next-match-case",
             "multi-select-next-whole-word",
             "multi-select-skip-current",
             "multi-select-undo-latest":
            return canPerformMultiSelectCommand(identifier)
        case "begin-end-select", "begin-end-select-column":
            return canPerformBeginEndSelectCommand(identifier)
        case "fold-all": return canFoldAll()
        case "unfold-all": return canUnfoldAll()
        case "fold-current-level": return canFoldCurrentLevel()
        case "unfold-current-level": return canUnfoldCurrentLevel()
        case "toggle-word-wrap": return editorContainer != nil
        default:
            if let depth = levelCommandDepth(identifier, prefix: "fold-level-") {
                return canFoldLevel(depth)
            }
            if let depth = levelCommandDepth(identifier, prefix: "unfold-level-") {
                return canUnfoldLevel(depth)
            }
            return false
        }
    }

    /// Menu validation for the Search > Multi-select commands.
    ///
    /// Every command needs a focused, non-empty buffer. Query-driven commands
    /// also need a non-empty find query — without one there is no match list to
    /// select from. Undo Latest instead needs a caret that was actually added
    /// this session, which the editor tracks in its add-order stack.
    private func canPerformMultiSelectCommand(_ identifier: String) -> Bool {
        guard editorContainer != nil,
              (tabStore.selectedDocument?.textStorage.length ?? 0) > 0 else { return false }
        if identifier == "multi-select-undo-latest" {
            return editorContainer?.canUndoLatestMultiSelect ?? false
        }
        return !findQuery.isEmpty
    }

    /// Menu validation for the Search > Begin/End Select pair.
    ///
    /// A focused, non-empty buffer is all either item needs. The Begin half
    /// anchors the caret; the End half is a no-op when no anchor is pending, but
    /// Notepad++ disables nothing here, so the item stays enabled — the command
    /// simply reports no change. An anchor being pending is therefore not a
    /// validation condition (it is exposed on the editor for tests/UI only).
    private func canPerformBeginEndSelectCommand(_ identifier: String) -> Bool {
        guard identifier == "begin-end-select" || identifier == "begin-end-select-column" else {
            return false
        }
        return editorContainer != nil && (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
    }

    /// The 1-based depth encoded in a fold/unfold level command identifier.
    private func levelCommandDepth(_ identifier: String, prefix: String) -> Int? {
        guard identifier.hasPrefix(prefix),
              let depth = Int(identifier.dropFirst(prefix.count)),
              (1...8).contains(depth) else { return nil }
        return depth
    }

    /// Applicability for the Search > token style commands, or `nil` when
    /// `identifier` is not one of them.
    ///
    /// The pure transform cannot express these rules: Copy only changes the
    /// pasteboard, and the style commands are enabled by what the document
    /// currently has, not by whether running them would move the caret.
    private func tokenStyleApplicability(identifier: String,
                                         doc: DocumentModel,
                                         editor: EditorContainer) -> Bool? {
        let selection = editor.textView.selectedRange
        let styles = doc.editorState.tokenStyleState

        if let style = tokenStyleNumber(identifier, prefix: "style-all-occurrences-") {
            return !doc.isReadOnly && style > 0
                && SearchEngine.selectionSearchRange(text: doc.text,
                                                     selection: selection) != nil
        }
        if let style = tokenStyleNumber(identifier, prefix: "style-one-token-") {
            return !doc.isReadOnly && style > 0
                && SearchEngine.selectionSearchRange(text: doc.text,
                                                     selection: selection) != nil
        }
        if identifier == "clear-style-all" {
            return !doc.isReadOnly && !styles.isEmpty
        }
        if let style = tokenStyleNumber(identifier, prefix: "clear-style-") {
            return !doc.isReadOnly && styles.hasRanges(for: style)
        }
        if let style = tokenStyleNumber(identifier, prefix: "jump-up-") {
            return styles.hasRanges(for: style)
        }
        if let style = tokenStyleNumber(identifier, prefix: "jump-down-") {
            return styles.hasRanges(for: style)
        }
        if let style = tokenStyleNumber(identifier, prefix: "copy-styled-text-") {
            return styles.hasRanges(for: style)
        }
        if identifier == "copy-styled-text-all" {
            return !doc.text.isEmpty
        }
        return nil
    }

    /// The style number encoded in `identifier` after `prefix`, if valid.
    private func tokenStyleNumber(_ identifier: String, prefix: String) -> Int? {
        guard identifier.hasPrefix(prefix) else { return nil }
        let suffix = identifier.dropFirst(prefix.count)
        guard let style = Int(suffix),
              TokenStyleState.styleNumbers.contains(style) else { return nil }
        return style
    }

    /// Runs a registry command against the selected document.
    ///
    /// The command receives the full ``DocumentState`` (text, selection and
    /// bookmarks) so line edits and bookmark commands share one path. A text
    /// change is applied as one `DocumentModel` replacement on the document's
    /// undo stack; bookmark changes go back to the document and the editor
    /// container so the gutter markers update immediately.
    ///
    /// View-only commands (fold-all/unfold-all/toggle-word-wrap) take the same
    /// recording path but execute through ``EditorCommandContext`` against the
    /// live editor, because their effect is not part of the document text.
    @discardableResult
    func performCommand(identifier: String, parameter: String? = nil) -> Bool {
        guard let editor = editorContainer,
              let doc = tabStore.selectedDocument,
              let command = commandRegistry.command(for: identifier) else {
            return false
        }

        if command.viewExecute != nil {
            // The single macro capture point, view-command path. Recording
            // happens before execution, matching the text-command path.
            macroRecorder.record(identifier, parameter: parameter)
            return commandRegistry.executeView(identifier,
                                               context: editorCommandContext(for: editor)) ?? false
        }

        guard let outcome = commandResult(identifier: identifier,
                                          parameter: parameter,
                                          doc: doc,
                                          editor: editor) else {
            return false
        }

        // The single macro capture point: every command that actually runs
        // through the registry is appended while recording. Replay never calls
        // back into here — `MacroModel.replay` runs each step through the
        // registry directly and the app applies one final result — so playing a
        // macro cannot re-record its own steps.
        macroRecorder.record(identifier, parameter: parameter)

        let changed = applyCommandResult(outcome.state, to: doc, editor: editor)
        return changed || outcome.wroteClipboard
    }

    /// Installs the live-editor hooks a view-only command needs.
    ///
    /// The closures read the current editor at execution time (not at definition
    /// time), and report whether anything actually changed.
    private func editorCommandContext(for editor: EditorContainer) -> EditorCommandContext {
        EditorCommandContext(
            foldAll: { editor.foldAll() > 0 },
            unfoldAll: { editor.unfoldAll() > 0 },
            toggleWordWrap: { editor.setWordWrapEnabled(!editor.isWordWrapEnabled) },
            foldCurrentLevel: { editor.foldCurrentLevel() },
            unfoldCurrentLevel: { editor.unfoldCurrentLevel() },
            foldLevel: { editor.foldLevel($0) > 0 },
            unfoldLevel: { editor.unfoldLevel($0) > 0 },
            multiSelect: { [weak self] operation in
                guard let self else { return false }
                return editor.performMultiSelect(operation, query: self.findQuery)
            },
            beginEndSelect: { editor.performBeginEndSelect($0) }
        )
    }

    /// Resolves a registry command against the selected document's live state,
    /// passing the macro-style parameter when the command accepts one.
    ///
    /// Clipboard commands read the current pasteboard and write a returned
    /// payload. `wroteClipboard` lets ``performCommand(identifier:parameter:)``
    /// report success even when the buffer itself did not change (Copy).
    private func commandResult(identifier: String,
                               parameter: String?,
                               doc: DocumentModel,
                               editor: EditorContainer) -> (state: DocumentState, wroteClipboard: Bool)? {
        let state = DocumentState(text: doc.text,
                                  selection: editor.textView.selectedRange,
                                  bookmarkState: doc.bookmarkState,
                                  tokenStyleState: doc.editorState.tokenStyleState)
        guard let command = commandRegistry.command(for: identifier) else { return nil }
        if let parameter, let makeAction = command.parameterizedExecute {
            let result = makeAction(parameter)(state.text, state.selection)
            let output = DocumentState(text: result.text,
                                       selection: result.selection,
                                       bookmarkState: state.bookmarkState,
                                       tokenStyleState: state.tokenStyleState)
            guard !doc.isReadOnly || !commandMutatesDocument(from: state, to: output) else {
                return nil
            }
            return (output, false)
        }
        if command.clipboardExecute != nil {
            let pasteboard = NSPasteboard.general
            let output = commandRegistry.execute(identifier,
                                                 on: state,
                                                 clipboard: pasteboard.string(forType: .string))
            guard let output else { return nil }
            // Read-only documents must not reach the pasteboard write for a
            // command whose content change the apply path would reject. Cut
            // Lines is the case that matters: writing the payload first would
            // empty the clipboard even though the buffer stays untouched. A
            // bookmark-only difference counts here too, because Cut removes the
            // bookmarks even when the removed line text is empty.
            let mutatesContent = commandMutatesDocument(from: state, to: output.state)
                || output.state.bookmarkState != state.bookmarkState
            guard !doc.isReadOnly || !mutatesContent else {
                return nil
            }
            if let payload = output.clipboard {
                pasteboard.clearContents()
                pasteboard.setString(payload, forType: .string)
            }
            return (output.state, output.clipboard != nil)
        }
        guard let result = commandRegistry.execute(identifier, on: state) else { return nil }
        guard !doc.isReadOnly || !commandMutatesDocument(from: state, to: result) else {
            return nil
        }
        return (result, false)
    }

    /// Whether a resolved command result would change document content or its
    /// token styles. Selection-only results are read-safe, so Copy, Select All
    /// and the styled-jump commands keep working on a locked document.
    private func commandMutatesDocument(from current: DocumentState,
                                        to result: DocumentState) -> Bool {
        result.text != current.text || result.tokenStyleState != current.tokenStyleState
    }

    /// Applies a command/replay result to the document as one undoable edit.
    ///
    /// Shared by ``performCommand(identifier:parameter:)`` and macro playback so
    /// a replayed macro lands on the same per-document undo stack as a single
    /// command: one undo restores the pre-command text, selection and bookmarks.
    @discardableResult
    private func applyCommandResult(_ result: DocumentState,
                                    to doc: DocumentModel,
                                    editor: EditorContainer) -> Bool {
        let original = doc.text
        let originalTokenStyles = doc.editorState.tokenStyleState
        var didChange = false

        if result.text != original {
            // Apply the smallest replacement so bookmark remapping sees a
            // meaningful edit instead of a whole-buffer rewrite, and the whole
            // command stays a single undo step. On a read-only document the
            // model rejects both calls; report no change rather than a
            // rejected edit.
            if !doc.isReadOnly {
                if let change = MultiCaretEditing.change(from: original, to: result.text) {
                    doc.replaceCharacters(in: change.range, with: change.replacement)
                }
                // Defensive fallback: the diff must reproduce the command's text.
                if doc.text != result.text {
                    doc.replaceAllText(with: result.text)
                }
            }
            didChange = !doc.isReadOnly
        }

        if result.bookmarkState != doc.bookmarkState {
            doc.bookmarkState = result.bookmarkState
            editor.applyBookmarkState(result.bookmarkState)
            didChange = true
        }

        // Token styles live in the document's editor state. When the command
        // changed them (the style/clear commands), adopt the result. When the
        // command left them untouched but its text edit moved ranges, the
        // storage observer has already remapped the document's state, so the
        // stale pre-edit value must not be written back. Macro replay can hand
        // this path a style-only change the live command gate never saw, so a
        // locked document skips the write here too.
        if result.tokenStyleState != originalTokenStyles, !doc.isReadOnly {
            doc.editorState.tokenStyleState = result.tokenStyleState
            editor.textView.applyTokenStyles(result.tokenStyleState,
                                             theme: theme(for: editor))
            didChange = true
        }

        let textLength = (doc.text as NSString).length
        let location = min(max(0, result.selection.location), textLength)
        let length = min(max(0, result.selection.length), textLength - location)
        let restored = NSRange(location: location, length: length)
        if editor.textView.selectedRange != restored {
            editor.textView.setSelectedRange(restored)
            editor.textView.scrollRangeToVisible(restored)
            didChange = true
        }

        guard didChange else { return false }

        // The model already posted its own text-change notice. Republish the
        // document-modified notice as the existing save/close paths do so tab
        // dirty dots and the status bar update even when the command was the
        // only mutation in this run loop turn.
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        return true
    }

    /// First-responder menu entry point. The menu item carries the registry
    /// identifier in `representedObject`, keeping the action selector stable
    /// while the registry grows.
    @objc func performCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }

    /// First-responder entry point for Edit > Comment/Uncomment.
    ///
    /// The block command's delimiter pair belongs to the focused document's
    /// language, not to the menu: the same Comment/Uncomment menu serves every
    /// tab, so resolving the pair when the menu is built would bake in whichever
    /// language happened to be focused then. This reads it at action time and
    /// hands it to the registry as the macro-style parameter. A language with
    /// no complete pair resolves to `nil`, leaving the command a no-op — the
    /// no-fallback contract; validation disables the item for that language.
    @objc func performCommentCommand(_ sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier,
                       parameter: CommentPrefixResolver.blockCommentParameter(
                           for: tabStore.selectedDocument))
    }

    /// First-responder entry point for the bookmark group of the Text menu.
    ///
    /// It shares ``performCommand(identifier:)`` with the line-editing items so
    /// both groups run through the same ``DocumentState`` path; the separate
    /// selector only keeps the menu groups distinguishable for validation and
    /// for callers that iterate the line-editing items.
    @objc func performBookmarkCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }

    /// First-responder entry point for the Search > token style items.
    ///
    /// They share ``performCommand(identifier:)`` with every other registry
    /// command; the separate selector only groups them for menu validation.
    @objc func performTokenStyleCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }

    /// First-responder entry point for the Search > Multi-select items.
    ///
    /// Mirrors the token-style group: the menu item carries a registry
    /// identifier in `representedObject`, so one selector covers every command
    /// and validation runs through ``canPerformCommand(identifier:)``.
    @objc func performMultiSelectCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }

    /// First-responder entry points for the Search > Begin/End Select items.
    ///
    /// The items are nil-targeted and take their titles from the registry, but
    /// use one action per toggle instead of a String `representedObject` so the
    /// P17g-1 menu-shape test keeps pinning its own group. Both route through
    /// ``performCommand(identifier:)`` and validate with the same rule.
    @objc func beginEndSelect(_ sender: Any?) {
        performCommand(identifier: "begin-end-select")
    }

    @objc func beginEndSelectColumn(_ sender: Any?) {
        performCommand(identifier: "begin-end-select-column")
    }

    // MARK: - Macros

    /// Macro menu toggle: starts a fresh recording, or stops the current one.
    @objc func toggleMacroRecording(_ sender: Any?) {
        if macroRecorder.isRecording {
            stopMacroRecording()
        } else {
            startMacroRecording()
        }
    }

    /// Begins recording. Commands run through ``performCommand`` from now on
    /// become the macro's steps; a previous recording is discarded (the same
    /// Notepad++ behaviour of starting over).
    func startMacroRecording(name: String = "Macro") {
        macroRecorder.startRecording(name: name)
        flashStatus("Recording macro…")
    }

    /// Stops recording and makes the result the current "last macro".
    func stopMacroRecording() {
        guard macroRecorder.isRecording else { return }
        macroRecorder.stopRecording()
        lastMacro = macroRecorder
        flashStatus(macroRecorder.isEmpty
                    ? "Macro recorded with no steps"
                    : "Macro recorded: \(macroRecorder.stepCount) step\(macroRecorder.stepCount == 1 ? "" : "s")")
    }

    /// Macro > Stop Recording. Separate selector so the menu item can be
    /// validated against the live recording state.
    @objc func stopRecordingMacro(_ sender: Any?) {
        stopMacroRecording()
    }

    /// Macro > Play Last Macro.
    @objc func playLastMacro(_ sender: Any?) {
        guard let macro = lastMacro else { return }
        playMacro(macro)
    }

    /// Macro > Play Macro > <saved name>. The saved name rides in
    /// `representedObject`, so one action covers every saved macro.
    @objc func playSavedMacro(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let macro = MacroStore.macro(named: name) else { return }
        playMacro(macro)
    }

    /// Macro > Save Recording As…: names the current recording and persists it.
    @objc func saveRecordingAs(_ sender: Any?) {
        guard !macroRecorder.isEmpty else { return }
        guard let name = promptForMacroName() else { return }
        do {
            try saveRecording(named: name)
        } catch {
            showError("Failed to save macro: \(error.localizedDescription)")
        }
    }

    /// Persists the current recording under `name`, replacing any saved macro
    /// with that name. Returns the saved macro, or nil when there is nothing to
    /// save. Exposed separately from the prompt so tests can save headlessly.
    @discardableResult
    func saveRecording(named name: String) throws -> MacroModel? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !macroRecorder.isEmpty else { return nil }

        var macro = macroRecorder
        macro.name = trimmed
        try MacroStore.set(macro)
        macroRecorder.name = trimmed
        lastMacro = macro
        flashStatus("Saved macro “\(trimmed)”")
        return macro
    }

    /// Macro > Delete Macro > <saved name>.
    @objc func deleteMacro(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        do {
            try MacroStore.remove(named: name)
            flashStatus("Deleted macro “\(name)”")
        } catch {
            showError("Failed to delete macro: \(error.localizedDescription)")
        }
    }

    /// Replays `macro` through the registry and applies the final document
    /// state as ONE undoable edit via the shared command apply path.
    ///
    /// Replay itself is pure (``MacroModel/replay(using:text:selection:bookmarkState:tokenStyleState:)``)
    /// and runs bookmark and token-style steps through their document-aware
    /// registry actions, so a recorded bookmark macro mutates the real bookmark
    /// and style state just like the live menu path. Text steps are coalesced
    /// into the same single edit. Skipped steps are reported in a transient
    /// status flash and do not stop the remaining steps, matching the Kit
    /// model's contract. View-only steps (`fold-all`, `unfold-all`,
    /// `toggle-word-wrap`) are recorded like any other command but have no
    /// document effect, so replay reports them as no-change skips; restoring
    /// view state is outside the document replay contract.
    @discardableResult
    func playMacro(_ macro: MacroModel) -> Bool {
        guard !macro.isEmpty,
              let editor = editorContainer,
              let doc = tabStore.selectedDocument else { return false }

        let replay = macro.replay(using: commandRegistry,
                                  text: doc.text,
                                  selection: editor.textView.selectedRange,
                                  bookmarkState: doc.bookmarkState,
                                  tokenStyleState: doc.editorState.tokenStyleState)
        lastMacro = macro

        let result = DocumentState(text: replay.text,
                                   selection: replay.selection,
                                   bookmarkState: replay.bookmarkState,
                                   tokenStyleState: replay.tokenStyleState)
        let applied = applyCommandResult(result, to: doc, editor: editor)

        if replay.skippedCount > 0 {
            let total = replay.stepResults.count
            flashStatus("Macro “\(macro.name)”: \(replay.skippedCount) of \(total) step\(total == 1 ? "" : "s") skipped")
        } else if applied {
            flashStatus("Played macro “\(macro.name)”")
        }
        return applied
    }

    // MARK: - Macro > Run a Macro Multiple Times… (M22a)

    /// Macro > Run a Macro Multiple Times…. Nil-targeted; the dialog parses
    /// its count and "Run until end of file" choice and calls the core.
    @objc func showRunMacroMultipleTimesDialog(_ sender: Any?) {
        MacroRepeatWindowController.showRunMacroMultipleTimes(for: self)
    }

    /// A last macro needs steps and an open document to replay against.
    func canRunMacroMultipleTimes() -> Bool {
        tabStore.selectedDocument != nil && !(lastMacro?.isEmpty ?? true)
    }

    /// Upper bound on until-EOF passes, so a macro that changes the document on
    /// every pass cannot loop forever.
    static let macroRepeatEOFCap = 1000

    /// Number of macro replays the most recent `runMacroMultipleTimes(count:untilEOF:)`
    /// performed; a test seam for pinning the cap behaviour.
    var lastMacroRepeatPasses = 0

    /// Macro > Run a Macro Multiple Times…: replays the last recorded macro
    /// (the same replay path as Play Last Macro) `count` times, or until a
    /// replay pass produces no document change when `untilEOF` is set. The
    /// until-EOF loop is capped at ``macroRepeatEOFCap`` passes; hitting the
    /// cap flashes a status message.
    func runMacroMultipleTimes(count: Int, untilEOF: Bool) {
        guard let macro = lastMacro,
              !macro.isEmpty,
              editorContainer != nil,
              tabStore.selectedDocument != nil else { return }

        var passes = 0
        if untilEOF {
            while passes < Self.macroRepeatEOFCap {
                let textBefore = tabStore.selectedDocument?.text
                _ = playMacro(macro)
                passes += 1
                if tabStore.selectedDocument?.text == textBefore { break }
            }
            if passes >= Self.macroRepeatEOFCap {
                flashStatus("Macro “\(macro.name)”: reached the \(Self.macroRepeatEOFCap)-pass cap to end of file")
            }
        } else {
            for _ in 0..<max(0, count) {
                _ = playMacro(macro)
                passes += 1
            }
        }
        lastMacroRepeatPasses = passes
    }

    // MARK: - Macro menu validation

    /// Only a non-empty recording can be saved.
    func canSaveMacroRecording() -> Bool { !macroRecorder.isEmpty }

    /// A last macro needs steps and an open document to replay against.
    func canPlayLastMacro() -> Bool {
        tabStore.selectedDocument != nil && !(lastMacro?.isEmpty ?? true)
    }

    /// A saved macro can be played once it exists, has steps, and a document
    /// is open. Reads the store, so the menu reflects macros.json exactly.
    func canPlaySavedMacro(named name: String) -> Bool {
        guard tabStore.selectedDocument != nil,
              let macro = MacroStore.macro(named: name) else { return false }
        return !macro.isEmpty
    }

    /// Saved macros can be deleted even when they are empty.
    func canDeleteMacro(named name: String) -> Bool {
        MacroStore.macro(named: name) != nil
    }

    /// Runs the save prompt. Cancelling or entering a blank name returns nil so
    /// the caller can leave the recording untouched.
    private func promptForMacroName() -> String? {
        let alert = NSAlert()
        alert.messageText = "Save Macro"
        alert.informativeText = "Name this macro so it appears in the Macro menu."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = macroRecorder.name
        alert.accessoryView = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// Transient one-line status message in the window subtitle.
    ///
    /// Reports macro progress and per-step skips on the window subtitle for three
    /// seconds; a later flash cancels the pending clear and replaces the text.
    func flashStatus(_ message: String) {
        guard let window = mainWindow ?? view.window else { return }
        statusFlashWorkItem?.cancel()
        window.subtitle = message
        let item = DispatchWorkItem { [weak window] in
            window?.subtitle = ""
        }
        statusFlashWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }

    // MARK: - Tools

    /// Hash algorithms offered by the Tools menu. The raw value is both the
    /// menu title and the `representedObject`, so one first-responder action
    /// covers every algorithm and the menu builder stays data-driven.
    enum HashAlgorithm: String, CaseIterable {
        case md5 = "MD5"
        case sha1 = "SHA-1"
        case sha256 = "SHA-256"

        var title: String { rawValue }

        /// Registry command implementing this algorithm.
        var commandIdentifier: String {
            switch self {
            case .md5: return "hash-md5"
            case .sha1: return "hash-sha1"
            case .sha256: return "hash-sha256"
            }
        }

        /// Lowercase hexadecimal digest of the UTF-8 text, as HashKit returns.
        func digest(of text: String) -> String {
            switch self {
            case .md5: return HashKit.md5(text)
            case .sha1: return HashKit.sha1(text)
            case .sha256: return HashKit.sha256(text)
            }
        }
    }

    /// Date/time formats offered by Tools > Insert Date/Time. The short styles
    /// follow the locale (via DateTimeInsert); the full entry inserts a
    /// sortable, unambiguous date followed by the time of day.
    enum DateTimeStyle: String, CaseIterable {
        case shortDate = "Short Date"
        case shortTime = "Short Time"
        case fullDateTime = "Full Date+Time"

        var title: String { rawValue }

        /// Registry command implementing this style.
        var commandIdentifier: String {
            switch self {
            case .shortDate: return "insert-date"
            case .shortTime: return "insert-time"
            case .fullDateTime: return "insert-datetime"
            }
        }

        func string(from date: Date) -> String {
            switch self {
            case .shortDate: return DateTimeInsert.shortDate(date)
            case .shortTime: return DateTimeInsert.shortTime(date)
            case .fullDateTime:
                return DateTimeInsert.formatted(date, pattern: "yyyy-MM-dd HH:mm:ss")
            }
        }
    }

    /// Tools > MD5 / SHA-1 / SHA-256.
    ///
    /// The digest is computed by the registry (`hash-*` group); this action only
    /// maps the menu's legacy raw value to that identifier. The registry path
    /// digests the selection when there is one and the whole buffer otherwise,
    /// then inserts the digest at the caret as one undoable edit.
    @objc func insertHashDigest(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let algorithm = HashAlgorithm(rawValue: rawValue) else { return }
        performCommand(identifier: algorithm.commandIdentifier)
    }

    /// Tools > Insert Date/Time. The registry formats the timestamp when the
    /// command executes, so replay inserts a fresh value.
    @objc func insertDateTime(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let style = DateTimeStyle(rawValue: rawValue) else { return }
        performCommand(identifier: style.commandIdentifier)
    }

    /// Both Tools groups need an open document; validation funnels through
    /// this so a newly added item cannot forget the no-document guard.
    func canInsertToolOutput() -> Bool {
        tabStore.selectedDocument != nil
    }

    // MARK: - Line operations

    /// Bulk line operations now live in `CommandRegistry` as the
    /// `lineOpCommands` group, so they record/replay and can take keybinding
    /// overrides. These wrappers keep the existing controller API for callers
    /// and tests while routing through the same capture point.
    func sortLinesAscending() { performCommand(identifier: "sort-lines-ascending") }
    func sortLinesDescending() { performCommand(identifier: "sort-lines-descending") }
    func removeDuplicateLines() { performCommand(identifier: "remove-duplicate-lines") }
    func removeBlankLines() { performCommand(identifier: "remove-blank-lines") }
    
    func setLanguage(named name: String) {
        if let doc = tabStore.selectedDocument {
            doc.setLanguage(name)
            // Force one full reset so colours from the previous language do not
            // linger outside the viewport.
            docThemeNames.removeValue(forKey: doc.id)
        }
        updateEditor(forceRebind: true)
    }

    func setLanguage(_ lang: Language) {
        setLanguage(named: lang.rawValue)
    }
    
    // MARK: - Session

    /// Set when an edit notice arrived and a debounced snapshot build is
    /// pending. The work item reads it on the trailing edge.
    private var pendingSessionSnapshot = false
    private var pendingSessionSnapshotWorkItem: DispatchWorkItem?

    func saveSession() {
        // The editors and every document share their buffers, so untitled
        // (never-saved-to-disk) edits are already in the tab stores. Capture
        // each visible tab's caret/scroll/wrap/zoom first: tab switches
        // capture on unbind, but the tab on screen may have moved since.
        captureSessionState()
        // An explicit save writes immediately and supersedes any scheduled
        // build; a later trailing-edge snapshot must not overwrite it.
        cancelPendingSessionSnapshot()
        try? SessionStore.save(sessionSnapshot())
    }

    /// Captures the live caret/scroll/wrap/zoom of every visible tab. The quit
    /// path and a closing window both use it so the persisted session matches
    /// what is on screen. Cheap: one state copy per pane.
    func captureSessionState() {
        for pane in allPanes {
            pane.editor.captureEditorState()
        }
    }

    /// Debounces both halves of the session save: the snapshot construction
    /// (serializing every document, O(document) each) and the write. Edit
    /// notices arrive per keystroke, so building a snapshot in the notice would
    /// pay that cost on every keystroke even though `SessionStore` coalesces
    /// the write. The trailing edge builds once and hands the finished
    /// snapshot to the store, which then writes without a second interval.
    private func scheduleSessionSave() {
        guard !HexpadAppDelegate.launchOptions.noSession else {
            cancelPendingSessionSnapshot()
            SessionStore.cancelScheduledSave()
            return
        }
        // A second window writing its own tabs would replace the primary
        // window's session. The app delegate merges every window instead.
        guard !isAdditionalWindow else { return }
        // Surface the pending write immediately; the O(document) snapshot
        // build waits for the trailing edge below.
        SessionStore.markPending()
        pendingSessionSnapshot = true
        pendingSessionSnapshotWorkItem?.cancel()

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSessionSnapshotWorkItem = nil
            guard self.pendingSessionSnapshot else { return }
            self.pendingSessionSnapshot = false
            SessionStore.scheduleSave(self.sessionSnapshot(), after: 0)
        }
        pendingSessionSnapshotWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + SessionStore.debounceInterval,
                                      execute: item)
    }

    /// Drops a pending debounced snapshot build. Explicit save paths build and
    /// write their own snapshot, and a stale trailing-edge build would then
    /// overwrite it.
    func cancelPendingSessionSnapshot() {
        pendingSessionSnapshot = false
        pendingSessionSnapshotWorkItem?.cancel()
        pendingSessionSnapshotWorkItem = nil
    }

    /// One snapshot for the session schema.
    ///
    /// Serialized here, on the main thread, so `SessionStore`'s write queue only
    /// ever sees finished dictionaries and never reads a live `NSTextStorage`.
    /// `toSessionData` captures cheaply: a clean tab references its existing
    /// immutable baseline (no whole-buffer copy), a lazily restored tab reuses
    /// its pending session text (no materialization), and only a dirty tab pays
    /// the one String copy that correctness requires. JSON serialization still
    /// happens on the store's queue.
    ///
    /// The primary group's tabs and selection map to `tabs`/`selectedIndex` so
    /// older builds can still restore the primary workspace. The secondary
    /// group is stored separately and only when a split is open.
    func sessionSnapshot() -> SessionStore.Snapshot {
        let primaryTabs = primaryPane.tabStore.documents.map { $0.toSessionData() }
        guard let secondaryPane else {
            return SessionStore.Snapshot(tabs: primaryTabs,
                                         selectedIndex: primaryPane.tabStore.selectedIndex)
        }
        let secondaryTabs = secondaryPane.tabStore.documents.map { $0.toSessionData() }
        guard !secondaryTabs.isEmpty else {
            return SessionStore.Snapshot(tabs: primaryTabs,
                                         selectedIndex: primaryPane.tabStore.selectedIndex)
        }
        return SessionStore.Snapshot(tabs: primaryTabs,
                                     selectedIndex: primaryPane.tabStore.selectedIndex,
                                     secondaryTabs: secondaryTabs,
                                     secondarySelectedIndex: secondaryPane.tabStore.selectedIndex)
    }

    // MARK: - Explicit Session Files (P16d-2)

    /// File > Save Session…. The save panel is the only untested seam; the
    /// URL-driven core `saveSessionFile(to:)` is what tests drive. The `.session`
    /// extension follows Notepad++; the bytes are the same JSON Snapshot the
    /// auto-save workspace file uses.
    func saveSessionAs() {
        let panel = NSSavePanel()
        panel.title = "Save Session"
        panel.nameFieldStringValue = "Untitled.session"
        panel.allowedFileTypes = ["session"]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveSessionFile(to: url)
    }

    /// Writes the window's tabs (primary and any secondary split group) to
    /// `url` through the shared Snapshot encoder, so an explicit session file
    /// is byte-compatible with the workspace file. No dirty flags, paths or
    /// recents are touched.
    func saveSessionFile(to url: URL) {
        do {
            try SessionStore.saveSnapshot(sessionSnapshot(), to: url)
        } catch {
            showError("Failed to save session: \(error.localizedDescription)")
        }
    }

    /// File > Load Session…. The open panel is the only untested seam; the
    /// URL-driven core `loadSession(from:)` is what tests drive.
    func loadSession() {
        let panel = NSOpenPanel()
        panel.title = "Load Session"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedFileTypes = ["session"]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadSession(from: url)
    }

    /// The resolved answer to Load Session's dirty-tab save prompt. Passing the
    /// already-resolved choice into `loadSessionFile(from:resolution:)` keeps
    /// the NSAlert as the only untested seam, the same pattern as
    /// `TrashPromptResolution`.
    enum SessionLoadResolution {
        case save
        case discard
        case cancel
    }

    /// Replaces the focused group's workspace with the session's tabs, the same
    /// semantic as session restore at startup (not an additive import).
    func loadSession(from url: URL) {
        loadSessionFile(from: url)
    }

    /// Interactive entry point. Decodes the file FIRST so a bad session still
    /// reports its error without ever asking about unsaved tabs, then prompts
    /// once and applies the already-parsed snapshot. Decoding once keeps the
    /// full session JSON from being parsed twice for a single load.
    func loadSessionFile(from url: URL) {
        do {
            let snapshot = try SessionStore.loadSnapshot(from: url)
            applySessionSnapshot(snapshot, resolution: promptForSessionLoad())
        } catch {
            showError("Failed to load session: \(error.localizedDescription)")
        }
    }

    /// Dialog-free core behind `loadSessionFile(from:)`. Headless tests drive
    /// this with a URL and an already-resolved `.save` / `.discard` / `.cancel`
    /// choice. Returns false when the load was abandoned: Cancel, a failed
    /// save, or an unreadable file all leave the workspace untouched.
    @discardableResult
    func loadSessionFile(from url: URL, resolution: SessionLoadResolution) -> Bool {
        do {
            return applySessionSnapshot(try SessionStore.loadSnapshot(from: url),
                                        resolution: resolution)
        } catch {
            showError("Failed to load session: \(error.localizedDescription)")
            return false
        }
    }

    /// One Save / Don't Save / Cancel prompt for every dirty tab the load will
    /// replace, using the Close Tab alert's wording and button order. A clean
    /// workspace needs no question and resolves to `.discard`.
    private func promptForSessionLoad() -> SessionLoadResolution {
        let dirty = tabStore.documents.filter { $0.unsavedChanges }
        guard !dirty.isEmpty else { return .discard }

        let alert = NSAlert()
        if dirty.count == 1 {
            alert.messageText = "Save changes to \(dirty[0].name)?"
            alert.informativeText = "Loading a session will replace this document's buffer."
        } else {
            alert.messageText = "Save changes to \(dirty.count) documents?"
            alert.informativeText = "Loading a session will replace these documents' buffers."
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }

    /// Writes every dirty tab ahead of a load. File-backed documents save in
    /// place; untitled ones get the usual Save As panel. Returns false when a
    /// write fails or an untitled panel is cancelled, so the load aborts with
    /// the workspace untouched.
    private func saveDirtyDocumentsForSessionLoad() -> Bool {
        for doc in tabStore.documents where doc.unsavedChanges {
            if doc.filePath != nil {
                guard saveDocument(doc) else { return false }
            } else {
                let panel = NSSavePanel()
                panel.title = "Save As"
                panel.nameFieldStringValue = doc.name
                guard panel.runModal() == .OK, let url = panel.url else { return false }
                guard saveDocument(doc, to: url) else { return false }
            }
        }
        return true
    }

    /// Applies the replacement itself: closes the current tabs and inserts the
    /// restored ones, then restores the saved selection clamped to the
    /// reconstructed tab count. Cancel leaves the store untouched; Save runs
    /// the dirty-save sweep first and aborts if any write did not land.
    @discardableResult
    func applySessionSnapshot(_ snapshot: SessionStore.Snapshot,
                              resolution: SessionLoadResolution) -> Bool {
        switch resolution {
        case .cancel:
            return false
        case .save:
            guard saveDirtyDocumentsForSessionLoad() else { return false }
        case .discard:
            break
        }

        let restored = TabStore.fromSessionData(snapshot.tabs)
        // Capture the outgoing tabs before replacing them: this load is a
        // replace, so every discarded document must release the caches its
        // close path would release.
        let outgoing = allPanes.flatMap { $0.tabStore.documents }
        tabStore.documents = restored.documents
        tabStore.selectedIndex = min(max(0, snapshot.selectedIndex),
                                     max(0, restored.documents.count - 1))
        refreshTabBar()
        // Force a rebind: restored documents are new objects even when a
        // session happens to carry the same ids as the outgoing tabs.
        updateEditor(forceRebind: true)
        // Release the per-document state closeTabAtIndex releases. A document
        // that is also open in the other group keeps its caches; everything
        // else drops its fold/bookmark/hide maps, theme tag and watcher
        // baseline here, so repeated loads cannot accumulate them and a stale
        // watcher baseline is gone before the next document consults it.
        for doc in outgoing {
            guard !allPanes.contains(where: { $0.tabStore.documents.contains { $0 === doc } })
            else { continue }
            allPanes.forEach { $0.editor.forgetDocumentState(for: doc.id) }
            docThemeNames.removeValue(forKey: doc.id)
            seenModDates.removeValue(forKey: doc.id)
        }
        outgoing.forEach { pruneIDKeyedCaches(for: $0) }
        return true
    }
    
    // MARK: - Error
    
    /// Drops the controller's strong reference to its window so a closed
    /// additional window can deallocate: the window retains this controller as
    /// its content view controller, so keeping `mainWindow` strong would leave
    /// the pair in a cycle after the app delegate forgets the controller.
    func releaseWindowReference() {
        mainWindow = nil
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.runModal()
    }
    
    // MARK: - Gutter Click

    /// Places the caret at a character index resolved by the gutter's layout
    /// geometry — no pixel ÷ magic-number line math.
    ///
    /// Clicking a line number selects that entire logical line (content plus
    /// its line terminator, so the selection ends where the next line begins).
    /// Dragging from the gutter extends the selection across the lines it
    /// crossed, covering every full line in between. Line boundaries come from
    /// the container's cached `LineIndex`, whose conventions match the
    /// unit-tested `GutterGeometry` source of truth.
    private func selectCharacter(_ charIndex: Int, anchorCharIndex: Int? = nil) {
        guard let editor = editorContainer else { return }
        // The container caches one LineIndex per document revision, so a drag
        // event converts offsets to lines in O(log lines) instead of scanning
        // the whole buffer for the anchor, the target, and both line starts.
        let index = editor.lineIndex
        let textLength = index?.textLength ?? (editor.textView.string as NSString).length
        let clamped = min(max(0, charIndex), textLength)

        // A press on line L selects line L; dragging to line M widens the
        // selection to cover every full line from the earlier to the later one.
        let anchor = anchorCharIndex.map { min(max(0, $0), textLength) }
        // Only the fallback (no storage) path reads the buffer.
        let fallbackText = index == nil ? editor.textView.string : ""
        func line(of offset: Int) -> Int {
            if let index { return index.line(of: offset) }
            return GutterGeometry.logicalLine(of: offset, in: fallbackText)
        }
        func firstCharIndex(of line: Int) -> Int {
            if let index { return index.firstCharIndex(of: line) }
            return GutterGeometry.firstCharIndex(of: line, in: fallbackText)
        }
        let anchorLine = anchor.map { line(of: $0) }
        let targetLine = line(of: clamped)
        let firstLine: Int
        let lastLine: Int
        if let anchorLine, anchorLine != targetLine {
            firstLine = min(anchorLine, targetLine)
            lastLine = max(anchorLine, targetLine)
        } else {
            firstLine = targetLine
            lastLine = targetLine
        }

        // Full logical lines: start of the first line through the start of the
        // line after the last one, which lands just past the final newline.
        let selectionStart = firstCharIndex(of: firstLine)
        let nextLineStart = firstCharIndex(of: lastLine + 1)
        let selectionEnd = min(nextLineStart, textLength)
        let selRange = NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart))

        editor.textView.setSelectedRange(selRange)
        editor.textView.scrollRangeToVisible(selRange)
    }
}

// MARK: - NSMenuItemValidation

extension MainWindowController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(MainWindowController.performCommand(withIdentifier:))
            || menuItem.action == #selector(MainWindowController.performCommentCommand(_:))
            || menuItem.action == #selector(MainWindowController.performBookmarkCommand(withIdentifier:))
            || menuItem.action == #selector(MainWindowController.performTokenStyleCommand(withIdentifier:))
            || menuItem.action == #selector(MainWindowController.performMultiSelectCommand(withIdentifier:)) {
            guard let identifier = menuItem.representedObject as? String else { return false }
            return canPerformCommand(identifier: identifier)
        }
        if menuItem.action == #selector(MainWindowController.beginEndSelect(_:)) {
            return canPerformBeginEndSelectCommand("begin-end-select")
        }
        if menuItem.action == #selector(MainWindowController.beginEndSelectColumn(_:)) {
            return canPerformBeginEndSelectCommand("begin-end-select-column")
        }
        if menuItem.action == #selector(MainWindowController.showColumnEditor(_:)) {
            return canShowColumnEditor()
        }
        if menuItem.action == #selector(MainWindowController.selectNextTab(_:))
            || menuItem.action == #selector(MainWindowController.selectPreviousTab(_:)) {
            return tabStore.count > 1
        }
        if menuItem.action == #selector(MainWindowController.selectTabByNumber(_:)) {
            return menuItem.tag >= 1 && menuItem.tag <= tabStore.count
        }
        if menuItem.action == #selector(MainWindowController.selectNthTabFromMenu(_:)) {
            // View > Tab > Nth Tab: the tag is the 1-based tab number.
            return menuItem.tag >= 1 && menuItem.tag <= tabStore.count
        }
        if menuItem.action == #selector(MainWindowController.selectFirstTab(_:))
            || menuItem.action == #selector(MainWindowController.selectLastTab(_:)) {
            // Jumping to an edge needs a second tab.
            return tabStore.count > 1
        }
        if menuItem.action == #selector(MainWindowController.moveTabToStart(_:))
            || menuItem.action == #selector(MainWindowController.moveTabToEnd(_:)) {
            // Reordering needs a second tab, and Settings > Tab Bar > Lock tab
            // bar disables move commands just as it disables drag reorder.
            // The move items otherwise stay enabled even when the tab is
            // already there, because validation is about applicability, not
            // about a visible effect.
            return tabStore.count > 1 && !preferences.lockTabBar
        }
        if menuItem.action == #selector(MainWindowController.sortDocumentsBy(_:)) {
            // Sorting needs at least two tabs to be meaningful.
            return tabStore.count > 1
        }
        if menuItem.action == #selector(MainWindowController.nextSearchResult(_:))
            || menuItem.action == #selector(MainWindowController.previousSearchResult(_:)) {
            return searchResultsController?.window?.isVisible == true
        }
        if menuItem.action == #selector(MainWindowController.goToMatchingBrace(_:))
            || menuItem.action == #selector(MainWindowController.selectAllInBetweenBraces(_:)) {
            // A focused, non-empty buffer is required; the action itself still
            // no-ops safely when the language has no brackets or no match.
            return editorContainer != nil && (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
        }
        if menuItem.action == #selector(MainWindowController.encodeIn(_:)) {
            guard let encoding = menuItem.representedObject as? String else { return false }
            menuItem.state = (tabStore.selectedDocument?.encoding == encoding) ? .on : .off
            return canEncodeIn(encoding)
        }
        if menuItem.action == #selector(MainWindowController.convertToEncoding(_:)) {
            guard let encoding = menuItem.representedObject as? String else { return false }
            menuItem.state = (tabStore.selectedDocument?.saveEncoding == encoding) ? .on : .off
            return canConvertTo(encoding)
        }
        if menuItem.action == #selector(MainWindowController.insertHashDigest(_:))
            || menuItem.action == #selector(MainWindowController.insertDateTime(_:)) {
            return canInsertToolOutput()
        }
        if menuItem.action == #selector(MainWindowController.toggleMacroRecording(_:)) {
            // A checkmark mirrors the recording state; the item stays enabled so
            // the same entry can stop the recording it started.
            menuItem.state = isRecordingMacro ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.stopRecordingMacro(_:)) {
            return isRecordingMacro
        }
        if menuItem.action == #selector(MainWindowController.playLastMacro(_:)) {
            return canPlayLastMacro()
        }
        if menuItem.action == #selector(MainWindowController.showRunMacroMultipleTimesDialog(_:)) {
            return canRunMacroMultipleTimes()
        }
        if menuItem.action == #selector(MainWindowController.playSavedMacro(_:)) {
            guard let name = menuItem.representedObject as? String else { return false }
            return canPlaySavedMacro(named: name)
        }
        if menuItem.action == #selector(MainWindowController.saveRecordingAs(_:)) {
            return canSaveMacroRecording()
        }
        if menuItem.action == #selector(MainWindowController.deleteMacro(_:)) {
            guard let name = menuItem.representedObject as? String else { return false }
            return canDeleteMacro(named: name)
        }
        if menuItem.action == #selector(MainWindowController.toggleFunctionList(_:)) {
            menuItem.state = isFunctionListSidebarVisible ? .on : .off
            return canShowFunctionList()
        }
        if menuItem.action == #selector(MainWindowController.toggleFloatingFunctionList(_:)) {
            menuItem.state = isFloatingFunctionListVisible ? .on : .off
            return canShowFunctionList()
        }
        if menuItem.action == #selector(MainWindowController.toggleDocumentList(_:)) {
            menuItem.state = isDocumentListVisible ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleWorkspacePanel(_:)) {
            // Checkmarked while the workspace panel is open, like Document Map.
            menuItem.state = isWorkspacePanelVisible() ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.showRunCommandDialog(_:)) {
            return canRunCommand()
        }
        if menuItem.action == #selector(MainWindowController.foldAll(_:)) {
            return canFoldAll()
        }
        if menuItem.action == #selector(MainWindowController.unfoldAll(_:)) {
            return canUnfoldAll()
        }
        if menuItem.action == #selector(MainWindowController.foldCurrentLevel(_:)) {
            return canFoldCurrentLevel()
        }
        if menuItem.action == #selector(MainWindowController.unfoldCurrentLevel(_:)) {
            return canUnfoldCurrentLevel()
        }
        if menuItem.action == #selector(MainWindowController.foldLevel(_:)) {
            return canFoldLevel(menuItem.tag)
        }
        if menuItem.action == #selector(MainWindowController.unfoldLevel(_:)) {
            return canUnfoldLevel(menuItem.tag)
        }
        if menuItem.action == #selector(MainWindowController.hideLines(_:)) {
            return canHideLines()
        }
        if menuItem.action == #selector(MainWindowController.unhideLines(_:)) {
            return canUnhideLines()
        }
        if menuItem.action == #selector(MainWindowController.applyTabColor(_:)) {
            // The tag is the 1-based colour index; a checkmark marks the
            // selected document's current colour.
            guard menuItem.tag >= 1, menuItem.tag <= TabColorPalette.colorCount else {
                return false
            }
            menuItem.state = tabStore.selectedDocument?.tabColorIndex == menuItem.tag ? .on : .off
            return canApplyTabColor()
        }
        if menuItem.action == #selector(MainWindowController.removeTabColor(_:)) {
            return canRemoveTabColor()
        }
        if menuItem.action == #selector(MainWindowController.findAllInCurrentDocument(_:)) {
            return canFindAllInCurrentDocument()
        }
        if menuItem.action == #selector(MainWindowController.findAllInAllOpenedDocuments(_:)) {
            return canFindAllInAllOpenedDocuments()
        }
        if menuItem.action == #selector(MainWindowController.toggleIncrementalSearch(_:)) {
            // Needs a focused buffer to search; stays enabled while open so the
            // same item can close it.
            return tabStore.selectedDocument != nil
        }
        if menuItem.action == #selector(MainWindowController.toggleAlwaysOnTop(_:)) {
            menuItem.state = isAlwaysOnTop ? .on : .off
            return windowForModes != nil
        }
        if menuItem.action == #selector(MainWindowController.togglePostIt(_:)) {
            menuItem.state = chromeMode == .postIt ? .on : .off
            return windowForModes != nil
        }
        if menuItem.action == #selector(MainWindowController.toggleDistractionFreeMode(_:)) {
            menuItem.state = chromeMode == .distractionFree ? .on : .off
            return windowForModes != nil
        }
        if menuItem.action == #selector(MainWindowController.toggleSplitView(_:)) {
            menuItem.state = isSplitViewOpen ? .on : .off
            // Open/closed is a window capability, not a document command; keep
            // it enabled while open even if both groups happen to be empty so
            // the user can always close the split.
            return view.window != nil && (isSplitViewOpen || primaryPane.tabStore.selectedDocument != nil)
        }
        if menuItem.action == #selector(MainWindowController.toggleSynchronizeScrolling(_:)) {
            menuItem.state = synchronizeScrolling ? .on : .off
            return canSynchronizeScrolling()
        }
        if menuItem.action == #selector(MainWindowController.toggleZoomSynchronize(_:)) {
            menuItem.state = synchronizeZoom ? .on : .off
            return canSynchronizeScrolling()
        }
        if menuItem.action == #selector(MainWindowController.toggleFileMonitoring(_:)) {
            // Tail mode is per document and only meaningful for a real file.
            menuItem.state = (tabStore.selectedDocument.map(isFileMonitoring) ?? false) ? .on : .off
            return tabStore.selectedDocument?.filePath != nil
        }
        if menuItem.action == #selector(MainWindowController.showSummary(_:)) {
            return tabStore.selectedDocument != nil
        }
        if menuItem.action == #selector(MainWindowController.moveToOtherView(_:)) {
            return canMoveToOtherView()
        }
        if menuItem.action == #selector(MainWindowController.showDocumentSwitcher(_:)) {
            return canShowDocumentSwitcher()
        }
        if menuItem.action == #selector(MainWindowController.reloadActiveDocument(_:)) {
            return tabStore.selectedDocument?.filePath != nil
        }
        if menuItem.action == #selector(MainWindowController.printDocument(_:))
            || menuItem.action == #selector(MainWindowController.printDocumentNow(_:)) {
            return canPrintDocument()
        }
        if menuItem.action == #selector(MainWindowController.revertToHistoryEntry(_:)) {
            // Reverting replaces the buffer, which a read-only tab rejects.
            return tabStore.selectedDocument?.isReadOnly != true
        }
        return true
    }
}

// MARK: - NSTextViewDelegate

extension MainWindowController: NSTextViewDelegate {
    func textViewDidChangeSelection(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              textView === editorContainer?.textView else { return }

        if wordCompletionPopupController?.isVisible == true {
            let range = wordCompletionPrefixRange
            let caret = textView.selectedRange
            let atEndOfPrefix = caret.length == 0
                && range.location != NSNotFound
                && caret.location == NSMaxRange(range)
            if !atEndOfPrefix {
                dismissWordCompletion()
            }
        }

        guard callTipPopupController?.isVisible == true || !callTipSignatures.isEmpty else { return }
        refreshCallTip()
    }

    func undoManager(for textView: NSTextView) -> UndoManager? {
        // Each group has its own bound document, so undo must resolve against
        // the text view that asked rather than whichever group is focused.
        if let pane = pane(containing: textView), let docUndo = pane.boundDocument?.undoManager {
            return docUndo
        }
        // Never fall back to textView.undoManager: NSTextView re-enters this
        // delegate method, so the fallback recurses until the stack overflows
        // (launch crash when menu validation asks before any pane binds the
        // view). The window's undo manager is the same object NSTextView would
        // resolve to, obtained without re-entrancy.
        return view.window?.undoManager
    }

    func textView(_ textView: NSTextView,
                  shouldChangeTextIn affectedCharRange: NSRange,
                  replacementString: String?) -> Bool {
        // Read-Only veto. AppKit routes typing, paste, drag-and-drop drops and
        // programmatic insertText through this one delegate callback, so
        // returning false stops the text-storage mutation for all of them.
        // Caret movement, selection and folding never call it, so those keep
        // working on a locked buffer. Resolve against the pane that owns the
        // text view, so a split view can lock one side independently.
        let boundDoc = pane(containing: textView)?.boundDocument ?? tabStore.selectedDocument
        if boundDoc?.isReadOnly == true { return false }

        // Auto-close: typing an opener at a collapsed caret inserts its pair as
        // one edit and leaves the caret between them. Overwrite mode must still
        // replace the character under the caret, and a marked (IME) composition
        // owns its own text. The same guards cover HTML/XML tag auto-close.
        if !isInsertingAutoClose,
           affectedCharRange.location != NSNotFound,
           affectedCharRange.length == 0,
           textView.selectedRange.length == 0,
           !textView.hasMarkedText(),
           let replacement = replacementString,
           let editor = pane(containing: textView)?.editor,
           editor.multiCaretState.count == 1,
           !editor.isOverwriteMode {
            let nsText = (textView.textStorage?.mutableString
                ?? (textView.string as NSString)) as NSString
            let location = max(0, min(affectedCharRange.location, nsText.length))
            let previous: String? = location > 0
                ? nsText.substring(with: NSRange(location: location - 1, length: 1))
                : nil
            let next: String? = location < nsText.length
                ? nsText.substring(with: NSRange(location: location, length: 1))
                : nil
            let customPairs = [preferences.customAutoClosePair1,
                               preferences.customAutoClosePair2,
                               preferences.customAutoClosePair3]

            // Skip over an existing auto-close closer instead of inserting a
            // duplicate (e.g. typing " before the final " in "abc").
            if preferences.autoCloseBrackets,
               let next,
               replacement == next,
               Self.isAutoCloseCloser(replacement, customPairs: customPairs) {
                textView.setSelectedRange(
                    NSRange(location: location + (next as NSString).length, length: 0))
                return false
            }

            if preferences.autoCloseBrackets,
               let pair = Self.autoClosePair(for: replacement, customPairs: customPairs),
               Self.shouldAutoClose(opener: pair.opener,
                                    closer: pair.closer,
                                    previous: previous,
                                    next: next) {
                isInsertingAutoClose = true
                textView.insertText(pair.opener + pair.closer,
                                    replacementRange: affectedCharRange)
                isInsertingAutoClose = false
                textView.setSelectedRange(
                    NSRange(location: affectedCharRange.location + pair.opener.utf16.count,
                            length: 0))
                return false
            }

            if preferences.autoCloseTags,
               replacement == ">",
               let language = boundDoc.flatMap({ Language(rawValue: $0.language) }),
               language == .html || language == .xml {
                var lineStart = 0
                nsText.getLineStart(&lineStart, end: nil, contentsEnd: nil,
                                    for: NSRange(location: location, length: 0))
                let linePrefix = nsText.substring(
                    with: NSRange(location: lineStart, length: location - lineStart))
                if let suffix = Self.autoCloseTagSuffix(beforeCaret: linePrefix) {
                    isInsertingAutoClose = true
                    textView.insertText(">" + suffix, replacementRange: affectedCharRange)
                    isInsertingAutoClose = false
                    textView.setSelectedRange(
                        NSRange(location: affectedCharRange.location + 1, length: 0))
                    return false
                }
            }
        }

        // Remember the post-edit range so textDidChange can re-tokenize only
        // the touched line band instead of the whole document.
        pendingEditRange = NSRange(location: affectedCharRange.location,
                                   length: (replacementString ?? "").utf16.count)
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard let doc = tabStore.selectedDocument, let editor = editorContainer else { return }
        let editedRange = pendingEditRange
        pendingEditRange = nil
        // NSTextView wrote straight into doc.textStorage; dirty state is
        // derived from that buffer, so only the affected tab dots need
        // refreshing. No reload: that used to rebuild every tab button and
        // compare every document's full text on each keystroke.
        refreshDirtyIndicators()
        updateStatusBar()
        // The model notice republished below is tagged with the edited range,
        // which makes this controller's own observer return before it posts
        // DocumentModifiedDidChange — the one notice that drives
        // updateWindowTitle. Refresh the window's native edited marker here so
        // the first keystroke flips it instead of waiting for a save or a
        // programmatic edit.
        updateWindowTitle()
        applySyntaxHighlighting(to: editor,
                                for: doc,
                                editedRange: editedRange,
                                forceReset: editedRange == nil)
        // Republish the model's own change notice so observers (find counts)
        // see typing through the same path as programmatic replace/line edits.
        // Tagging it with the edited range lets this controller's own observer
        // recognise the already-handled incremental path instead of repeating
        // the highlight and UI refresh.
        var userInfo: [AnyHashable: Any] = [:]
        if let editedRange {
            userInfo["editedRange"] = NSValue(range: editedRange)
        }
        NotificationCenter.default.post(name: DocumentModel.textDidChangeNotification,
                                        object: doc,
                                        userInfo: userInfo)
        refreshWordCompletion()
        refreshCallTip()
    }
    
    // MARK: - Word completion

    private func wordCompletionPopup() -> WordCompletionPopupController {
        if let existing = wordCompletionPopupController { return existing }
        let popup = WordCompletionPopupController()
        popup.onAccept = { [weak self] word in
            self?.acceptWordCompletion(word)
        }
        wordCompletionPopupController = popup
        return popup
    }

    /// Hides the popup and clears its transient state. Safe to call when no
    /// popup was ever shown; also the single exit used on tab switches,
    /// rebinds, window resign-key and preference disable.
    private func dismissWordCompletion() {
        wordCompletionCandidates = []
        wordCompletionSelectedIndex = 0
        wordCompletionPrefixRange = NSRange(location: NSNotFound, length: 0)
        wordCompletionPrefix = ""
        wordCompletionPopupController?.dismiss()
    }

    /// Recomputes suggestions for the prefix before the caret and shows,
    /// updates or dismisses the popup. Called after every text change, so
    /// continued typing narrows the list and deleting the prefix hides it.
    private func refreshWordCompletion() {
        // Accepting a candidate already dismissed the popup; swallow the
        // refresh its own edit triggers so the completed word does not
        // immediately reopen suggestions for itself.
        if wordCompletionSuppressNextRefresh {
            wordCompletionSuppressNextRefresh = false
            return
        }

        guard preferences.wordCompletionEnabled,
              let doc = tabStore.selectedDocument,
              let editor = editorContainer,
              editor.multiCaretState.count == 1,
              !doc.isReadOnly else {
            dismissWordCompletion()
            return
        }

        let textView = editor.textView
        guard textView.selectedRange.length == 0,
              !textView.hasMarkedText() else {
            dismissWordCompletion()
            return
        }

        let caret = textView.selectedRange.location
        let nsText = textView.string as NSString
        guard caret >= 0, caret <= nsText.length else {
            dismissWordCompletion()
            return
        }

        var start = caret
        while start > 0 {
            guard Self.isWordCompletionCharacter(nsText.character(at: start - 1)) else { break }
            start -= 1
        }
        let prefixRange = NSRange(location: start, length: caret - start)
        guard prefixRange.length >= preferences.wordCompletionMinLength else {
            dismissWordCompletion()
            return
        }

        let prefix = nsText.substring(with: prefixRange)
        let documentWords = WordCompletionModel.suggestions(
            prefix: prefix,
            in: doc.text,
            minimumLength: preferences.wordCompletionMinLength,
            limit: .max)
        let language = Language(rawValue: doc.language) ?? .plain
        let suggestions = CompletionDefinitions.candidates(
            prefix: prefix,
            language: language,
            documentWords: documentWords,
            minimumLength: preferences.wordCompletionMinLength,
            limit: WordCompletionModel.defaultLimit).map { $0.text }
        guard !suggestions.isEmpty else {
            dismissWordCompletion()
            return
        }

        wordCompletionCandidates = suggestions
        wordCompletionPrefixRange = prefixRange
        wordCompletionPrefix = prefix

        let popup = wordCompletionPopup()
        if popup.isVisible {
            popup.update(items: suggestions)
            wordCompletionSelectedIndex = min(max(wordCompletionSelectedIndex, 0),
                                              suggestions.count - 1)
            popup.selectedIndex = wordCompletionSelectedIndex
            wordCompletionSelectedIndex = popup.selectedIndex
        } else {
            guard let screenPoint = Self.wordCompletionScreenPoint(belowCaretIn: textView,
                                                                   caret: caret),
                  let parent = textView.window else {
                dismissWordCompletion()
                return
            }
            wordCompletionSelectedIndex = 0
            popup.show(items: suggestions, at: screenPoint, in: parent)
            wordCompletionSelectedIndex = popup.selectedIndex
        }
    }

    private func acceptWordCompletion(_ word: String) {
        guard let textView = editorContainer?.textView else {
            dismissWordCompletion()
            return
        }
        acceptWordCompletion(word, in: textView)
    }

    /// Replaces the stored prefix range with `word` through the text view's
    /// edit path, so undo and change notifications behave like typing.
    private func acceptWordCompletion(_ word: String, in textView: NSTextView) {
        let range = wordCompletionPrefixRange
        let nsText = textView.string as NSString
        let textLength = nsText.length
        let caret = textView.selectedRange
        let atEndOfPrefix = caret.length == 0
            && range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= textLength
            && caret.location == NSMaxRange(range)
        guard atEndOfPrefix else {
            dismissWordCompletion()
            return
        }
        let currentPrefix = nsText.substring(with: range)
        guard currentPrefix == wordCompletionPrefix else {
            dismissWordCompletion()
            return
        }

        wordCompletionSuppressNextRefresh = true
        dismissWordCompletion()
        textView.insertText(word, replacementRange: range)
        textView.setSelectedRange(
            NSRange(location: range.location + (word as NSString).length, length: 0))
    }

    // MARK: - Call tips

    private func callTipPopup() -> CallTipPopupController {
        if let existing = callTipPopupController { return existing }
        let popup = CallTipPopupController()
        callTipPopupController = popup
        return popup
    }

    /// Hides the call tip and clears its transient state.
    private func dismissCallTip() {
        callTipSignatures = []
        callTipSelectedIndex = 0
        callTipAnchorRange = NSRange(location: NSNotFound, length: 0)
        callTipPopupController?.dismiss()
    }

    /// Shows the signature for the call whose argument list encloses the
    /// collapsed caret, updates it while the anchor is unchanged, and
    /// dismisses it when the caret leaves that call.
    private func refreshCallTip() {
        guard let doc = tabStore.selectedDocument,
              let editor = editorContainer,
              editor.multiCaretState.count == 1,
              !doc.isReadOnly else {
            dismissCallTip()
            return
        }

        let textView = editor.textView
        guard textView.selectedRange.length == 0,
              !textView.hasMarkedText() else {
            dismissCallTip()
            return
        }

        let caret = textView.selectedRange.location
        let nsText = textView.string as NSString
        guard caret >= 0, caret <= nsText.length else {
            dismissCallTip()
            return
        }

        // Find the nearest unmatched '(' that encloses the caret so the tip
        // stays visible while arguments are typed or edited.
        var openParenIndex: Int? = nil
        var depth = 0
        var index = caret - 1
        while index >= 0 {
            let ch = nsText.character(at: index)
            if ch == 10 /* \n */ || ch == 13 /* \r */ { break }
            if ch == 41 /* ) */ {
                depth += 1
            } else if ch == 40 /* ( */ {
                if depth == 0 {
                    openParenIndex = index
                    break
                }
                depth -= 1
            }
            index -= 1
        }
        guard let openParenIndex else {
            dismissCallTip()
            return
        }

        // Allow a Rust macro's trailing `!` before the opening paren.
        var nameEnd = openParenIndex
        if nameEnd > 0, nsText.character(at: nameEnd - 1) == 33 /* "!" */ {
            nameEnd -= 1
        }
        var start = nameEnd
        while start > 0 {
            guard Self.isWordCompletionCharacter(nsText.character(at: start - 1)) else { break }
            start -= 1
        }
        guard start < nameEnd else {
            dismissCallTip()
            return
        }

        let identifier = nsText.substring(with: NSRange(location: start,
                                                        length: nameEnd - start))
        let name = nameEnd < openParenIndex ? identifier + "!" : identifier
        let language = Language(rawValue: doc.language) ?? .plain
        let signatures = CompletionDefinitions.overloads(for: name, language: language)
        guard !signatures.isEmpty else {
            dismissCallTip()
            return
        }

        let anchor = NSRange(location: start, length: openParenIndex + 1 - start)
        if callTipAnchorRange == anchor, callTipSignatures == signatures {
            callTipSelectedIndex = min(max(callTipSelectedIndex, 0), signatures.count - 1)
        } else {
            callTipSelectedIndex = 0
        }
        callTipSignatures = signatures
        callTipAnchorRange = anchor

        let popup = callTipPopup()
        popup.showsOverloadHint = signatures.count > 1
        let text = signatures[callTipSelectedIndex].displayText
        guard let screenPoint = Self.wordCompletionScreenPoint(belowCaretIn: textView,
                                                               caret: caret),
              let parent = textView.window else {
            dismissCallTip()
            return
        }
        popup.show(text, at: screenPoint, in: parent)
    }

    private func cycleCallTip(by delta: Int) {
        guard !callTipSignatures.isEmpty else {
            dismissCallTip()
            return
        }
        let count = callTipSignatures.count
        callTipSelectedIndex = ((callTipSelectedIndex + delta) % count + count) % count
        refreshCallTip()
    }

    /// Screen point just below the caret, via the layout manager's glyph
    /// rect for the insertion point, converted text view -> window -> screen.
    private static func wordCompletionScreenPoint(belowCaretIn textView: NSTextView,
                                                  caret: Int) -> NSPoint? {
        guard let window = textView.window,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return nil }

        layoutManager.ensureLayout(for: textContainer)
        let clampedCaret = min(max(caret, 0), (textView.string as NSString).length)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: clampedCaret, length: 0),
            actualCharacterRange: nil)
        var caretRect = layoutManager.boundingRect(forGlyphRange: glyphRange,
                                                   in: textContainer)

        if caretRect.height == 0, clampedCaret > 0 {
            // Insertion-point glyph ranges can report an empty rect at the
            // end of the buffer; fall back to the last real glyph.
            let previousGlyphRange = layoutManager.glyphRange(
                forCharacterRange: NSRange(location: clampedCaret - 1, length: 1),
                actualCharacterRange: nil)
            let previousRect = layoutManager.boundingRect(forGlyphRange: previousGlyphRange,
                                                          in: textContainer)
            caretRect = NSRect(x: previousRect.maxX, y: previousRect.minY,
                               width: 0, height: previousRect.height)
        }

        let rectInWindow = textView.convert(caretRect, to: nil)
        let rectInScreen = window.convertToScreen(rectInWindow)
        return NSPoint(x: rectInScreen.minX, y: rectInScreen.minY - 2)
    }

    /// Word characters for completion prefixes: ASCII letters, digits, `_`.
    static func isWordCompletionCharacter(_ character: unichar) -> Bool {
        (character >= 65 && character <= 90)
            || (character >= 97 && character <= 122)
            || (character >= 48 && character <= 57)
            || character == 95
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if let popup = callTipPopupController, popup.isVisible {
            if selector == #selector(cancelOperation(_:)) {
                dismissCallTip()
                return true
            }
            if selector == #selector(moveUp(_:)) || selector == #selector(moveDown(_:)) {
                if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
                    cycleCallTip(by: selector == #selector(moveUp(_:)) ? -1 : 1)
                    return true
                }
            }
            // Other keys fall through; selection changes refresh or dismiss
            // the tip and typing updates/hides it.
        }

        if let popup = wordCompletionPopupController, popup.isVisible {
            if selector == #selector(insertTab(_:))
                || selector == #selector(insertNewline(_:))
                || selector == #selector(insertNewlineIgnoringFieldEditor(_:)) {
                let index = popup.selectedIndex
                if wordCompletionCandidates.indices.contains(index) {
                    acceptWordCompletion(wordCompletionCandidates[index], in: textView)
                    return true
                }
                dismissWordCompletion()
            } else if selector == #selector(moveDown(_:)) {
                popup.moveSelection(by: 1)
                wordCompletionSelectedIndex = popup.selectedIndex
                return true
            } else if selector == #selector(moveUp(_:)) {
                popup.moveSelection(by: -1)
                wordCompletionSelectedIndex = popup.selectedIndex
                return true
            } else if selector == #selector(cancelOperation(_:)) {
                dismissWordCompletion()
                return true
            }
            // Any other command falls through: typing continues in the
            // editor and the next textDidChange refreshes or hides the list.
        }

        if selector == #selector(insertNewline(_:))
            || selector == #selector(insertNewlineIgnoringFieldEditor(_:)) {
            // A marked (IME) composition owns its own range. Some input-manager
            // paths still deliver Return here mid-composition; reading that
            // range as the insertion point would commit the composition and
            // replace it with a newline plus indentation. Let AppKit finish
            // the composition instead, matching the Auto-close guard above.
            guard !textView.hasMarkedText(),
                  preferences.autoIndent,
                  let editor = pane(containing: textView)?.editor,
                  editor.multiCaretState.count == 1 else { return false }
            // insertText vetoes itself on a read-only buffer and reports no
            // status, so check the same bound document shouldChangeTextIn
            // uses and fall through to AppKit rather than swallowing Return.
            let boundDoc = pane(containing: textView)?.boundDocument ?? tabStore.selectedDocument
            guard boundDoc?.isReadOnly != true else { return false }
            let settings = IndentSettings(tabSize: preferences.tabSize,
                                          useTabs: preferences.useTabs)
            let text: NSString = textView.textStorage?.mutableString
                ?? (textView.string as NSString)
            let insertion = Self.autoIndentInsertion(
                text: text,
                selection: textView.selectedRange,
                settings: settings)
            textView.insertText(insertion, replacementRange: textView.selectedRange)
            return true
        }

        let indentUnit = IndentSettings(tabSize: preferences.tabSize,
                                        useTabs: preferences.useTabs).unit
        if selector == #selector(insertTab(_:)) {
            textView.insertText(indentUnit, replacementRange: textView.selectedRange)
            return true
        }
        if selector == #selector(insertBacktab(_:)) {
            let range = textView.selectedRange
            if range.length == 0 {
                let text = textView.string as NSString
                let width = indentUnit.utf16.count
                let checkRange = Self.backtabCheckRange(location: range.location,
                                                         textLength: text.length,
                                                         width: width)
                if text.substring(with: checkRange) == indentUnit {
                    for _ in 0..<width {
                        textView.deleteBackward(nil)
                    }
                }
            }
            return true
        }
        return false
    }

    /// The `width`-character window immediately before `location`, clamped so
    /// it never runs past the buffer on documents shorter than one indent unit.
    /// The unclamped `NSMakeRange(max(0, location - 4), 4)` raised
    /// NSRangeException in `substring(with:)` on short documents. Pure so the
    /// clamp is unit-testable without a window.
    static func backtabCheckRange(location: Int, textLength: Int, width: Int) -> NSRange {
        let start = max(0, location - width)
        let length = max(0, min(width, textLength - start))
        return NSMakeRange(start, length)
    }

    /// The predefined opener/closer pairs Auto-close understands.
    static let autoClosePairs: [(opener: String, closer: String)] = [
        ("(", ")"), ("[", "]"), ("{", "}"), ("\"", "\""), ("'", "'")
    ]

    /// The closer Auto-close inserts for a typed predefined opener, or `nil`
    /// for every character that should be typed literally.
    static func autoCloseCloser(for replacement: String) -> String? {
        autoClosePairs.first(where: { $0.opener == replacement })?.closer
    }

    /// Resolves a typed character to its opener/closer pair, checking the five
    /// predefined pairs first and then each custom pair. A custom value is used
    /// only when it is exactly two characters and the typed character is its
    /// opening character.
    static func autoClosePair(for replacement: String,
                              customPairs: [String] = []) -> (opener: String, closer: String)? {
        if let closer = autoCloseCloser(for: replacement) {
            return (replacement, closer)
        }
        for raw in customPairs {
            let characters = Array(raw)
            guard characters.count == 2 else { continue }
            let opener = String(characters[0])
            guard opener == replacement else { continue }
            return (opener, String(characters[1]))
        }
        return nil
    }

    /// Whether `replacement` is the closing character of any built-in or
    /// configured auto-close pair (used for skip-over when the closer is
    /// already present at the caret).
    static func isAutoCloseCloser(_ replacement: String,
                                  customPairs: [String] = []) -> Bool {
        if autoClosePairs.contains(where: { $0.closer == replacement }) { return true }
        for raw in customPairs {
            let characters = Array(raw)
            guard characters.count == 2 else { continue }
            if String(characters[1]) == replacement { return true }
        }
        return false
    }

    /// N++ context rules: insert a closer only when the caret sits inside an
    /// empty pair, has whitespace/newline (or document edge) on both sides, or
    /// has whitespace/newline before and a closing bracket after. Everything
    /// else (notably apostrophes inside words) falls through to literal typing.
    static func shouldAutoClose(opener: String,
                                closer: String,
                                previous: String?,
                                next: String?) -> Bool {
        if previous == opener && next == closer { return true }
        let previousBoundary = isBoundaryOrWhitespace(previous)
        if previousBoundary && isBoundaryOrWhitespace(next) { return true }
        if previousBoundary, let next, [")", "]", "}"].contains(next) { return true }
        return false
    }

    private static func isBoundaryOrWhitespace(_ character: String?) -> Bool {
        guard let character, !character.isEmpty else { return true }
        return character.rangeOfCharacter(from: .whitespacesAndNewlines) != nil
    }

    /// Inspects the text from the current line start to the caret. When typing
    /// `>` would finish a plain opening tag, returns the `</name>` suffix to
    /// insert after it; closing tags, declarations, and self-closing tags
    /// return `nil`.
    static func autoCloseTagSuffix(beforeCaret: String) -> String? {
        guard let lessThan = beforeCaret.lastIndex(of: "<") else { return nil }
        let body = beforeCaret[beforeCaret.index(after: lessThan)...]
        guard let first = body.first,
              first != "/", first != "!", first != "?",
              first.isASCII, first.isLetter else { return nil }

        var name = String(first)
        var index = body.index(after: body.startIndex)
        while index < body.endIndex {
            let character = body[index]
            if character.isASCII && (character.isLetter || character.isNumber || character == "-") {
                name.append(character)
                index = body.index(after: index)
            } else {
                break
            }
        }
        if index < body.endIndex {
            guard body[index].isWhitespace else { return nil }
        }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasSuffix("/") else { return nil }
        return "</\(name)>"
    }

    /// The text Return inserts when Auto-indent is on: a newline plus the
    /// current line's leading whitespace, with one extra indent level when the
    /// text before the caret ends in an opening bracket.
    static func autoIndentInsertion(text: NSString,
                                    selection: NSRange,
                                    settings: IndentSettings) -> String {
        let location = max(0, min(selection.location, text.length))
        var lineStart = 0
        var contentsEnd = 0
        text.getLineStart(&lineStart, end: nil, contentsEnd: &contentsEnd,
                          for: NSRange(location: location, length: 0))

        var indentEnd = lineStart
        while indentEnd < contentsEnd {
            let character = text.character(at: indentEnd)
            guard character == 0x0020 || character == 0x0009 else { break }
            indentEnd += 1
        }
        let indent = text.substring(with: NSRange(location: lineStart,
                                                  length: indentEnd - lineStart))

        let beforeCaret = text.substring(with: NSRange(location: lineStart,
                                                       length: max(0, location - lineStart)))
        let opensBlock = beforeCaret.trimmingCharacters(in: .whitespaces).last
            .map { "{[(".contains($0) } ?? false
        return "\n" + indent + (opensBlock ? settings.unit : "")
    }
}
