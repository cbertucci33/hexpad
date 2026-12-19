import AppKit
import HexpadKit

extension UDLDefinitionWindowController {
    // MARK: - Loading into the form

    func load(_ language: UserDefineLang) {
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

    func clearForm() {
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
    func currentDefinition() -> UserDefineLang {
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

    static func commaList(_ value: String) -> [String] {
        value.components(separatedBy: CharacterSet(charactersIn: ","))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func extensionList(_ value: String) -> [String] {
        value.components(separatedBy: CharacterSet(charactersIn: ",;")
            .union(.whitespacesAndNewlines))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
    }

    static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Actions

    @objc func newLanguage() {
        listTableView.deselectAll(nil)
        clearForm()
        window?.makeFirstResponder(nameField)
    }

    @objc func saveLanguage() {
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

    @objc func renameLanguage() {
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

    @objc func removeLanguage() {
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

    @objc func importLanguages() {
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

    @objc func exportLanguage() {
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

    @objc func addDelimiter() {
        delimiterPairs.append(.init(open: "", close: ""))
        delimiterTableView.reloadData()
        let row = delimiterPairs.count - 1
        delimiterTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        delimiterTableView.scrollRowToVisible(row)
        delimiterTableView.editColumn(0, row: row, with: nil, select: true)
    }

    @objc func removeDelimiter() {
        let row = delimiterTableView.selectedRow
        guard delimiterPairs.indices.contains(row) else { return }
        delimiterPairs.remove(at: row)
        delimiterTableView.reloadData()
    }

    func presentError(_ message: String, informative: String?) {
        let alert = NSAlert()
        alert.messageText = message
        if let informative {
            alert.informativeText = informative
        }
        alert.alertStyle = .warning
        alert.runModal()
    }
}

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
