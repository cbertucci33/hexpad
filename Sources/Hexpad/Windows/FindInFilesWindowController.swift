import AppKit
import HexpadKit

/// One document's Find All results: the identity needed to jump back to the
/// right editor, and the matches found in that buffer.
///
/// The document itself is held weakly. Results outlive the tabs they came from,
/// and a strong reference here kept every closed buffer (plus its text storage)
/// alive for as long as the results window existed. The identity captured at
/// search time lets a closed document's group keep rendering as disabled rather
/// than disappearing or jumping nowhere.
struct DocumentSearchGroup {
    let documentID: DocumentModel.ID
    let name: String
    let filePath: URL?
    let matches: [DocumentMatch]

    /// Weak storage behind `document`. A closed buffer deallocates and leaves
    /// this nil; nothing in the results window keeps it alive.
    weak var liveDocument: DocumentModel?

    init(document: DocumentModel, matches: [DocumentMatch]) {
        self.documentID = document.id
        self.name = document.name
        self.filePath = document.filePath
        self.liveDocument = document
        self.matches = matches
    }

    /// Live document, if its tab is still open. Optional so a closed buffer is
    /// an explicit absence at every call site; callers guard-let it (or check
    /// ``isDocumentOpen`` first) instead of risking an IUO trap.
    var document: DocumentModel? { liveDocument }

    /// Whether the tab behind this group is still open. A nil weak reference
    /// means the buffer was closed while the results were on screen.
    var isDocumentOpen: Bool { liveDocument != nil }

    /// Header title. File-backed documents show their path so two same-named
    /// files stay distinguishable; untitled buffers say so explicitly. Built
    /// from the captured metadata so a closed document still has a title.
    var title: String {
        filePath?.path ?? "\(name) (untitled)"
    }
}

/// One Find All run. Results accumulate as batches instead of erasing the
/// previous search, so a later query can be folded away without losing the
/// earlier hits. Re-running the *same* query refreshes its batch in place (the
/// pre-upgrade replace behaviour existing callers/tests rely on).
struct DocumentSearchBatch {
    let description: String
    let groups: [DocumentSearchGroup]
}

/// The table owns the two keyboard gestures the results window adds on top of
/// AppKit's selection machinery: Delete prunes the selected hit, Return jumps
/// to it. N++ uses F7 to *focus* its results window; that key is Windows/F-key
/// specific and would collide with AppKit/KeybindingStore chords here, so the
/// Mac equivalent is Enter/double-click on the row (see `openSelectedRow`).
final class ResultsTableView: NSTableView {
    var onDeleteKey: (() -> Void)?
    var onEnterKey: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 51, 118: // Delete / Forward Delete (fn+Delete)
            onDeleteKey?()
        case 36, 76: // Return / keypad Enter
            onEnterKey?()
        default:
            super.keyDown(with: event)
        }
    }
}

/// Find in Files panel. SearchEngine.searchInFiles shipped complete but had no
/// UI at all. Runs the search off the main thread and opens a hit in a tab.
///
/// Also hosts the open-document Find All results (Search > Find All in Current
/// Document / in All Opened Documents). Both modes share the table; file
/// results keep their one-row-per-file summary, document results add per-file
/// group headers with one row per match so every hit is individually
/// double-clickable. Clicking a group header folds/unfolds it; folded matches
/// leave both the table and the F4 / Shift+F4 navigation order.
///
/// Wave 4A upgrades: different queries accumulate as foldable search batches,
/// Delete prunes the selected hit, a small context menu copies the path/line or
/// removes a hit, and Enter joins double-click as the jump-to-match gesture.
final class FindInFilesWindowController: NSWindowController {

    let chooseButton = NSButton(title: "Choose Folder...", target: nil, action: nil)
    let folderLabel = NSTextField(labelWithString: "No folder chosen")
    /// N++-style file-type filter (`*.swift;*.md`) and directory exclusion
    /// filter (`node_modules;.build`). Both are parsed by
    /// `SearchEngine.parseFilterGlobs` and applied during file discovery.
    let filtersField = NSTextField()
    let excludeField = NSTextField()
    let patternField = NSSearchField()
    let replaceField = NSSearchField()
    let regexCheckbox = NSButton(checkboxWithTitle: "Regex", target: nil, action: nil)
    let caseCheckbox = NSButton(checkboxWithTitle: "Case sensitive", target: nil, action: nil)
    let searchButton = NSButton(title: "Search", target: nil, action: nil)
    let replaceAllButton = NSButton(title: "Replace All in Files", target: nil, action: nil)
    let resultsTable = ResultsTableView()
    let resultsScrollView = NSScrollView()
    let statusLabel = NSTextField(labelWithString: "")

