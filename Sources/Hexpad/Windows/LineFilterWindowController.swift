import AppKit
import HexpadKit

/// Multi-term search panel for the selected document.
///
/// The window is a non-modal utility window (like ``JSONTreeWindowController``):
/// one reused instance per main window. Matching lives in ``MultiTermSearch``;
/// this controller owns the query controls, the debounce, and the results
/// table, and reports the chosen line back to the main window.
final class LineFilterWindowController: NSWindowController,
                                        NSTextFieldDelegate,
                                        NSTableViewDataSource,
                                        NSTableViewDelegate {

    /// Called with the 1-based line of the selected result row.
    var onSelectLine: ((Int) -> Void)?

    let queryField = NSTextField()
    let caseSensitiveCheckbox = NSButton(checkboxWithTitle: "Case sensitive",
                                        target: nil,
                                        action: nil)
    let resultsTable = NSTableView()
    let statusLabel = NSTextField(labelWithString: "")

    private static let lineColumn = NSUserInterfaceItemIdentifier("line")
    private static let textColumn = NSUserInterfaceItemIdentifier("text")

    /// Text of the document the query runs against, kept so a row's text can be
    /// sliced out of it by range without holding the document itself.
    private var documentText = ""

    /// Matching lines from the last completed filter, in document order.
    private(set) var matches: [LineMatch] = []

    /// Pending 150 ms query debounce. Cancelled by a newer keystroke, a
    /// document update, or an immediate filter.
    private var filterWorkItem: DispatchWorkItem?

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "Line Filter"
        window.minSize = NSSize(width: 360, height: 220)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
    }

    // MARK: - Content

    /// Retargets the panel at `document`. The stored text is searched again
    /// only when a query is already typed, so an empty panel stays empty.
    func update(document: DocumentModel?) {
        documentText = document?.text ?? ""
        guard !trimmedQuery.isEmpty else { return }
        applyFilter()
    }

    /// Closes the panel without tearing the controller down, so the next
    /// command reuses the same window.
    func closePanel() {
        filterWorkItem?.cancel()
        filterWorkItem = nil
        window?.close()
    }

    /// Runs the current query immediately and refreshes the table and status.
    /// Called by the debounce, by the case-sensitivity toggle, and whenever the
    /// document changes.
    func applyFilter() {
        filterWorkItem?.cancel()
        filterWorkItem = nil

        let query = queryField.stringValue
        guard !trimmedQuery.isEmpty else {
            matches = []
            resultsTable.reloadData()
            setStatus("")
            return
        }

        switch MultiTermSearch.parse(query) {
        case .failure:
            matches = []
            setStatus("Invalid query")
        case .success:
            matches = MultiTermSearch.filterLines(
                in: documentText,
                query: query,
                caseSensitive: caseSensitiveCheckbox.state == .on
            )
            setStatus("\(matches.count) lines")
        }
        resultsTable.reloadData()
    }

    /// Reports the 1-based line for `row`, ignoring an out-of-range row. The
    /// table selection and tests share this path.
    func activateRow(_ row: Int) {
        guard matches.indices.contains(row) else { return }
        onSelectLine?(matches[row].line)
    }

    private var trimmedQuery: String {
        queryField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func scheduleFilter() {
        filterWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.applyFilter()
        }
        filterWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.isHidden = text.isEmpty
    }

    /// The match's line content from the stored document text. ``LineMatch``
    /// ranges are UTF-16 offsets produced by ``LineIndex``, so an NSString
    /// slice is exact even with emoji or composed characters in the line.
    private func lineText(for match: LineMatch) -> String {
        let nsText = documentText as NSString
        guard match.range.location != NSNotFound,
              match.range.location <= nsText.length else { return "" }
        let length = min(match.range.length, nsText.length - match.range.location)
        return nsText.substring(with: NSRange(location: match.range.location, length: length))
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextField) === queryField else { return }
        scheduleFilter()
    }

    @objc private func caseSensitivityToggled(_ sender: Any?) {
        applyFilter()
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        matches.count
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard matches.indices.contains(row), let identifier = tableColumn?.identifier else {
            return nil
        }
        let match = matches[row]
        let text: String
        switch identifier {
        case Self.lineColumn:
            text = "\(match.line)"
        case Self.textColumn:
            text = lineText(for: match)
        default:
            return nil
        }

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize,
                                                weight: .regular)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = .labelColor
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        activateRow(resultsTable.selectedRow)
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let content = window.contentView else { return }
        let scrollView = buildResultsTable()
        buildQueryControls(in: content)
        buildStatusLabel(in: content)
        content.addSubview(scrollView)
        activateLayout(in: content, scrollView: scrollView)
    }

    private func buildQueryControls(in content: NSView) {
        queryField.placeholderString = "Search terms"
        queryField.delegate = self
        queryField.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(queryField)

        caseSensitiveCheckbox.target = self
        caseSensitiveCheckbox.action = #selector(caseSensitivityToggled(_:))
        caseSensitiveCheckbox.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(caseSensitiveCheckbox)
    }

    private func buildStatusLabel(in content: NSView) {
        statusLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusLabel)
    }

    /// The two-column results table inside its scroll view.
    private func buildResultsTable() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        let lineColumn = NSTableColumn(identifier: Self.lineColumn)
        lineColumn.title = "Line"
        lineColumn.width = 60
        lineColumn.minWidth = 44
        resultsTable.addTableColumn(lineColumn)

        let textColumn = NSTableColumn(identifier: Self.textColumn)
        textColumn.title = "Text"
        textColumn.width = 440
        textColumn.minWidth = 120
        resultsTable.addTableColumn(textColumn)

        resultsTable.usesAlternatingRowBackgroundColors = true
        resultsTable.allowsMultipleSelection = false
        resultsTable.allowsColumnReordering = false
        resultsTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        resultsTable.rowHeight = 18
        resultsTable.headerView = NSTableHeaderView()
        resultsTable.dataSource = self
        resultsTable.delegate = self
        scroll.documentView = resultsTable
        return scroll
    }

    private func activateLayout(in content: NSView, scrollView: NSScrollView) {
        NSLayoutConstraint.activate([
            queryField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            queryField.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            queryField.trailingAnchor.constraint(equalTo: caseSensitiveCheckbox.leadingAnchor,
                                                constant: -8),
            caseSensitiveCheckbox.trailingAnchor.constraint(equalTo: content.trailingAnchor,
                                                           constant: -12),
            caseSensitiveCheckbox.centerYAnchor.constraint(equalTo: queryField.centerYAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scrollView.topAnchor.constraint(equalTo: queryField.bottomAnchor, constant: 8),
            scrollView.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -6),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8)
        ])
    }
}
