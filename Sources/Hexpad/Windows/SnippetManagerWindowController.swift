import AppKit
import HexpadKit

/// Tools > Snippets…: a non-modal utility window for managing the snippets
/// stored by ``SnippetStore``.
///
/// The table lists each snippet's title. Selecting a row fills the title,
/// trigger and body fields below it; New clears them, Save validates and
/// writes the whole list back to the store, and Delete removes the selected
/// entry.
final class SnippetManagerWindowController: NSWindowController,
                                           NSTableViewDataSource,
                                           NSTableViewDelegate {

    /// Called after a save or delete has changed the stored snippets.
    var onChanged: (() -> Void)?

    private(set) var snippets: [Snippet] = []

    let tableView = NSTableView()
    let titleField = NSTextField()
    let triggerField = NSTextField()
    let bodyTextView = NSTextView()
    let statusLabel = NSTextField(labelWithString: "")
    let newButton = NSButton(title: "New", target: nil, action: nil)
    let saveButton = NSButton(title: "Save", target: nil, action: nil)
    let deleteButton = NSButton(title: "Delete", target: nil, action: nil)

    private static let titleColumn = NSUserInterfaceItemIdentifier("title")

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "Snippets"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
    }

    // MARK: - Store actions

    /// Loads every saved snippet into the list.
    func reloadFromStore() {
        snippets = SnippetStore.load()
        tableView.reloadData()
    }

    /// Validates the current field values and saves them.
    ///
    /// A snippet with the same title is replaced; otherwise it is appended.
    /// Validation and write errors are reported in the status label.
    func saveSnippet() {
        let snippet = Snippet(title: titleField.stringValue,
                              trigger: triggerField.stringValue,
                              body: bodyTextView.string)
        if let message = SnippetStore.validate(snippet) {
            setStatus(message)
            return
        }

        var updated = SnippetStore.load()
        if let index = updated.firstIndex(where: { $0.title == snippet.title }) {
            updated[index] = snippet
        } else {
            updated.append(snippet)
        }

        do {
            try SnippetStore.save(updated)
        } catch {
            setStatus(message(for: error))
            return
        }

        setStatus("Saved")
        reloadFromStore()
        onChanged?()
    }

    /// Removes the selected snippet and saves the remaining list.
    func deleteSnippet() {
        let row = tableView.selectedRow
        guard snippets.indices.contains(row) else {
            setStatus("Select a snippet to delete.")
            return
        }

        let title = snippets[row].title
        var updated = SnippetStore.load()
        if let index = updated.firstIndex(where: { $0.title == title }) {
            updated.remove(at: index)
        }

        do {
            try SnippetStore.save(updated)
        } catch {
            setStatus(message(for: error))
            return
        }

        setStatus("")
        reloadFromStore()
        onChanged?()
    }

    /// Clears the fields so the next Save starts a new snippet.
    func newSnippet() {
        titleField.stringValue = ""
        triggerField.stringValue = ""
        bodyTextView.string = ""
        tableView.deselectAll(nil)
        setStatus("")
    }

    /// Closes the manager window.
    func closePanel() {
        window?.close()
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        snippets.count
    }

    func tableView(_ tableView: NSTableView,
                   objectValueFor tableColumn: NSTableColumn?,
                   row: Int) -> Any? {
        guard snippets.indices.contains(row) else { return nil }
        return snippets[row].title
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        guard tableColumn?.identifier == Self.titleColumn,
              snippets.indices.contains(row) else { return nil }
        let field = NSTextField(labelWithString: snippets[row].title)
        field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        guard snippets.indices.contains(row) else { return }
        let snippet = snippets[row]
        titleField.stringValue = snippet.title
        triggerField.stringValue = snippet.trigger
        bodyTextView.string = snippet.body
    }

    // MARK: - UI

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let listScroll = makeListScroll()
        configureFields()

        let bodyScroll = NSScrollView()
        bodyScroll.translatesAutoresizingMaskIntoConstraints = false
        bodyScroll.hasVerticalScroller = true
        bodyScroll.autohidesScrollers = true
        bodyScroll.borderType = .bezelBorder
        configureBodyTextView()
        bodyScroll.documentView = bodyTextView

        let buttonRow = makeButtonRow()

        content.addSubview(listScroll)
        content.addSubview(titleField)
        content.addSubview(triggerField)
        content.addSubview(bodyScroll)
        content.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            listScroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            listScroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            listScroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            listScroll.heightAnchor.constraint(equalToConstant: 120),

            titleField.topAnchor.constraint(equalTo: listScroll.bottomAnchor, constant: 8),
            titleField.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor),
            titleField.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor),

            triggerField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 6),
            triggerField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            triggerField.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),

            bodyScroll.topAnchor.constraint(equalTo: triggerField.bottomAnchor, constant: 6),
            bodyScroll.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            bodyScroll.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            bodyScroll.bottomAnchor.constraint(equalTo: buttonRow.topAnchor, constant: -8),

            buttonRow.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            buttonRow.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            buttonRow.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])
    }

    private func makeListScroll() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        let column = NSTableColumn(identifier: Self.titleColumn)
        column.title = "Snippet"
        column.width = 400
        tableView.addTableColumn(column)
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.headerView = nil
        tableView.rowHeight = 18
        tableView.dataSource = self
        tableView.delegate = self
        scroll.documentView = tableView
        return scroll
    }

    private func configureFields() {
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.placeholderString = "Title"

        triggerField.translatesAutoresizingMaskIntoConstraints = false
        triggerField.placeholderString = "Trigger"
    }

    private func configureBodyTextView() {
        bodyTextView.frame = NSRect(x: 0, y: 0, width: 420, height: 160)
        bodyTextView.minSize = NSSize(width: 0, height: 0)
        bodyTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                      height: CGFloat.greatestFiniteMagnitude)
        bodyTextView.isRichText = false
        bodyTextView.isAutomaticQuoteSubstitutionEnabled = false
        bodyTextView.isAutomaticDashSubstitutionEnabled = false
        bodyTextView.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize,
                                                       weight: .regular)
        bodyTextView.autoresizingMask = [.width]
        bodyTextView.isVerticallyResizable = true
        bodyTextView.isHorizontallyResizable = false
        bodyTextView.textContainerInset = NSSize(width: 4, height: 4)
        bodyTextView.textContainer?.widthTracksTextView = true
    }

    private func makeButtonRow() -> NSStackView {
        newButton.target = self
        newButton.action = #selector(newSnippetClicked(_:))
        saveButton.target = self
        saveButton.action = #selector(saveSnippetClicked(_:))
        deleteButton.target = self
        deleteButton.action = #selector(deleteSnippetClicked(_:))

        statusLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [newButton, saveButton, deleteButton, statusLabel])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    // MARK: - Button actions

    @objc private func newSnippetClicked(_ sender: Any?) {
        newSnippet()
    }

    @objc private func saveSnippetClicked(_ sender: Any?) {
        saveSnippet()
    }

    @objc private func deleteSnippetClicked(_ sender: Any?) {
        deleteSnippet()
    }

    // MARK: - Private

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.isHidden = text.isEmpty
    }

    private func message(for error: Error) -> String {
        if let storeError = error as? SnippetStoreError {
            switch storeError {
            case .tooManySnippets(let count, let max):
                return "Too many snippets (\(count)); the limit is \(max)."
            }
        }
        return error.localizedDescription
    }
}
