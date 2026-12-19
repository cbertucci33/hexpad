import AppKit
import HexpadKit

extension UDLDefinitionWindowController {
    // MARK: Panes

    func makeGeneralPane() -> NSView {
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

    func makeCommentsPane() -> NSView {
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

    func makeNumbersPane() -> NSView {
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

    func makeOperatorsPane() -> NSView {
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

    func hintText(_ text: String) -> NSView {
        let label = hintLabel(text)
        let row = NSStackView(views: [label])
        row.orientation = .horizontal
        return row
    }

    func makeKeywordsPane() -> NSView {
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

    func makeStylerPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Styler"))
        addRow(hintLabel("Colors follow the current syntax theme. Per-language colors are not "
            + "stored in this version."), to: pane)
        return pane
    }

}
