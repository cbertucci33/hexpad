import AppKit
import Foundation
import HexpadKit

class MainWindowController: NSViewController {

    enum ChromeMode {
        case normal
        case postIt
        case distractionFree
    }

    struct WindowChromeState {
        let toolbar: NSToolbar?
        let titleVisibility: NSWindow.TitleVisibility
        let titlebarAppearsTransparent: Bool
        let hadFullSizeContentView: Bool
        let frame: NSRect
    }

    let primaryPane = TabGroupPane(group: .primary)
    var secondaryPane: TabGroupPane?
    var focusedGroup: TabGroup = .primary

    var isAdditionalWindow = false

    var hasBoundPrimaryPane = false
    var hasBoundSecondaryPane = false

    // MARK: - Window modes (V19e)

    var chromeMode: ChromeMode = .normal
    var isAlwaysOnTop = false

    var savedWindowChrome: WindowChromeState?

    var windowModeObserver: NSObjectProtocol?

    var mainWindow: MainWindow?
    var recentFilesManager: RecentFilesManager?

    var commandRegistry = CommandRegistry.default

    var macroRecorder = MacroModel(name: "Macro")

    var lastMacro: MacroModel?

    var statusFlashWorkItem: DispatchWorkItem?

    var changeHistories: [UUID: ChangeHistoryModel] = [:]

    var isRevertingHistory = false

    var isReloadingDocument = false

    // Subviews. The focused group's views are reached through these computed
    // names, so the existing command paths follow focus without a second copy
    // of each action.
    var statusBar: StatusBar?
    var findBar: FindBar?
    var incrementalSearchBar: IncrementalSearchBar?
    var dividerView: NSView?
    var mouseDownMonitor: Any?

    var docSwitcherController: DocSwitcherWindowController?

    var wordCompletionPopupController: WordCompletionPopupController?
    var wordCompletionCandidates: [String] = []
    var wordCompletionSelectedIndex = 0
    var wordCompletionPrefixRange = NSRange(location: NSNotFound, length: 0)
    var wordCompletionPrefix: String = ""
    var wordCompletionSuppressNextRefresh = false

    var callTipPopupController: CallTipPopupController?
    var callTipSignatures: [FunctionSignature] = []
    var callTipSelectedIndex = 0
    var callTipAnchorRange = NSRange(location: NSNotFound, length: 0)

    // Active snippet placeholder session: absolute document ranges, empty when
    // no snippet was expanded. Tab walks these in order.
    var snippetPlaceholderRanges: [NSRange] = []
    var snippetPlaceholderIndex = 0

