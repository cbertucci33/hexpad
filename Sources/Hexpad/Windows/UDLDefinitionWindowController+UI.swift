import AppKit
import HexpadKit

extension UDLDefinitionWindowController {
    // MARK: - UI construction

    func buildUI() {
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

    func makeButtonBar() -> NSStackView {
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

    func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    func makeTabItem(title: String, content: NSView) -> NSTabViewItem {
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

    func makePane() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        return stack
    }

    /// Adds a row and makes it span the pane so expanding text fields grow with
    /// the window.
    func addRow(_ view: NSView, to pane: NSStackView) {
        pane.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: pane.widthAnchor).isActive = true
    }

    func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    func hintLabel(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }

    func labeledRow(
        _ title: String,
        _ control: NSView,
        labelWidth: CGFloat = 130
    ) -> NSStackView {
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

    func configureField(_ field: NSTextField, placeholder: String) {
        field.placeholderString = placeholder
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
    }

}
