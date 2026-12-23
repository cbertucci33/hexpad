import AppKit
import HexpadKit

/// JSON outline panel for the selected JSON document.
///
/// The window is a non-modal utility window so the document stays interactive
/// while the tree is open. Rows come from ``JSONTreeModel.parse(_:)``; this
/// controller only renders the parsed tree and reports the selected node range.
final class JSONTreeWindowController: NSWindowController, NSOutlineViewDataSource, NSOutlineViewDelegate {

    /// Called when a row is selected. The owner navigates the editor to the range.
    var onSelectRange: ((NSRange) -> Void)?

    private final class NodeBox: NSObject {
        let node: JSONTreeNode

        init(node: JSONTreeNode) {
            self.node = node
        }
    }

    private static let keyColumn = NSUserInterfaceItemIdentifier("key")
    private static let valueColumn = NSUserInterfaceItemIdentifier("value")

    private let outlineView = NSOutlineView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var rootBox: NodeBox?

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 480),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "JSON Tree"
        window.minSize = NSSize(width: 260, height: 180)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
    }

    // MARK: - Content

    /// Rebuilds the tree from `document`, or clears it when there is no JSON document.
    func update(document: DocumentModel?) {
        guard let document, document.language == Language.json.rawValue else {
            clear(message: "")
            return
        }

        let result = JSONTreeModel.parse(document.text)
        switch result.status {
        case .tooLarge:
            clear(message: "JSON is too large.")
            return
        case .invalid(let message, let line, let column):
            clear(message: invalidMessage(message: message, line: line, column: column))
            return
        case .valid:
            break
        }

        guard let root = result.root else {
            clear(message: "")
            return
        }

        rootBox = NodeBox(node: root)
        outlineView.reloadData()
        outlineView.expandItem(rootBox, expandChildren: false)
        statusLabel.stringValue = result.isTruncated ? "Tree truncated." : ""
        statusLabel.isHidden = statusLabel.stringValue.isEmpty
    }

    /// Closes the panel window.
    func closePanel() {
        window?.close()
    }

    // MARK: - NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let box = item as? NodeBox else {
            return rootBox == nil ? 0 : 1
        }
        return box.node.children.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let box = item as? NodeBox else {
            guard let rootBox else { return NSObject() }
            return rootBox
        }
        return NodeBox(node: box.node.children[index])
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let box = item as? NodeBox else { return false }
        return !box.node.children.isEmpty
    }

    // MARK: - NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let box = item as? NodeBox, let identifier = tableColumn?.identifier else { return nil }
        let text: String
        if identifier == Self.keyColumn {
            text = box.node.label
        } else {
            text = valueText(for: box.node)
        }
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        field.lineBreakMode = .byTruncatingTail
        field.textColor = .labelColor
        return field
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        let row = outlineView.selectedRow
        guard row >= 0, let box = outlineView.item(atRow: row) as? NodeBox else { return }
        onSelectRange?(box.node.range)
    }

    // MARK: - Private

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let keyColumn = NSTableColumn(identifier: Self.keyColumn)
        keyColumn.title = "Key"
        keyColumn.width = 160
        keyColumn.minWidth = 80
        outlineView.addTableColumn(keyColumn)

        let valueColumn = NSTableColumn(identifier: Self.valueColumn)
        valueColumn.title = "Value"
        valueColumn.width = 180
        valueColumn.minWidth = 80
        outlineView.addTableColumn(valueColumn)

        outlineView.outlineTableColumn = keyColumn
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.allowsMultipleSelection = false
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.rowHeight = 18
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.headerView = NSTableHeaderView()

        scroll.documentView = outlineView

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true

        content.addSubview(scroll)
        content.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -4),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            statusLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6)
        ])
    }

    private func clear(message: String) {
        rootBox = nil
        outlineView.reloadData()
        statusLabel.stringValue = message
        statusLabel.isHidden = message.isEmpty
    }

    private func invalidMessage(message: String, line: Int?, column: Int?) -> String {
        if let line, let column {
            return "Invalid JSON at line \(line), column \(column): \(message)"
        }
        return "Invalid JSON: \(message)"
    }

    private func valueText(for node: JSONTreeNode) -> String {
        switch node.kind {
        case .object:
            return "{\(node.children.count)}"
        case .array:
            return "[\(node.children.count)]"
        case .string, .number, .bool, .null:
            return node.text
        }
    }
}