    var synchronizeScrolling: Bool = {
        UserDefaults.standard.object(forKey: "synchronizeScrolling") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "synchronizeScrolling")
    }()

    var synchronizeZoom: Bool = {
        UserDefaults.standard.object(forKey: "synchronizeZoom") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "synchronizeZoom")
    }()

    var isPropagatingScroll = false

    var functionListController: FunctionListWindowController?
    var markdownPreviewController: MarkdownPreviewWindowController?
    var functionListSidebar: FunctionListSidebarView?
    var dockedFunctionListVisible = false
    var documentListController: DocumentListWindowController?
    var workspacePanelController: WorkspacePanelController?
    var functionListRefreshWorkItem: DispatchWorkItem?
    var jsonTreeController: JSONTreeWindowController?
    var snippetManagerController: SnippetManagerWindowController?
    var regexTesterController: RegexTesterWindowController?
    var jsonTreeRefreshWorkItem: DispatchWorkItem?
    var markdownPreviewRefreshWorkItem: DispatchWorkItem?
    var markdownPreviewScrollObserver: NSObjectProtocol?
    var csvTableController: CSVTableWindowController?
    var csvTableRefreshWorkItem: DispatchWorkItem?
    var compareWindowController: CompareWindowController?
    var lineFilterController: LineFilterWindowController?
    var lineFilterRefreshWorkItem: DispatchWorkItem?
    var spellCheckRefreshWorkItem: DispatchWorkItem?
    var documentDiagnostics: [Diagnostic] = []
    var diagnosticsRefreshWorkItem: DispatchWorkItem?
    var textSelectionObserver: NSObjectProtocol?

    // Syntax highlighting pipeline: one sparse token cache for the selected
    // document, plus the last attributed range, so a keystroke or scroll never
    // resets the whole buffer.
    //
    // Token style edits are remapped as they arrive (the ranges are model
    // state), but the temporary-attribute repaint that follows is layout work.
    // It must not run inside `NSTextStorage`'s own editing pass, so the repaint
    // is coalesced to the next run-loop turn, one pass per burst of edits.
    var pendingTokenStyleDocuments: Set<UUID> = []
    var tokenStyleApplyScheduled = false

    let syntaxHighlightCache = SyntaxHighlightCache()
    var docThemeNames: [UUID: String] = [:]
    var pendingEditRange: NSRange?

    var isInsertingAutoClose = false

    var preferences = PreferencesStore.load()

    var periodicBackupTimer: Timer?

    var mruOrder = MRUOrder<UUID>()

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
        if let observer = markdownPreviewScrollObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Backup

    // MARK: - UI Setup

    // MARK: - Tab Management

    // MARK: - Edit > Change History (Wave 5B)

    // MARK: - Save a Copy / Rename (P16c)

    // MARK: - External Change Conflicts

    // MARK: - Save All

    // MARK: - Workspace

    // MARK: - Workspace panel toggle (Wave 6)

    // MARK: - Reload from Disk

    // MARK: - Print

    // MARK: - Move to Trash (P16d-1)

    // MARK: - Document switcher

    // MARK: - Window modes (V19e)

    var windowForModes: NSWindow? { view.window ?? mainWindow }

    // MARK: - Split view

    // MARK: - Clone to Other View

    // MARK: - Syntax highlighting

    // MARK: - Window title / edited state

    // MARK: - Find

    // MARK: - Incremental Search (Cmd+I)

    // MARK: - Select and Find / Find (Volatile)

    // MARK: - Find All (open documents)

    var searchResultsController: FindInFilesWindowController?

    // MARK: - Search result navigation

    // MARK: - Bracket matching

    // MARK: - Function List

    var isFunctionListVisible: Bool {
        isFunctionListSidebarVisible || isFloatingFunctionListVisible
    }

    var isFunctionListSidebarVisible: Bool { dockedFunctionListVisible }

    var isFloatingFunctionListVisible: Bool {
        functionListController?.window?.isVisible ?? false
    }

    // MARK: - Document List

    var isDocumentListVisible: Bool {
        documentListController?.window?.isVisible ?? false
    }

    // MARK: - Run command

    var runCommandController: RunCommandWindowController?

    // MARK: - Column Editor (P17g-3)

    var columnEditorPanelController: ColumnEditorDialog?

    // MARK: - External change monitoring

    var watchTimer: Timer?
    var seenModDates: [UUID: Date] = [:]

    var fileMonitoringIDs: Set<UUID> = []

    var externalChangeResolver: ((DocumentModel) -> ExternalChangeResolution)?

    enum DiskReloadResult {
        case reloaded
        case unchanged
        case failed(String)
    }

    // MARK: - View

    // MARK: - Tab colours

    // MARK: - Read-Only (P16d-3)

    // MARK: - Summary / Document Summary

    // MARK: - Encoding

    static let encodingOptions: [(title: String, name: String)] = [
        ("UTF-8", "UTF-8"),
        ("UTF-16 LE", "UTF-16LE"),
        ("UTF-16 BE", "UTF-16BE"),
        ("ASCII", "ASCII"),
        ("ISO-8859-1", "ISO-8859-1"),
        ("Windows-1252", "Windows-1252")
    ]

    // MARK: - Editor commands

    // MARK: - Macros

    // MARK: - Macro > Run a Macro Multiple Times… (M22a)

    static let macroRepeatEOFCap = 1000

    var lastMacroRepeatPasses = 0

    // MARK: - Macro menu validation

    // MARK: - Tools

    enum HashAlgorithm: String, CaseIterable {
        case md5 = "MD5"
        case sha1 = "SHA-1"
        case sha256 = "SHA-256"

        var title: String { rawValue }

        var commandIdentifier: String {
            switch self {
            case .md5: return "hash-md5"
            case .sha1: return "hash-sha1"
            case .sha256: return "hash-sha256"
            }
        }

        func digest(of text: String) -> String {
            switch self {
            case .md5: return HashKit.md5(text)
            case .sha1: return HashKit.sha1(text)
            case .sha256: return HashKit.sha256(text)
            }
        }
    }

    enum DateTimeStyle: String, CaseIterable {
        case shortDate = "Short Date"
        case shortTime = "Short Time"
        case fullDateTime = "Full Date+Time"

        var title: String { rawValue }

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

    // MARK: - Line operations

    // MARK: - Session

    var pendingSessionSnapshot = false
    var pendingSessionSnapshotWorkItem: DispatchWorkItem?

    // MARK: - Explicit Session Files (P16d-2)

    enum SessionLoadResolution {
        case save
        case discard
        case cancel
    }

    // MARK: - Error

    // MARK: - Gutter Click

}
