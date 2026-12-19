import AppKit
import HexpadKit

/// Workspace panel: folder listing (v1) or a .wkspc project workspace tree (v2).
///
/// Folder mode shows every text-ish file under the chosen folder as a flat,
/// recursively built table. Project mode shows a container/file tree loaded from
/// a .wkspc file with toolbar actions for editing and saving the workspace.
/// Double-clicking a file in either mode hands the absolute path to the owner.
final class WorkspacePanelController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {

    private enum Mode {
        case folder
        case project
    }

    // MARK: - Folder mode

    /// Folder currently being listed. `update(rootURL:)` swaps it on the
    /// reused panel.
    private(set) var rootURL: URL

    /// Files under `rootURL`, sorted by relative path. Exposed for tests.
    private(set) var files: [URL] = []

    // MARK: - Project mode

    /// The currently loaded project workspace, when in project mode.
    private(set) var workspace: ProjectWorkspace?
    /// The .wkspc file URL the workspace was loaded from / last saved to.
    private(set) var workspaceURL: URL?

    /// Whether the project tree has edits that are not on disk yet. Set by
    /// tree mutations, cleared by a successful save, load, or new project.
    private(set) var hasUnsavedChanges = false

    private var mode: Mode = .folder

    /// Called with the absolute path of the double-clicked file.
    var onOpenFile: ((String) -> Void)?

    private let tableView = NSTableView()
    private let outlineView = NSOutlineView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let toolbarContainer = NSView()
    private var modeSegmented: NSSegmentedControl?

