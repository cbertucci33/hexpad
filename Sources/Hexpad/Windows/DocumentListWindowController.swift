import AppKit

/// A single row in the document list panel.
struct DocumentListItem: Equatable {
    let documentID: UUID
    let name: String
    /// Full path, or "" for untitled documents.
    let path: String
}

/// Panel listing every open document across both tab groups.
///
/// A normal, non-modal utility window (like ``FunctionListWindowController``):
/// one reused instance, Escape closes, Return/double-click selects.
final class DocumentListWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {

    private(set) var items: [DocumentListItem] = []

    /// Called with the chosen document's id. The main controller resolves it
    /// to its group and selects it there.
    var onSelect: ((UUID) -> Void)?

    private let tableView = DocumentListTableView()

    private static let nameColumn = NSUserInterfaceItemIdentifier("name")
    private static let pathColumn = NSUserInterfaceItemIdentifier("path")

    convenience init() {
        let window = DocumentListWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 320),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Document List"
        window.minSize = NSSize(width: 320, height: 160)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
    }

    // MARK: - Content

    /// Replaces the listed documents. Reloads the table and shows an empty
    /// hint when there is nothing open.
    func update(items: [DocumentListItem]) {
        self.items = items
        tableView.reloadData()
    }

    /// Selects the document for `row`. Double-click and Return both land here;
    /// an out-of-range row (such as the empty hint) is ignored.
    func activateRow(_ row: Int) {
        guard items.indices.contains(row) else { return }
        onSelect?(items[row].documentID)
    }

    /// Gives the table keyboard focus when the panel is ordered front, so
    /// Return selects and Escape closes without an extra click.
    func focusTable() {
        window?.makeFirstResponder(tableView)
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        focusTable()
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        let scroll = NSScrollView(frame: content.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let nameColumn = NSTableColumn(identifier: Self.nameColumn)
        nameColumn.title = "Name"
        nameColumn.width = 180
        nameColumn.minWidth = 100
        tableView.addTableColumn(nameColumn)

        let pathColumn = NSTableColumn(identifier: Self.pathColumn)
        pathColumn.title = "Path"
        pathColumn.width = 320
        pathColumn.minWidth = 120
        tableView.addTableColumn(pathColumn)

        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.allowsColumnReordering = false
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.rowHeight = 18
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(activateClickedRow)
        tableView.onActivateRow = { [weak self] row in
            self?.activateRow(row)
        }
        tableView.onCancel = { [weak self] in
            self?.window?.close()
        }

        scroll.documentView = tableView
        content.addSubview(scroll)
    }

    @objc private func activateClickedRow() {
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        activateRow(row)
    }

    private func makeCell(_ text: String, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = color
        label.toolTip = text.isEmpty ? nil : text
        return label
    }
}

// MARK: - Table content

extension DocumentListWindowController {

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.isEmpty ? 1 : items.count
    }

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier else { return nil }

        guard items.indices.contains(row) else {
            guard identifier == Self.nameColumn else { return nil }
            return makeCell("No documents open", color: .secondaryLabelColor)
        }

        let item = items[row]
        switch identifier {
        case Self.nameColumn:
            return makeCell(item.name)
        case Self.pathColumn:
            return makeCell(item.path)
        default:
            return nil
        }
    }
}

// MARK: - Window / table keyboard behaviour

/// Escape closes the panel from any focus position in the window.
private final class DocumentListWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

/// Table subclass that turns Return into "select document" and Escape into
/// "close panel". `cancelOperation` alone is not enough while the table has
/// focus, because NSTableView consumes the Escape key event.
private final class DocumentListTableView: NSTableView {

    var onActivateRow: ((Int) -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Escape
            onCancel?()
        case 36, 76: // Return, keypad Enter
            onActivateRow?(selectedRow)
        default:
            super.keyDown(with: event)
        }
    }
}
