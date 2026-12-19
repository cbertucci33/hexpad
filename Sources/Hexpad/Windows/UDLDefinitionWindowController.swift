import AppKit
import HexpadKit
import UniformTypeIdentifiers

extension Notification.Name {
    /// Posted after a user-defined language is saved, renamed, removed, or
    /// imported, so the Language menu can rebuild its UDL entries.
    static let hexpadUDLListDidChange = Notification.Name("HexpadUDLListDidChange")
}

/// Notepad++-style "Define Your Language" dialog.
///
/// The left list shows every UDL the app can see; the tabbed editor on the
/// right edits one definition at a time. Saving goes through
/// ``UserDefineLangStore``, so the dialog never touches the XML file directly.
/// The window is retained by the app delegate and reloads when reopened.
final class UDLDefinitionWindowController: NSWindowController {

    // MARK: - State

    private var languages: [UserDefineLang] = []
    /// Name the currently loaded definition had on disk. Nil while editing a
    /// new language; a changed name on Save acts as a rename.
    private var editingOriginalName: String?
    /// Fields the dialog does not edit are carried across a save so editing a
    /// language never drops them.
    private var preservedEscape: String?
    private var preservedFolderRules = UserDefineLang.FolderRules()
    private var delimiterPairs: [UserDefineLang.DelimiterPair] = []

    // MARK: - Views

    private let listTableView = NSTableView()
    private let tabView = NSTabView()

    // General
    private let nameField = NSTextField()
    private let extensionsField = NSTextField()
    private let caseInsensitiveCheckbox = NSButton(
        checkboxWithTitle: "Match keywords case-insensitively", target: nil, action: nil)

    // Comments
    private let lineCommentsField = NSTextField()
    private let blockStartField = NSTextField()
    private let blockEndField = NSTextField()

    // Numbers
    private let numberPrefixesField = NSTextField()
    private let numberSuffixesField = NSTextField()
    private let numberExtrasField = NSTextField()
    private let numberRangeField = NSTextField()

    // Operators & delimiters
    private let operators1Field = NSTextField()
    private let operators2Field = NSTextField()
    private let delimiterTableView = NSTableView()

    // Keywords 1...8
    private var keywordFields: [NSTextField] = []
    private var keywordPrefixCheckboxes: [NSButton] = []

