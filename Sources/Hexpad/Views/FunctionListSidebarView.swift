import AppKit
import HexpadKit

/// Docked Function List shown on the left edge of the main window.
///
/// The floating panel and this sidebar render the same ``FunctionListModel``;
/// the sidebar uses an outline view so a type or heading is a disclosure row
/// with its descendants underneath. It owns no navigation policy: selecting a
/// row hands the symbol to `onSelectSymbol`, which the main controller routes
/// through the same `navigateToSymbol` path the floating panel uses.
final class FunctionListSidebarView: NSView {

    /// Width reserved in `MainWindowController.updateLayout()`. Fixed for now;
    /// a draggable divider is a later refinement.
    static let preferredWidth: CGFloat = 280

    /// Called with the selected symbol.
    var onSelectSymbol: ((FunctionSymbol) -> Void)?

    /// Called when the header's close button is clicked.
    var onClose: (() -> Void)?

    /// Last model rendered, exposed read-only so tests can inspect the tree
    /// without reaching into the outline view.
    private(set) var model: FunctionListModel?

    /// One outline item per symbol. A class box is required because
    /// `NSOutlineView` tracks items by identity and `FunctionSymbol` is a
    /// value type: a fresh box per data-source call would lose expansion.
    private final class Node {
        let symbol: FunctionSymbol
        let children: [Node]

        init(_ symbol: FunctionSymbol) {
            self.symbol = symbol
            self.children = symbol.children.map(Node.init)
        }
    }

    private let headerLabel = NSTextField(labelWithString: "Function List")
    private let closeButton = NSButton()
    private let outlineView = NSOutlineView()
    private let scrollView = NSScrollView()
    private let separatorView = NSView()
    private let emptyLabel = NSTextField(labelWithString: "")

    private var roots: [Node] = []

    private var hasDocument = false
    private var language: Language = .plain
    private var hasSymbolMetadata = false

    /// Identity of the last build, matching the floating panel's cache so a
    /// refresh for an unchanged buffer does not rerun the regex pass.
    private var lastDocumentID: UUID?
    private var lastRevision: Int?
    private var lastLanguageName: String?

