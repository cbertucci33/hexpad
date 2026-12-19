import AppKit
import HexpadKit

/// Borderless floating completion popup.
///
/// The panel never becomes key (see `WordCompletionPanel`), so the editor
/// text view stays first responder and keeps receiving every keystroke;
/// arrow/Tab/Return/Escape are routed through the editor's
/// `textView(_:doCommandBy:)` instead. Clicks still land on the table, so a
/// double-click can accept a candidate via `onAccept`.
final class WordCompletionPopupController: NSWindowController,
                                            NSTableViewDataSource,
                                            NSTableViewDelegate {

    /// Double-click acceptance. The owner performs the edit and dismisses.
    var onAccept: ((String) -> Void)?

    private var storedItems: [String] = []
    private var storedSelectedIndex = 0
    private var isSyncingSelection = false

    /// Candidate strings, capped at `WordCompletionModel.defaultLimit`.
    /// Setting them reloads the table and clamps the selection.
    var items: [String] {
        get { storedItems }
        set {
            storedItems = Array(newValue.prefix(WordCompletionModel.defaultLimit))
            if storedItems.isEmpty {
                storedSelectedIndex = 0
            } else {
                storedSelectedIndex = min(max(storedSelectedIndex, 0), storedItems.count - 1)
            }
            tableView.reloadData()
            syncTableSelection()
        }
    }

    /// Highlighted row, clamped to the item bounds.
    var selectedIndex: Int {
        get { storedSelectedIndex }
        set {
            if storedItems.isEmpty {
                storedSelectedIndex = 0
            } else {
                storedSelectedIndex = min(max(newValue, 0), storedItems.count - 1)
            }
            syncTableSelection()
        }
    }

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    private let tableView = NSTableView()
    private static let cellIdentifier = NSUserInterfaceItemIdentifier("WordCompletionCell")
    private static let rowHeight: CGFloat = 24
    private static let verticalPadding: CGFloat = 8

    convenience init() {
        let panel = WordCompletionPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 120),
                                        styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered,
                                        defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        self.init(window: panel)
        buildUI()
    }

    // MARK: - Presentation

    /// Positions the panel with its top edge at `screenPoint` (just below the
    /// caret), ordered front without taking key status.
    func show(items newItems: [String], at screenPoint: NSPoint, in parent: NSWindow) {
        items = newItems
        storedSelectedIndex = 0
        syncTableSelection()
        guard !storedItems.isEmpty, let panel = window as? NSPanel else { return }

        let size = fittedSize
        panel.setFrame(NSRect(origin: clampedOrigin(size: size,
                                                     topLeftAt: screenPoint),
                              size: size),
                       display: true)
        panel.orderFront(nil)
    }

    /// Replaces the candidates of an already-visible popup, keeping the
    /// panel's top edge anchored and the (clamped) selection.
    func update(items newItems: [String]) {
        guard !newItems.isEmpty else {
            dismiss()
            return
        }
        let topY = window?.frame.maxY ?? 0
        let leftX = window?.frame.minX ?? 0
        items = newItems
        guard isVisible, let panel = window as? NSPanel else { return }

        let size = fittedSize
        panel.setFrame(NSRect(origin: clampedOrigin(size: size,
                                                     topLeftAt: NSPoint(x: leftX, y: topY)),
                              size: size),
                       display: true)
    }

    func dismiss() {
        window?.orderOut(nil)
    }

    /// Moves the highlight by `delta`, clamped to the candidate bounds.
    func moveSelection(by delta: Int) {
        guard !storedItems.isEmpty else { return }
        selectedIndex = storedSelectedIndex + delta
    }

    // MARK: - Sizing / placement

    private var fittedSize: NSSize {
        let font = NSFont.systemFont(ofSize: 13)
        var width: CGFloat = 180
        for item in storedItems {
            let measured = (item as NSString)
                .size(withAttributes: [.font: font]).width + 32
            width = max(width, measured)
        }
        width = min(max(width, 180), 340)
        let height = CGFloat(storedItems.count) * Self.rowHeight + Self.verticalPadding
        return NSSize(width: width, height: height)
    }

    /// Origin that puts the panel's top-left corner at `topLeft`, clamped to
    /// the visible frame of the screen containing the point (or above the
    /// caret when there is no room below it).
    private func clampedOrigin(size: NSSize, topLeftAt topLeft: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(topLeft) }
            ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            return NSPoint(x: topLeft.x, y: topLeft.y - size.height)
        }

        var origin = NSPoint(x: topLeft.x, y: topLeft.y - size.height)

        if size.width >= visibleFrame.width {
            origin.x = visibleFrame.minX
        } else {
            origin.x = min(max(origin.x, visibleFrame.minX),
                           visibleFrame.maxX - size.width)
        }

        if origin.y < visibleFrame.minY {
            // Not enough room below: sit above the point (roughly one line
            // above it for the caret a caller anchored to).
            origin.y = min(topLeft.y + 20, visibleFrame.maxY - size.height)
        }
        if origin.y + size.height > visibleFrame.maxY {
            origin.y = visibleFrame.maxY - size.height
        }
        origin.y = max(origin.y, visibleFrame.minY)
        return origin
    }

    private func syncTableSelection() {
        guard storedItems.indices.contains(storedSelectedIndex) else {
            if tableView.selectedRow >= 0 {
                isSyncingSelection = true
                tableView.deselectAll(nil)
                isSyncingSelection = false
            }
            return
        }
        isSyncingSelection = true
        tableView.selectRowIndexes(IndexSet(integer: storedSelectedIndex),
                                   byExtendingSelection: false)
        tableView.scrollRowToVisible(storedSelectedIndex)
        isSyncingSelection = false
    }

    // MARK: - UI

    private func buildUI() {
        guard let panel = window else { return }
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        root.layer?.cornerRadius = 8
        root.layer?.borderWidth = 0.5
        root.layer?.borderColor = NSColor.separatorColor.cgColor
        root.layer?.masksToBounds = true
        panel.contentView = root

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("word"))
        column.width = 200
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.headerView = nil
        tableView.rowHeight = Self.rowHeight
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(tableDoubleClicked)

        let scrollView = NSScrollView(frame: NSRect(x: 4, y: 4, width: 192, height: 112))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = tableView
        root.addSubview(scrollView)
    }

    @objc private func tableDoubleClicked() {
        let row = tableView.clickedRow
        guard row >= 0, storedItems.indices.contains(row) else { return }
        storedSelectedIndex = row
        syncTableSelection()
        let accepted = storedItems[row]
        dismiss()
        onAccept?(accepted)
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        storedItems.count
    }

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        guard storedItems.indices.contains(row) else { return nil }
        let cell = (tableView.makeView(withIdentifier: Self.cellIdentifier, owner: self)
            as? WordCompletionCellView) ?? {
                let view = WordCompletionCellView()
                view.identifier = Self.cellIdentifier
                return view
            }()
        cell.frame = NSRect(x: 0, y: 0, width: max(1, tableView.bounds.width),
                            height: Self.rowHeight)
        cell.configure(with: storedItems[row])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        WordCompletionRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncingSelection else { return }
        let row = tableView.selectedRow
        if row >= 0 { storedSelectedIndex = row }
    }
}

/// A borderless panel that refuses key/main status, so showing it never
/// steals first responder from the editor.
private final class WordCompletionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class WordCompletionCellView: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        label.font = NSFont.systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.usesSingleLineMode = true
        label.cell?.truncatesLastVisibleLine = true
        addSubview(label)
    }

    func configure(with word: String) {
        label.stringValue = word
        needsLayout = true
    }

    override func layout() {
        super.layout()
        label.frame = NSRect(x: 10, y: 3, width: max(10, bounds.width - 20),
                             height: bounds.height - 6)
    }
}

private final class WordCompletionRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let rect = bounds.insetBy(dx: 4, dy: 1)
        NSColor.selectedContentBackgroundColor.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
    }
}