    enum Mode {
        case files
        case documents
    }
    var mode: Mode = .files

    /// Row model for the document mode. A batch header (present once two or
    /// more searches are accumulated) wraps the per-file headers; each file
    /// header is followed by one row per match. Clicking a header folds it.
    enum DocumentRow {
        case batchHeader(batch: Int)
        case header(group: Int)
        case match(group: Int, index: Int)
    }

    var directory: URL?
    var results: [(URL, [SearchMatch])] = []
    /// Replacements performed per file by the last Replace All in Files run.
    /// Kept alongside the search hits so the table can show both counts.
    var replaceCounts: [URL: Int] = [:]

    /// Accumulated Find All runs, oldest first. `documentGroups` is the flat
    /// view of every batch so existing callers keep seeing one group per file.
    /// The list keeps only the most recent ``maximumBatchCount`` queries, so a
    /// long session of distinct searches cannot grow without bound.
    var searchBatches: [DocumentSearchBatch] = []
    static let maximumBatchCount = 10
    struct BatchLayout {
        let description: String
        let groupRange: Range<Int>
    }
    var batchLayouts: [BatchLayout] = []
    var lastSearchDescription = ""

    var documentGroups: [DocumentSearchGroup] { searchBatches.flatMap { $0.groups } }

    /// Visible document rows in display order. A folded group contributes its
    /// header but none of its match rows, so every consumer (table, F4
    /// navigation, openRow) reads the same list without a visibility filter.
    var documentRows: [DocumentRow] = []
    /// Group indices the user collapsed by clicking their header.
    var foldedGroups: Set<Int> = []
    /// Batch indices the user collapsed by clicking a search header.
    var foldedBatches: Set<Int> = []

    /// Table row indices in navigation order: every file row in files mode,
    /// every match row (headers excluded) in documents mode. F4 / Shift+F4
    /// walk this flat list, so "next result" crosses file-group boundaries.
    var resultRows: [Int] = []
    /// Index into `resultRows`, or -1 before the first jump / after a rebuild.
    var currentResultIndex = -1

