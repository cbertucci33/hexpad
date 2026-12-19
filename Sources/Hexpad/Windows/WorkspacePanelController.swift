import AppKit
import HexpadKit

/// Workspace panel: folder listing (v1) or a .wkspc project workspace tree (v2).
///
/// Folder mode shows every text-ish file under the chosen folder as a flat,
/// recursively built table. Project mode shows a container/file tree loaded from
/// a .wkspc file with toolbar actions for editing and saving the workspace.
/// Double-clicking a file in either mode hands the absolute path to the owner.
final class WorkspacePanelController: NSWindowController,
    NSTableViewDataSource,
    NSTableViewDelegate,
    NSOutlineViewDataSource,
    NSOutlineViewDelegate {

    enum Mode {
        case folder
        case project
    }

    // MARK: - Folder mode

    /// Folder currently being listed. `update(rootURL:)` swaps it on the
    /// reused panel.
    var rootURL: URL

    /// Files under `rootURL`, sorted by relative path. Exposed for tests.
    var files: [URL] = []

    // MARK: - Project mode

    /// The currently loaded project workspace, when in project mode.
    var workspace: ProjectWorkspace?
    /// The .wkspc file URL the workspace was loaded from / last saved to.
    var workspaceURL: URL?

    /// Whether the project tree has edits that are not on disk yet. Set by
    /// tree mutations, cleared by a successful save, load, or new project.
    var hasUnsavedChanges = false

    var mode: Mode = .folder

    /// Called with the absolute path of the double-clicked file.
    var onOpenFile: ((String) -> Void)?

    let tableView = NSTableView()
    let outlineView = NSOutlineView()
    let statusLabel = NSTextField(labelWithString: "")
    let scrollView = NSScrollView()
    let toolbarContainer = NSView()
    var modeSegmented: NSSegmentedControl?

    /// Extensions `Language.fromFileName` does not map but that are plainly
    /// text. The recognized mappings (the same table `ContentSniffer` consults)
    /// cover source files; this list adds everyday plain-text files.
    static let plainTextExtensions: Set<String> = [
        "txt", "text", "log", "csv", "tsv", "rst", "adoc", "asciidoc",
        "tex", "diff", "patch", "properties", "env", "editorconfig"
    ]

    init(rootURL: URL, performInitialScan: Bool = true) {
        self.rootURL = rootURL

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Workspace"
        window.minSize = NSSize(width: 420, height: 260)
        window.isReleasedWhenClosed = false
        window.isRestorable = false

        super.init(window: window)
        buildUI()
        if performInitialScan {
            reloadFiles()
        } else {
            statusLabel.stringValue = "No workspace loaded"
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Folder mode content

    /// Points the reused panel at a new folder and rebuilds the listing.
    func update(rootURL: URL) {
        self.rootURL = rootURL
        mode = .folder
        scrollView.documentView = tableView
        reloadFiles()
    }

    /// Rebuilds the flat listing. Hidden files and package descendants are
    /// skipped; only regular text-ish files are kept.
    func reloadFiles() {
        guard mode == .folder else { return }
        window?.title = "Workspace — \(rootURL.lastPathComponent)"

        var found: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey]
        if let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) {
            for case let url as URL in enumerator {
                guard let isRegular = try? url.resourceValues(forKeys: Set(keys)).isRegularFile,
                      isRegular == true,
                      Self.isTextFile(url) else { continue }
                found.append(url)
            }
        }

        files = found.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
        tableView.reloadData()
        statusLabel.stringValue = files.isEmpty
            ? "No text files found"
            : "\(files.count) file\(files.count == 1 ? "" : "s")"
    }

    /// Text-ish filter: a recognized language extension (the table
    /// `ContentSniffer.resolveLanguage` uses) or a plain-text extension.
    /// Extensionless names such as README or Makefile are kept: hidden files
    /// are already excluded by the enumerator, and workspace folders commonly
    /// hold those.
    static func isTextFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return true }
        return Language.fromFileName(url.lastPathComponent) != .plain
            || plainTextExtensions.contains(ext)
    }

    func relativePath(for url: URL) -> String {
        let root = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard url.path.hasPrefix(root) else { return url.lastPathComponent }
        return String(url.path.dropFirst(root.count))
    }

    var hasProjectWorkspace: Bool { workspace != nil }

    var suggestedWorkspaceFileName: String {
        if let url = workspaceURL { return url.lastPathComponent }
        return (workspace?.name ?? "Project") + ".wkspc"
    }

    // MARK: - Project mode content

    /// Shows a loaded project workspace in the panel.
    func show(workspace: ProjectWorkspace, url: URL?) {
        self.workspace = workspace
        self.workspaceURL = url
        hasUnsavedChanges = false
        mode = .project
        scrollView.documentView = outlineView
        window?.title = workspaceWindowTitle()
        outlineView.reloadData()
        expandAllContainers()
        updateProjectStatus()
    }

    func workspaceWindowTitle() -> String {
        let name = workspace?.name ?? "Project"
        if let url = workspaceURL {
            return "Workspace — \(name) (\(url.lastPathComponent))"
        }
        return "Workspace — \(name)"
    }

    func updateProjectStatus() {
        guard mode == .project else { return }
        let count = workspace?.allFilePaths.count ?? 0
        statusLabel.stringValue = "\(count) file\(count == 1 ? "" : "s")"
    }

    func expandAllContainers() {
        outlineView.expandItem(nil, expandChildren: true)
    }

    func reloadProjectOutline(preservingSelection id: UUID?) {
        outlineView.reloadData()
        expandAllContainers()
        if let id, let node = workspace?.node(withID: id) {
            let row = outlineView.row(forItem: node)
            if row >= 0 {
                outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        }
        updateProjectStatus()
        window?.title = workspaceWindowTitle()
    }

    func selectedNode() -> ProjectNode? {
        let row = outlineView.selectedRow
        guard row >= 0 else { return nil }
        return outlineView.item(atRow: row) as? ProjectNode
    }

    /// The container the next add should go into: selected container, or
    /// parent container of selected file, or nil for root.
    func targetContainerIDForAdd() -> UUID? {
        guard let node = selectedNode() else { return nil }
        if node.isContainer { return node.id }
        // File selected: add as sibling under its parent container.
        return parentID(of: node.id)
    }

    func parentID(of id: UUID) -> UUID? {
        guard let workspace else { return nil }
        func findParent(in nodes: [ProjectNode], parent: UUID?) -> UUID?? {
            for node in nodes {
                if node.id == id { return .some(parent) }
                if node.isContainer {
                    if let found = findParent(in: node.children, parent: node.id) {
                        return found
                    }
                }
            }
            return nil
        }
        if let found = findParent(in: workspace.roots, parent: nil) {
            return found
        }
        return nil
    }

    // MARK: - UI

    func buildUI() {
        guard let window, let content = window.contentView else { return }
        buildToolbar(in: content)
        buildScrollView(in: content)
        configureFolderTable()
        configureProjectOutline()
        scrollView.documentView = tableView
        configureStatusLabel(in: content)
    }

    func buildToolbar(in content: NSView) {
        toolbarContainer.frame = NSRect(x: 0, y: content.bounds.height - 36, width: content.bounds.width, height: 36)
        toolbarContainer.autoresizingMask = [.width, .minYMargin]
        content.addSubview(toolbarContainer)

        let buttons: [(String, Selector)] = [
            ("Open .wkspc…", #selector(openWorkspaceFile)),
            ("Save .wkspc…", #selector(saveWorkspaceFileAs)),
            ("New Project", #selector(newProject)),
            ("Add Folder", #selector(addFolder)),
            ("Add File…", #selector(addFile)),
            ("Rename", #selector(renameSelected)),
            ("Remove", #selector(removeSelected)),
            ("Move Up", #selector(moveSelectedUp)),
            ("Move Down", #selector(moveSelectedDown))
        ]

        var buttonX: CGFloat = 8
        for (title, action) in buttons {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .inline
            button.controlSize = .small
            button.font = NSFont.systemFont(ofSize: 11)
            button.sizeToFit()
            button.frame.origin = NSPoint(x: buttonX, y: 8)
            button.frame.size.height = 22
            button.autoresizingMask = [.maxXMargin, .minYMargin]
            toolbarContainer.addSubview(button)
            buttonX += button.frame.width + 6
        }
    }

    func buildScrollView(in content: NSView) {
        let scrollFrame = NSRect(
            x: 12,
            y: 34,
            width: content.bounds.width - 24,
            height: content.bounds.height - 36 - 46
        )
        scrollView.frame = scrollFrame
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        content.addSubview(scrollView)
    }

    func configureFolderTable() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        column.title = "Files"
        column.width = 460
        tableView.addTableColumn(column)
        tableView.rowHeight = 20
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(openSelected)
    }

    func configureProjectOutline() {
        let outlineColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        outlineColumn.title = "Project"
        outlineColumn.width = 560
        outlineView.addTableColumn(outlineColumn)
        outlineView.outlineTableColumn = outlineColumn
        outlineView.rowHeight = 20
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(openSelectedOutline)
        outlineView.headerView = nil
    }

    func configureStatusLabel(in content: NSView) {
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.frame = NSRect(x: 12, y: 11, width: content.bounds.width - 24, height: 16)
        statusLabel.autoresizingMask = [.width]
        content.addSubview(statusLabel)
    }

}