    /// Extensions `Language.fromFileName` does not map but that are plainly
    /// text. The recognized mappings (the same table `ContentSniffer` consults)
    /// cover source files; this list adds everyday plain-text files.
    private static let plainTextExtensions: Set<String> = [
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

    private func relativePath(for url: URL) -> String {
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

    private func workspaceWindowTitle() -> String {
        let name = workspace?.name ?? "Project"
        if let url = workspaceURL {
            return "Workspace — \(name) (\(url.lastPathComponent))"
        }
        return "Workspace — \(name)"
    }

    private func updateProjectStatus() {
        guard mode == .project else { return }
        let count = workspace?.allFilePaths.count ?? 0
        statusLabel.stringValue = "\(count) file\(count == 1 ? "" : "s")"
    }

    private func expandAllContainers() {
        outlineView.expandItem(nil, expandChildren: true)
    }

    private func reloadProjectOutline(preservingSelection id: UUID?) {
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

    private func selectedNode() -> ProjectNode? {
        let row = outlineView.selectedRow
        guard row >= 0 else { return nil }
        return outlineView.item(atRow: row) as? ProjectNode
    }

    /// The container the next add should go into: selected container, or
    /// parent container of selected file, or nil for root.
    private func targetContainerIDForAdd() -> UUID? {
        guard let node = selectedNode() else { return nil }
        if node.isContainer { return node.id }
        // File selected: add as sibling under its parent container.
        return parentID(of: node.id)
    }

    private func parentID(of id: UUID) -> UUID? {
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

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        // Toolbar row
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
            ("Move Down", #selector(moveSelectedDown)),
        ]

        var x: CGFloat = 8
        for (title, action) in buttons {
            let btn = NSButton(title: title, target: self, action: action)
            btn.bezelStyle = .inline
            btn.controlSize = .small
            btn.font = NSFont.systemFont(ofSize: 11)
            btn.sizeToFit()
            btn.frame.origin = NSPoint(x: x, y: 8)
            btn.frame.size.height = 22
            btn.autoresizingMask = [.maxXMargin, .minYMargin]
            toolbarContainer.addSubview(btn)
            x += btn.frame.width + 6
        }

        // Scroll / outline+table
        let scrollFrame = NSRect(x: 12, y: 34,
                                 width: content.bounds.width - 24,
                                 height: content.bounds.height - 36 - 46)
        scrollView.frame = scrollFrame
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        content.addSubview(scrollView)

        // Folder table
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

        // Project outline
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

        scrollView.documentView = tableView

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.frame = NSRect(x: 12, y: 11,
                                   width: content.bounds.width - 24, height: 16)
        statusLabel.autoresizingMask = [.width]
        content.addSubview(statusLabel)
    }

    // MARK: - Actions

    @objc private func openSelected() {
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard row >= 0, row < files.count else { return }
        onOpenFile?(files[row].path)
    }

    @objc private func openSelectedOutline() {
        let row = outlineView.clickedRow >= 0 ? outlineView.clickedRow : outlineView.selectedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? ProjectNode else { return }
        guard !node.isContainer, let path = node.path else { return }
        onOpenFile?(path)
    }

    @objc func openWorkspaceFile() {
        let panel = NSOpenPanel()
        panel.title = "Open Project Workspace"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedFileTypes = ["wkspc"]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Replacing the tree throws away unsaved edits: ask first. A cancelled
        // save or a failed write aborts the open.
        guard confirmReplacingWorkspace() else { return }
        do {
            let loaded = try ProjectWorkspace.load(from: url)
            show(workspace: loaded, url: url)
            showWindow(nil)
            window?.makeKeyAndOrderFront(nil)
        } catch {
            showError(message: "Could not open workspace file.", info: error.localizedDescription)
        }
    }

    @objc func saveWorkspaceFile() {
        guard workspace != nil else {
            NSSound.beep()
            return
        }
        if let url = workspaceURL {
            do {
                try workspace?.save(to: url)
                hasUnsavedChanges = false
                updateProjectStatus()
            } catch {
                showError(message: "Could not save workspace file.", info: error.localizedDescription)
            }
            return
        }
        saveWorkspaceFileAs()
    }

    @objc func saveWorkspaceFileAs() {
        _ = saveWorkspaceAs()
    }

    /// Shared Save As flow. Returns whether the workspace was written, so the
    /// unsaved-changes prompt can abort when the panel is cancelled or the
    /// write fails.
    @discardableResult
    private func saveWorkspaceAs() -> Bool {
        guard workspace != nil else {
            NSSound.beep()
            return false
        }
        let panel = NSSavePanel()
        panel.title = "Save Project Workspace"
        panel.allowedFileTypes = ["wkspc"]
        panel.nameFieldStringValue = (workspaceURL?.lastPathComponent) ?? ((workspace?.name ?? "Project") + ".wkspc")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try workspace?.save(to: url)
            workspaceURL = url
            hasUnsavedChanges = false
            window?.title = workspaceWindowTitle()
            updateProjectStatus()
            return true
        } catch {
            showError(message: "Could not save workspace file.", info: error.localizedDescription)
            return false
        }
    }

    @objc func newProject() {
        let name = promptForText(title: "New Project", message: "Project name:", defaultValue: "Project")
        guard let name, !name.isEmpty else { return }
        guard confirmReplacingWorkspace() else { return }
        show(workspace: ProjectWorkspace(name: name, roots: []), url: nil)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc func addFolder() {
        ensureProjectMode()
        let name = promptForText(title: "Add Folder", message: "Folder name:", defaultValue: "New Folder")
        guard let name, !name.isEmpty else { return }
        let parent = targetContainerIDForAdd()
        let node = workspace?.addContainer(named: name, to: parent)
        hasUnsavedChanges = true
        reloadProjectOutline(preservingSelection: node?.id)
    }

    @objc func addFile() {
        ensureProjectMode()
        let panel = NSOpenPanel()
        panel.title = "Add File to Workspace"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let parent = targetContainerIDForAdd()
        var lastID: UUID?
        for url in panel.urls {
            if let added = workspace?.addFile(path: url.path, to: parent) {
                lastID = added.id
            }
        }
        if lastID != nil { hasUnsavedChanges = true }
        reloadProjectOutline(preservingSelection: lastID)
    }

    @objc func renameSelected() {
        guard mode == .project, var workspace else { NSSound.beep(); return }
        guard let node = selectedNode() else { NSSound.beep(); return }
        let name = promptForText(title: "Rename", message: "New name:", defaultValue: node.name)
        guard let name, !name.isEmpty else { return }
        guard workspace.rename(id: node.id, to: name) else { return }
        hasUnsavedChanges = true
        // Workspace is a struct but node is a class in the tree; rename mutated the node in place.
        // Keep the struct value in sync (it holds the same roots references).
        self.workspace = workspace
        reloadProjectOutline(preservingSelection: node.id)
    }

    @objc func removeSelected() {
        guard mode == .project else { NSSound.beep(); return }
        guard let node = selectedNode() else { NSSound.beep(); return }
        // Removing a non-empty container silently discards everything under
        // it, so ask first. Files and empty folders remove directly.
        if node.isContainer, !node.children.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Remove “\(node.name)” and its \(node.children.count) item\(node.children.count == 1 ? "" : "s")?"
            alert.informativeText = "This cannot be undone."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Remove")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        guard workspace?.remove(id: node.id) == true else { return }
        hasUnsavedChanges = true
        reloadProjectOutline(preservingSelection: nil)
    }

    @objc func moveSelectedUp() {
        guard mode == .project else { NSSound.beep(); return }
        guard let node = selectedNode() else { NSSound.beep(); return }
        guard workspace?.moveUp(id: node.id) == true else { return }
        hasUnsavedChanges = true
        reloadProjectOutline(preservingSelection: node.id)
    }

    @objc func moveSelectedDown() {
        guard mode == .project else { NSSound.beep(); return }
        guard let node = selectedNode() else { NSSound.beep(); return }
        guard workspace?.moveDown(id: node.id) == true else { return }
        hasUnsavedChanges = true
        reloadProjectOutline(preservingSelection: node.id)
    }

    /// Exposed for controller wiring: saves to a specific URL (used by menu action).
    func saveWorkspace(to url: URL) throws {
        guard let workspace else { throw ProjectWorkspaceError.invalidXML }
        try workspace.save(to: url)
        workspaceURL = url
        hasUnsavedChanges = false
        window?.title = workspaceWindowTitle()
        updateProjectStatus()
    }

    /// Exposed for controller wiring.
    func loadWorkspace(from url: URL) throws {
        let loaded = try ProjectWorkspace.load(from: url)
        show(workspace: loaded, url: url)
    }

    // MARK: - Helpers

    /// Offers Save / Don't Save / Cancel before an action replaces the project
    /// tree. Returns whether the caller may proceed; Save proceeds only when
    /// the existing save flow actually wrote the file. Internal so callers
    /// outside the panel (File > Open Project Workspace…) can ask first too.
    func confirmReplacingWorkspace() -> Bool {
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to “\(workspace?.name ?? "Project")”?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:  // Save
            return saveDirtyWorkspace()
        case .alertSecondButtonReturn: // Don't Save
            return true
        default:                      // Cancel
            return false
        }
    }

    /// Save branch of ``confirmReplacingWorkspace``: writes to the known URL,
    /// or falls through to the Save As panel when the workspace is untitled.
    private func saveDirtyWorkspace() -> Bool {
        guard workspace != nil else { return true }
        if let url = workspaceURL {
            do {
                try workspace?.save(to: url)
                hasUnsavedChanges = false
                updateProjectStatus()
                return true
            } catch {
                showError(message: "Could not save workspace file.", info: error.localizedDescription)
                return false
            }
        }
        return saveWorkspaceAs()
    }

    private func ensureProjectMode() {
        if workspace == nil {
            workspace = ProjectWorkspace(name: "Project", roots: [])
            workspaceURL = nil
            mode = .project
            scrollView.documentView = outlineView
            window?.title = workspaceWindowTitle()
            outlineView.reloadData()
            updateProjectStatus()
        } else if mode != .project {
            mode = .project
            scrollView.documentView = outlineView
            window?.title = workspaceWindowTitle()
            outlineView.reloadData()
            expandAllContainers()
            updateProjectStatus()
        }
    }

    private func promptForText(title: String, message: String, defaultValue: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: defaultValue)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    private func showError(message: String, info: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - NSTableViewDataSource / Delegate (folder mode)

    func numberOfRows(in tableView: NSTableView) -> Int {
        guard tableView === self.tableView else { return 0 }
        return files.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard tableView === self.tableView else { return nil }
        guard row >= 0, row < files.count else { return nil }
        let url = files[row]
        let label = NSTextField(labelWithString: relativePath(for: url))
        label.lineBreakMode = .byTruncatingMiddle
        label.font = NSFont.systemFont(ofSize: 12)
        label.toolTip = url.path
        return label
    }

    // MARK: - NSOutlineViewDataSource / Delegate (project mode)

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let workspace else { return 0 }
        if let node = item as? ProjectNode {
            return node.isContainer ? node.children.count : 0
        }
        return workspace.roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? ProjectNode else { return false }
        return node.isContainer
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let node = item as? ProjectNode {
            guard node.children.indices.contains(index) else { return node }
            return node.children[index]
        }
        guard let roots = workspace?.roots, roots.indices.contains(index) else { return ProjectNode(name: "", isContainer: false) }
        return roots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? ProjectNode else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("ProjectNodeCell")
        let cell: NSTableCellView
        if let reused = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let textField = NSTextField(labelWithString: "")
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.lineBreakMode = .byTruncatingMiddle
            textField.font = NSFont.systemFont(ofSize: 12)
            cell.addSubview(textField)
            cell.textField = textField
            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(imageView)
            cell.imageView = imageView
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 16),
                imageView.heightAnchor.constraint(equalToConstant: 16),
                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }

        if node.isContainer {
            cell.textField?.stringValue = node.name
            cell.imageView?.image = NSImage(named: NSImage.folderName)
            cell.toolTip = node.name
        } else {
            cell.textField?.stringValue = node.name
            cell.imageView?.image = NSImage(named: NSImage.multipleDocumentsName)
            cell.toolTip = node.path ?? node.name
        }
        return cell
    }
}