    /// Called with the file URL and the match range to jump to in that file.
    var onOpenMatch: ((URL, NSRange) -> Void)?
    /// Called with the owning document and the exact match range for document
    /// results. The controller resolves the tab/group before scrolling.
    var onOpenDocumentMatch: ((DocumentModel, NSRange) -> Void)?

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 452),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Find in Files"
        window.minSize = NSSize(width: 420, height: 300)
        self.init(window: window)
        buildUI()
    }

    func buildUI() {
        guard let window, let content = window.contentView else { return }
        content.wantsLayer = true
        buildFolderControls(in: content)
        buildSearchControls(in: content)
        buildResultsTable(in: content)
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.frame = NSRect(x: 12, y: 12, width: 596, height: 16)
        statusLabel.autoresizingMask = [.width]
        content.addSubview(statusLabel)
    }

    func buildFolderControls(in content: NSView) {
        chooseButton.target = self
        chooseButton.action = #selector(chooseFolder)
        chooseButton.bezelStyle = .rounded
        chooseButton.frame = NSRect(x: 12, y: 418, width: 130, height: 24)
        content.addSubview(chooseButton)

        folderLabel.font = NSFont.systemFont(ofSize: 11)
        folderLabel.textColor = .secondaryLabelColor
        folderLabel.frame = NSRect(x: 150, y: 422, width: 458, height: 16)
        folderLabel.autoresizingMask = [.width]
        content.addSubview(folderLabel)

        filtersField.placeholderString = "Filters: *.swift;*.md"
        filtersField.toolTip = "File types to search, separated by semicolons"
        filtersField.frame = NSRect(x: 12, y: 386, width: 288, height: 24)
        filtersField.autoresizingMask = [.width]
        content.addSubview(filtersField)

        excludeField.placeholderString = "Exclude: node_modules;.build"
        excludeField.toolTip = "Folders to skip, separated by semicolons"
        excludeField.frame = NSRect(x: 312, y: 386, width: 296, height: 24)
        excludeField.autoresizingMask = [.minXMargin, .width]
        content.addSubview(excludeField)
    }

    func buildSearchControls(in content: NSView) {
        patternField.placeholderString = "Search pattern"
        patternField.frame = NSRect(x: 12, y: 354, width: 380, height: 24)
        patternField.target = self
        patternField.action = #selector(runSearch)
        patternField.autoresizingMask = [.width]
        content.addSubview(patternField)

        regexCheckbox.frame = NSRect(x: 400, y: 356, width: 70, height: 20)
        content.addSubview(regexCheckbox)
        caseCheckbox.frame = NSRect(x: 474, y: 356, width: 110, height: 20)
        caseCheckbox.autoresizingMask = [.minXMargin]
        content.addSubview(caseCheckbox)

        searchButton.target = self
        searchButton.action = #selector(runSearch)
        searchButton.keyEquivalent = "\r"
        searchButton.frame = NSRect(x: 590, y: 354, width: 20, height: 24)
        searchButton.autoresizingMask = [.minXMargin]
        content.addSubview(searchButton)

        replaceField.placeholderString = "Replace with"
        replaceField.frame = NSRect(x: 12, y: 322, width: 380, height: 24)
        replaceField.autoresizingMask = [.width]
        content.addSubview(replaceField)

        replaceAllButton.target = self
        replaceAllButton.action = #selector(replaceAllInFiles)
        replaceAllButton.bezelStyle = .rounded
        replaceAllButton.font = NSFont.systemFont(ofSize: 12)
        replaceAllButton.frame = NSRect(x: 400, y: 320, width: 170, height: 24)
        replaceAllButton.autoresizingMask = [.minXMargin]
        content.addSubview(replaceAllButton)
    }

    func buildResultsTable(in content: NSView) {
        resultsScrollView.frame = NSRect(x: 12, y: 34, width: 596, height: 272)
        resultsScrollView.autoresizingMask = [.width, .height]
        resultsScrollView.hasVerticalScroller = true
        resultsScrollView.borderType = .bezelBorder

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("hit"))
        column.title = "Matches"
        column.width = 560
        resultsTable.addTableColumn(column)
        resultsTable.headerView = nil
        resultsTable.rowHeight = 32
        resultsTable.dataSource = self
        resultsTable.delegate = self
        resultsTable.target = self
        resultsTable.action = #selector(handleResultsRowClick)
        resultsTable.doubleAction = #selector(openSelected)
        // Keyboard additions (Delete prunes, Enter jumps). Header rows are not
        // selectable, so both gestures only ever act on a real hit row.
        resultsTable.onDeleteKey = { [weak self] in self?.deleteSelectedResult() }
        resultsTable.onEnterKey = { [weak self] in self?.openSelectedRow() }
        resultsTable.menu = makeContextMenu()
        resultsScrollView.documentView = resultsTable
        content.addSubview(resultsScrollView)
    }

    /// Inputs that only make sense for directory search. Document-result mode
    /// hides them and grows the table into the freed space.
    var fileInputControls: [NSView] {
        [chooseButton, folderLabel, filtersField, excludeField, patternField, replaceField,
         regexCheckbox, caseCheckbox, searchButton, replaceAllButton]
    }

    func setFileInputsVisible(_ visible: Bool) {
        for control in fileInputControls {
            control.isHidden = !visible
        }
        guard let content = window?.contentView else { return }
        let bottomInset: CGFloat = 34
        // File mode leaves the four-row control band above the table;
        // document mode only needs the close/scroll/status band.
        let topInset: CGFloat = visible ? 146 : 10
        let height = max(80, content.bounds.height - bottomInset - topInset)
        resultsScrollView.frame = NSRect(x: 12, y: bottomInset,
                                         width: max(120, content.bounds.width - 24),
                                         height: height)
    }

}