    // MARK: - Lifecycle

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.title = "Define Your Language"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
        reload()
        window.center()
    }

    /// Re-reads every language from disk and keeps the selection when it still
    /// exists. Called when the dialog is reopened and after every mutation.
    func reload(selecting name: String? = nil) {
        languages = UserDefineLangStore.loadAll()
        listTableView.reloadData()

        let target = name ?? editingOriginalName
        if let target, let index = languages.firstIndex(where: { $0.name == target }) {
            listTableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            listTableView.scrollRowToVisible(index)
            load(languages[index])
        } else if let first = languages.first {
            listTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            listTableView.scrollRowToVisible(0)
            load(first)
        } else {
            listTableView.deselectAll(nil)
            clearForm()
        }
    }

    // MARK: - UI construction

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let listColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("language"))
        listColumn.title = "Languages"
        listColumn.width = 190
        listTableView.addTableColumn(listColumn)
        listTableView.headerView = nil
        listTableView.dataSource = self
        listTableView.delegate = self
        listTableView.allowsEmptySelection = true
        listTableView.allowsMultipleSelection = false
        listTableView.usesAlternatingRowBackgroundColors = true

        let listScroll = NSScrollView()
        listScroll.documentView = listTableView
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.borderType = .bezelBorder
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(listScroll)

        tabView.translatesAutoresizingMaskIntoConstraints = false
        tabView.addTabViewItem(makeTabItem(title: "General", content: makeGeneralPane()))
        tabView.addTabViewItem(makeTabItem(title: "Comments", content: makeCommentsPane()))
        tabView.addTabViewItem(makeTabItem(title: "Numbers", content: makeNumbersPane()))
        tabView.addTabViewItem(makeTabItem(title: "Operators & Delimiters",
                                          content: makeOperatorsPane()))
        tabView.addTabViewItem(makeTabItem(title: "Keywords", content: makeKeywordsPane()))
        tabView.addTabViewItem(makeTabItem(title: "Styler", content: makeStylerPane()))
        content.addSubview(tabView)

        let buttonBar = makeButtonBar()
        buttonBar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(buttonBar)

        NSLayoutConstraint.activate([
            listScroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            listScroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            listScroll.bottomAnchor.constraint(equalTo: buttonBar.topAnchor, constant: -12),
            listScroll.widthAnchor.constraint(equalToConstant: 200),

            tabView.leadingAnchor.constraint(equalTo: listScroll.trailingAnchor, constant: 12),
            tabView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            tabView.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            tabView.bottomAnchor.constraint(equalTo: buttonBar.topAnchor, constant: -12),

            buttonBar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            buttonBar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            buttonBar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16)
        ])
    }

    private func makeButtonBar() -> NSStackView {
        let stack = NSStackView(views: [
            button("New", #selector(newLanguage)),
            button("Save", #selector(saveLanguage)),
            button("Rename", #selector(renameLanguage)),
            button("Remove", #selector(removeLanguage)),
            button("Import…", #selector(importLanguages)),
            button("Export…", #selector(exportLanguage))
        ])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        return stack
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    private func makeTabItem(title: String, content: NSView) -> NSTabViewItem {
        let item = NSTabViewItem(identifier: title)
        item.label = title
        let container = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            content.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor,
                                            constant: -16)
        ])
        item.view = container
        return item
    }

    private func makePane() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        return stack
    }

    /// Adds a row and makes it span the pane so expanding text fields grow with
    /// the window.
    private func addRow(_ view: NSView, to pane: NSStackView) {
        pane.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: pane.widthAnchor).isActive = true
    }

    private func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func hintLabel(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func labeledRow(_ title: String,
                            _ control: NSView,
                            labelWidth: CGFloat = 130) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func configureField(_ field: NSTextField, placeholder: String) {
        field.placeholderString = placeholder
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
    }

    // MARK: Panes

    private func makeGeneralPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Language"))

        configureField(nameField, placeholder: "My Language")
        addRow(labeledRow("Name:", nameField), to: pane)

        configureField(extensionsField, placeholder: "txt, md")
        addRow(labeledRow("Extensions:", extensionsField), to: pane)

        addRow(caseInsensitiveCheckbox, to: pane)
        addRow(hintLabel("Extensions are stored without dots. Separate several with commas."),
               to: pane)
        return pane
    }

    private func makeCommentsPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Comments"))

        configureField(lineCommentsField, placeholder: "//, #")
        addRow(labeledRow("Line comments:", lineCommentsField), to: pane)

        configureField(blockStartField, placeholder: "/*")
        addRow(labeledRow("Block start:", blockStartField), to: pane)

        configureField(blockEndField, placeholder: "*/")
        addRow(labeledRow("Block end:", blockEndField), to: pane)

        addRow(hintLabel("Line-comment prefixes are comma-separated."), to: pane)
        return pane
    }

    private func makeNumbersPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Numbers"))

        configureField(numberPrefixesField, placeholder: "0x, $")
        addRow(labeledRow("Prefixes:", numberPrefixesField), to: pane)

        configureField(numberSuffixesField, placeholder: "h, %")
        addRow(labeledRow("Suffixes:", numberSuffixesField), to: pane)

        configureField(numberExtrasField, placeholder: "A-F, _")
        addRow(labeledRow("Extras:", numberExtrasField), to: pane)

        configureField(numberRangeField, placeholder: "-")
        addRow(labeledRow("Range:", numberRangeField), to: pane)

        addRow(hintLabel("Extras are characters allowed inside a number. "
            + "The range separator joins the two ends of a numeric range."), to: pane)
        return pane
    }

    private func makeOperatorsPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Operators"))

        configureField(operators1Field, placeholder: "+ - * /")
        addRow(labeledRow("Operators 1:", operators1Field), to: pane)

        configureField(operators2Field, placeholder: "= ==")
        addRow(labeledRow("Operators 2:", operators2Field), to: pane)

        addRow(hintLabel("Operators 1 match anywhere; operators 2 only when surrounded by "
            + "whitespace. Comma-separated."), to: pane)

        pane.addArrangedSubview(sectionLabel("Delimiter pairs"))

        let openColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("open"))
        openColumn.title = "Open"
        openColumn.width = 150
        (openColumn.dataCell as? NSTextFieldCell)?.isEditable = true
        let closeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("close"))
        closeColumn.title = "Close"
        closeColumn.width = 150
        (closeColumn.dataCell as? NSTextFieldCell)?.isEditable = true
        delimiterTableView.addTableColumn(openColumn)
        delimiterTableView.addTableColumn(closeColumn)
        delimiterTableView.dataSource = self
        delimiterTableView.delegate = self
        delimiterTableView.allowsEmptySelection = true
        delimiterTableView.usesAlternatingRowBackgroundColors = true

        let delimiterScroll = NSScrollView()
        delimiterScroll.documentView = delimiterTableView
        delimiterScroll.hasVerticalScroller = true
        delimiterScroll.autohidesScrollers = true
        delimiterScroll.borderType = .bezelBorder
        delimiterScroll.heightAnchor.constraint(equalToConstant: 140).isActive = true
        addRow(delimiterScroll, to: pane)

        let delimiterButtons = NSStackView(views: [
            button("Add Pair", #selector(addDelimiter)),
            button("Remove Pair", #selector(removeDelimiter))
        ])
        delimiterButtons.orientation = .horizontal
        delimiterButtons.spacing = 8
        addRow(delimiterButtons, to: pane)

        addRow(hintText("Delimiter contents are highlighted as strings. "
            + "The escape sequence from an imported definition is preserved."), to: pane)
        return pane
    }

    private func hintText(_ text: String) -> NSView {
        let label = hintLabel(text)
        let row = NSStackView(views: [label])
        row.orientation = .horizontal
        return row
    }

    private func makeKeywordsPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Keyword Groups"))

        keywordFields.removeAll()
        keywordPrefixCheckboxes.removeAll()

        for index in 1...8 {
            let field = NSTextField()
            configureField(field, placeholder: "keyword1, keyword2")
            let checkbox = NSButton(checkboxWithTitle: "Prefix", target: nil, action: nil)

            let label = NSTextField(labelWithString: "Keywords \(index):")
            label.alignment = .right
            label.widthAnchor.constraint(equalToConstant: 90).isActive = true

            let row = NSStackView(views: [label, field, checkbox])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8
            field.setContentHuggingPriority(.defaultLow, for: .horizontal)
            addRow(row, to: pane)

            keywordFields.append(field)
            keywordPrefixCheckboxes.append(checkbox)
        }

        addRow(hintLabel("Comma-separated. Prefix means a keyword also matches longer words "
            + "that start with it."), to: pane)
        return pane
    }

    private func makeStylerPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Styler"))
        addRow(hintLabel("Colors follow the current syntax theme. Per-language colors are not "
            + "stored in this version."), to: pane)
        return pane
    }

    // MARK: - Loading into the form

    private func load(_ language: UserDefineLang) {
        editingOriginalName = language.name

        nameField.stringValue = language.name
        extensionsField.stringValue = language.extensions.joined(separator: ", ")
        caseInsensitiveCheckbox.state = language.caseInsensitive ? .on : .off

        lineCommentsField.stringValue = language.lineComments.joined(separator: ", ")
        blockStartField.stringValue = language.blockCommentStart ?? ""
        blockEndField.stringValue = language.blockCommentEnd ?? ""

        numberPrefixesField.stringValue = language.numbers.prefixes.joined(separator: ", ")
        numberSuffixesField.stringValue = language.numbers.suffixes.joined(separator: ", ")
        numberExtrasField.stringValue = language.numbers.extras.joined(separator: ", ")
        numberRangeField.stringValue = language.numbers.range ?? ""

        operators1Field.stringValue = language.operators1.joined(separator: ", ")
        operators2Field.stringValue = language.operators2.joined(separator: ", ")

        delimiterPairs = language.delimiters
        delimiterTableView.reloadData()

        preservedEscape = language.escape
        preservedFolderRules = language.folderRules

        for index in 0..<8 {
            let group = language.keywordGroups.first { $0.name == "Keywords\(index + 1)" }
            keywordFields[index].stringValue = group?.keywords.joined(separator: ", ") ?? ""
            keywordPrefixCheckboxes[index].state = group?.prefixMode == true ? .on : .off
        }
    }

    private func clearForm() {
        editingOriginalName = nil

        nameField.stringValue = ""
        extensionsField.stringValue = ""
        caseInsensitiveCheckbox.state = .off

        lineCommentsField.stringValue = ""
        blockStartField.stringValue = ""
        blockEndField.stringValue = ""

        numberPrefixesField.stringValue = ""
        numberSuffixesField.stringValue = ""
        numberExtrasField.stringValue = ""
        numberRangeField.stringValue = ""

        operators1Field.stringValue = ""
        operators2Field.stringValue = ""

        delimiterPairs = []
        delimiterTableView.reloadData()

        preservedEscape = nil
        preservedFolderRules = UserDefineLang.FolderRules()

        for index in 0..<8 {
            keywordFields[index].stringValue = ""
            keywordPrefixCheckboxes[index].state = .off
        }
    }

    /// The form as a model value. Fields the UI does not expose come from the
    /// currently loaded definition.
    private func currentDefinition() -> UserDefineLang {
        var keywordGroups: [UserDefineLang.KeywordGroup] = []
        for index in 0..<8 {
            let words = Self.commaList(keywordFields[index].stringValue)
            guard !words.isEmpty else { continue }
            keywordGroups.append(.init(name: "Keywords\(index + 1)",
                                       keywords: words,
                                       prefixMode: keywordPrefixCheckboxes[index].state == .on))
        }

        let range = numberRangeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        return UserDefineLang(
            name: nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            extensions: Self.extensionList(extensionsField.stringValue),
            caseInsensitive: caseInsensitiveCheckbox.state == .on,
            keywordGroups: keywordGroups,
            lineComments: Self.commaList(lineCommentsField.stringValue),
            blockCommentStart: Self.nonEmpty(blockStartField.stringValue),
            blockCommentEnd: Self.nonEmpty(blockEndField.stringValue),
            numbers: UserDefineLang.NumberStyle(
                prefixes: Self.commaList(numberPrefixesField.stringValue),
                suffixes: Self.commaList(numberSuffixesField.stringValue),
                extras: Self.commaList(numberExtrasField.stringValue),
                range: range.isEmpty ? nil : range),
            operators1: Self.commaList(operators1Field.stringValue),
            operators2: Self.commaList(operators2Field.stringValue),
            delimiters: delimiterPairs.filter { !$0.open.isEmpty && !$0.close.isEmpty },
            escape: preservedEscape,
            folderRules: preservedFolderRules
        )
    }

    private static func commaList(_ value: String) -> [String] {
        value.components(separatedBy: CharacterSet(charactersIn: ","))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func extensionList(_ value: String) -> [String] {
        value.components(separatedBy: CharacterSet(charactersIn: ",;")
            .union(.whitespacesAndNewlines))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
    }

    private static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Actions

    @objc private func newLanguage() {
        listTableView.deselectAll(nil)
        clearForm()
        window?.makeFirstResponder(nameField)
    }

    @objc private func saveLanguage() {
        let definition = currentDefinition()
        guard !definition.name.isEmpty else {
            presentError("A language name is required.",
                         informative: "Enter a name before saving.")
            return
        }
        let otherNames = languages.map(\.name).filter { $0 != editingOriginalName }
        guard !otherNames.contains(definition.name) else {
            presentError("That name is already in use.",
                         informative: "Choose a unique name for the language.")
            return
        }

        do {
            // A changed name is a rename: drop the old entry before writing the
            // new one so the file never holds both.
            if let original = editingOriginalName, original != definition.name {
                try UserDefineLangStore.remove(name: original)
            }
            try UserDefineLangStore.save(definition)
            reload(selecting: definition.name)
            NotificationCenter.default.post(name: .hexpadUDLListDidChange, object: nil)
        } catch {
            presentError("Could not save the language.",
                         informative: error.localizedDescription)
        }
    }

    @objc private func renameLanguage() {
        guard let original = editingOriginalName else {
            presentError("Select a language to rename.", informative: nil)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Rename Language"
        alert.informativeText = "Enter a new name for \"\(original)\"."
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = original
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let newName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else {
            presentError("A language name is required.", informative: nil)
            return
        }
        guard newName != original else { return }
        guard !languages.contains(where: { $0.name == newName }) else {
            presentError("That name is already in use.",
                         informative: "Choose a unique name for the language.")
            return
        }

        // Save reuses the rename path: the form's name changes, then the old
        // entry is removed and the new one written.
        nameField.stringValue = newName
        saveLanguage()
    }

    @objc private func removeLanguage() {
        guard let name = editingOriginalName else {
            presentError("Select a language to remove.", informative: nil)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Remove \"\(name)\"?"
        alert.informativeText = "The language is deleted from userDefineLang.xml. "
            + "This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try UserDefineLangStore.remove(name: name)
            reload()
            NotificationCenter.default.post(name: .hexpadUDLListDidChange, object: nil)
        } catch {
            presentError("Could not remove the language.",
                         informative: error.localizedDescription)
        }
    }

    @objc private func importLanguages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.xml]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let imported = try UserDefineLangStore.importXML(from: url)
            reload(selecting: imported.first?.name)
            NotificationCenter.default.post(name: .hexpadUDLListDidChange, object: nil)
        } catch {
            presentError("Could not import the language file.",
                         informative: error.localizedDescription)
        }
    }

    @objc private func exportLanguage() {
        let definition = currentDefinition()
        guard !definition.name.isEmpty else {
            presentError("A language name is required.",
                         informative: "Select or name a language before exporting.")
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.xml]
        panel.nameFieldStringValue = definition.name + ".xml"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try UserDefineLangStore.exportXML(definition, to: url)
        } catch {
            presentError("Could not export the language.",
                         informative: error.localizedDescription)
        }
    }

    @objc private func addDelimiter() {
        delimiterPairs.append(.init(open: "", close: ""))
        delimiterTableView.reloadData()
        let row = delimiterPairs.count - 1
        delimiterTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        delimiterTableView.scrollRowToVisible(row)
        delimiterTableView.editColumn(0, row: row, with: nil, select: true)
    }

    @objc private func removeDelimiter() {
        let row = delimiterTableView.selectedRow
        guard delimiterPairs.indices.contains(row) else { return }
        delimiterPairs.remove(at: row)
        delimiterTableView.reloadData()
    }

    private func presentError(_ message: String, informative: String?) {
        let alert = NSAlert()
        alert.messageText = message
        if let informative {
            alert.informativeText = informative
        }
        alert.alertStyle = .warning
        alert.runModal()
    }
}