    private static let nameColumn = NSUserInterfaceItemIdentifier("functionList.name")
    private static let kindColumn = NSUserInterfaceItemIdentifier("functionList.kind")
    private static let headerHeight: CGFloat = 30

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        buildUI()
        refreshChromeColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshChromeColors()
    }

    private func refreshChromeColors() {
        layer?.backgroundColor = ChromeColor.cgColor(.controlBackgroundColor,
                                                     for: effectiveAppearance)
        separatorView.layer?.backgroundColor = ChromeColor.cgColor(.separatorColor,
                                                                   for: effectiveAppearance)
    }

    // MARK: - Content

    /// Rebuilds the outline from `document`, or clears it when there is none.
    func update(document: DocumentModel?) {
        guard let document else {
            model = nil
            roots = []
            hasDocument = false
            language = .plain
            hasSymbolMetadata = false
            lastDocumentID = nil
            lastRevision = nil
            lastLanguageName = nil
            outlineView.reloadData()
            updateEmptyState()
            return
        }

        let languageName = document.language
        if lastDocumentID == document.id,
           lastRevision == document.textRevision,
           lastLanguageName == languageName {
            return
        }

        lastDocumentID = document.id
        lastRevision = document.textRevision
        lastLanguageName = languageName
        hasDocument = true

        let currentLanguage = Language(rawValue: languageName) ?? .plain
        language = currentLanguage
        let hasCustomRules = !(FunctionListDefinitions.load().rules(forLanguage: languageName)?.isEmpty ?? true)
        let hasBuiltInSymbols = !(LexerDefinitions.definition(for: currentLanguage)?.symbols?.isEmpty ?? true)
        hasSymbolMetadata = hasCustomRules || hasBuiltInSymbols

        let model = FunctionListModel(text: document.text, languageName: languageName)
        self.model = model
        roots = model.roots.map(Node.init)
        outlineView.reloadData()
        // Open with the hierarchy visible: the class row alone is not the
        // point of the outline.
        outlineView.expandItem(nil, expandChildren: true)
        updateEmptyState()
    }

    private var hintText: String {
        guard hasDocument else { return "No document open" }
        guard hasSymbolMetadata else {
            return "\(language.rawValue) has no function-list symbols"
        }
        return "No symbols found in this document"
    }

    private func updateEmptyState() {
        emptyLabel.stringValue = roots.isEmpty ? hintText : ""
        emptyLabel.isHidden = !roots.isEmpty
    }

    // MARK: - UI

    private func buildUI() {
        headerLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        headerLabel.textColor = .secondaryLabelColor
        headerLabel.lineBreakMode = .byTruncatingTail
        addSubview(headerLabel)

        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark",
                                    accessibilityDescription: "Close Function List")
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        addSubview(closeButton)

        let nameColumn = NSTableColumn(identifier: Self.nameColumn)
        nameColumn.title = "Name"
        nameColumn.width = 190
        nameColumn.minWidth = 110
        outlineView.addTableColumn(nameColumn)
        outlineView.outlineTableColumn = nameColumn

        let kindColumn = NSTableColumn(identifier: Self.kindColumn)
        kindColumn.title = "Kind"
        kindColumn.width = 64
        kindColumn.minWidth = 48
        outlineView.addTableColumn(kindColumn)

        outlineView.headerView = nil
        outlineView.rowHeight = 20
        outlineView.usesAlternatingRowBackgroundColors = false
        outlineView.allowsMultipleSelection = false
        outlineView.allowsEmptySelection = true
        outlineView.allowsColumnReordering = false
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.backgroundColor = .controlBackgroundColor
        outlineView.dataSource = self
        outlineView.delegate = self

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        outlineView.autoresizingMask = [.width]
        scrollView.documentView = outlineView
        addSubview(scrollView)

        emptyLabel.font = NSFont.systemFont(ofSize: 11)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.lineBreakMode = .byTruncatingTail
        addSubview(emptyLabel)

        separatorView.wantsLayer = true
        addSubview(separatorView)
    }

    @objc private func closeClicked() {
        onClose?()
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height

        headerLabel.frame = NSRect(x: 10,
                                   y: height - Self.headerHeight + 6,
                                   width: max(0, width - 44),
                                   height: 18)
        closeButton.frame = NSRect(x: width - 26,
                                   y: height - Self.headerHeight + 5,
                                   width: 18,
                                   height: 18)
        scrollView.frame = NSRect(x: 0,
                                  y: 0,
                                  width: width,
                                  height: max(0, height - Self.headerHeight))
        emptyLabel.frame = NSRect(x: 10,
                                  y: max(0, height - Self.headerHeight - 24),
                                  width: max(0, width - 20),
                                  height: 16)
        separatorView.frame = NSRect(x: width - 1, y: 0, width: 1, height: height)
    }
}

// MARK: - Outline content

extension FunctionListSidebarView: NSOutlineViewDataSource, NSOutlineViewDelegate {

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Node)?.children.count ?? roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Node)?.children[index] ?? roots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !((item as? Node)?.children.isEmpty ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView,
                     viewFor tableColumn: NSTableColumn?,
                     item: Any) -> NSView? {
        guard let node = item as? Node, let identifier = tableColumn?.identifier else {
            return nil
        }

        let cell: NSTableCellView
        if let reused = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let label = NSTextField(labelWithString: "")
            label.font = NSFont.systemFont(ofSize: 11)
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }

        if identifier == Self.kindColumn {
            cell.textField?.stringValue = node.symbol.kind.rawValue.capitalized
            cell.textField?.textColor = .secondaryLabelColor
            cell.textField?.alignment = .left
        } else {
            cell.textField?.stringValue = node.symbol.name
            cell.textField?.textColor = .labelColor
            cell.textField?.alignment = .left
        }
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        let row = outlineView.selectedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? Node else { return }
        onSelectSymbol?(node.symbol)
    }
}
