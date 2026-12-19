import AppKit
import HexpadKit

extension WorkspacePanelController {
    // MARK: - Actions

    @objc func openSelected() {
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard row >= 0, row < files.count else { return }
        onOpenFile?(files[row].path)
    }

    @objc func openSelectedOutline() {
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
    func saveWorkspaceAs() -> Bool {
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
            let itemCount = node.children.count
            let suffix = itemCount == 1 ? "" : "s"
            alert.messageText = "Remove “\(node.name)” and its \(itemCount) item\(suffix)?"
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
    func saveDirtyWorkspace() -> Bool {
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

    func ensureProjectMode() {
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

    func promptForText(title: String, message: String, defaultValue: String) -> String? {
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

    func showError(message: String, info: String) {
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
        guard let roots = workspace?.roots, roots.indices.contains(index) else {
            return ProjectNode(name: "", isContainer: false)
        }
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
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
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