// MARK: - Tables

extension UDLDefinitionWindowController: NSTableViewDataSource, NSTableViewDelegate {

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === listTableView { return languages.count }
        if tableView === delimiterTableView { return delimiterPairs.count }
        return 0
    }

    func tableView(_ tableView: NSTableView,
                   objectValueFor tableColumn: NSTableColumn?,
                   row: Int) -> Any? {
        if tableView === listTableView {
            guard languages.indices.contains(row) else { return nil }
            return languages[row].name
        }
        if tableView === delimiterTableView, delimiterPairs.indices.contains(row) {
            let pair = delimiterPairs[row]
            return tableColumn?.identifier.rawValue == "open" ? pair.open : pair.close
        }
        return nil
    }

    func tableView(_ tableView: NSTableView,
                   setObjectValue object: Any?,
                   for tableColumn: NSTableColumn?,
                   row: Int) {
        guard tableView === delimiterTableView,
              delimiterPairs.indices.contains(row) else { return }
        let value = object as? String ?? ""
        if tableColumn?.identifier.rawValue == "open" {
            delimiterPairs[row].open = value
        } else {
            delimiterPairs[row].close = value
        }
    }

    func tableView(_ tableView: NSTableView,
                   shouldEdit tableColumn: NSTableColumn?,
                   row: Int) -> Bool {
        tableView === delimiterTableView
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard (notification.object as? NSTableView) === listTableView else { return }
        let row = listTableView.selectedRow
        guard languages.indices.contains(row) else { return }
        load(languages[row])
    }
}
