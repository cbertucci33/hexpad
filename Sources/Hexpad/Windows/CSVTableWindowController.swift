import AppKit
import HexpadKit

/// CSV/TSV table panel for the selected delimited document.
///
/// The window is a non-modal utility window so the document stays interactive
/// while the table is open. Rows come from ``CSVTableModel/parse(_:delimiter:)``;
/// this controller only renders the bounded result and reports the source line
/// of the selected row.
final class CSVTableWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {

    /// Called when a row is selected. The owner reveals that source line.
    var onSelectLine: ((Int) -> Void)?

    private static let columnIdentifierPrefix = "column-"
    private static let cellIdentifier = NSUserInterfaceItemIdentifier("cell")

    private let tableView = NSTableView()
    private let headerCheckbox = NSButton(checkboxWithTitle: "First row is header",
                                         target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")

    private var result: CSVTableResult?
    private var displayedRows: [[String]] = []
    private var displayedRowStartLines: [Int] = []

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "CSV Table"
        window.minSize = NSSize(width: 360, height: 200)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
    }

    // MARK: - Content

    /// Rebuilds the table from `document`, or clears it when the document is
    /// not a CSV/TSV file.
    func update(document: DocumentModel?) {
        guard let document,
              let delimiter = delimiter(for: document.filePath?.pathExtension) else {
            apply(nil)
            return
        }
        apply(CSVTableModel.parse(document.text, delimiter: delimiter))
    }

    /// Closes the panel window.
    func closePanel() {
        window?.close()
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        displayedRows.count
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn,
              let column = columnIndex(for: tableColumn),
              displayedRows.indices.contains(row) else { return nil }

        let field: NSTextField
        if let reused = tableView.makeView(withIdentifier: Self.cellIdentifier, owner: self) as? NSTextField {
            field = reused
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = Self.cellIdentifier
            field.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize,
                                                    weight: .regular)
            field.lineBreakMode = .byTruncatingTail
            field.textColor = .labelColor
        }
        let cells = displayedRows[row]
        field.stringValue = cells.indices.contains(column) ? cells[column] : ""
        field.toolTip = field.stringValue.isEmpty ? nil : field.stringValue
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        guard displayedRowStartLines.indices.contains(row) else { return }
        onSelectLine?(displayedRowStartLines[row])
    }

    // MARK: - Private

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        headerCheckbox.translatesAutoresizingMaskIntoConstraints = false
        headerCheckbox.state = .off
        headerCheckbox.target = self
        headerCheckbox.action = #selector(headerToggled(_:))

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.allowsColumnReordering = false
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.rowHeight = 18
        tableView.headerView = NSTableHeaderView()
        tableView.dataSource = self
        tableView.delegate = self
        scroll.documentView = tableView

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true

        content.addSubview(headerCheckbox)
        content.addSubview(scroll)
        content.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            headerCheckbox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            headerCheckbox.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            headerCheckbox.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor,
                                                     constant: -8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: headerCheckbox.bottomAnchor, constant: 6),
            scroll.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -4),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            statusLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6)
        ])
    }

    @objc private func headerToggled(_ sender: Any?) {
        rebuildTable()
    }

    private func delimiter(for pathExtension: String?) -> Character? {
        switch pathExtension?.lowercased() {
        case "csv": return ","
        case "tsv": return "\t"
        default: return nil
        }
    }

    private func apply(_ result: CSVTableResult?) {
        self.result = result
        rebuildTable()
    }

    /// Rebuilds every column and reloads the rows from the stored result.
    private func rebuildTable() {
        for column in tableView.tableColumns {
            tableView.removeTableColumn(column)
        }

        guard let result else {
            displayedRows = []
            displayedRowStartLines = []
            tableView.reloadData()
            setStatus("")
            return
        }

        let usesHeader = headerCheckbox.state == .on && !result.rows.isEmpty
        let headerRow = usesHeader ? result.rows[0] : []
        let headerCount = usesHeader ? 1 : 0
        displayedRows = Array(result.rows.dropFirst(headerCount))
        displayedRowStartLines = Array(result.rowStartLines.dropFirst(headerCount))

        for index in 0..<result.columnCount {
            let column = NSTableColumn(
                identifier: NSUserInterfaceItemIdentifier(Self.columnIdentifierPrefix + "\(index)"))
            column.title = headerRow.indices.contains(index) ? headerRow[index] : "Column \(index + 1)"
            column.width = 120
            column.minWidth = 50
            tableView.addTableColumn(column)
        }

        tableView.reloadData()
        setStatus(Self.statusText(for: result))
    }

    private func columnIndex(for tableColumn: NSTableColumn) -> Int? {
        let identifier = tableColumn.identifier.rawValue
        guard identifier.hasPrefix(Self.columnIdentifierPrefix) else { return nil }
        return Int(identifier.dropFirst(Self.columnIdentifierPrefix.count))
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.isHidden = text.isEmpty
    }

    static func statusText(for result: CSVTableResult) -> String {
        var parts: [String] = []
        if result.isRowTruncated { parts.append("Rows truncated") }
        if result.isColumnTruncated { parts.append("Columns truncated") }
        if result.isCellTruncated { parts.append("Cell truncated") }
        if result.isSourceTooLarge { parts.append("Source too large") }
        if result.isQuoteUnterminated { parts.append("Unterminated quote") }
        return parts.joined(separator: " · ")
    }
}
