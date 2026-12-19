import AppKit
import HexpadKit
import UniformTypeIdentifiers

extension Notification.Name {
    /// Posted after a user theme is saved, deleted, or imported. Every open
    /// editor observes it and repaints from the current preference.
    static let hexpadThemeDidChange = Notification.Name("HexpadThemeDidChange")
}

/// Non-modal editor for user syntax themes.
///
/// The window edits one palette at a time: pick a built-in or user theme,
/// change any of the eleven token colors (or the base foreground/background),
/// then save it under a user name. User themes live in
/// `Application Support/Hexpad/Themes` and are read back by `ThemeStore`, so
/// they survive relaunches and appear in the Preferences appearance popup.
final class StyleConfiguratorWindowController: NSWindowController {

    // MARK: - Controls

    private let themePopup = NSPopUpButton()
    private let nameField = NSTextField()
    private var tokenWells: [TokenType: NSColorWell] = [:]
    private let foregroundWell = NSColorWell()
    private let backgroundWell = NSColorWell()

    private let saveButton = NSButton(title: "Save", target: nil, action: nil)
    private let saveAsNewButton = NSButton(title: "Save As New…", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Delete", target: nil, action: nil)
    private let importButton = NSButton(title: "Import…", target: nil, action: nil)
    private let exportButton = NSButton(title: "Export…", target: nil, action: nil)

    private var userThemes: [ThemeFile] = []

    // MARK: - Init

    override init(window: NSWindow?) {
        super.init(window: window)
    }

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 640),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.title = "Style Configurator"
        // Reused for the app's lifetime, like Preferences and Shortcut Mapper.
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.minSize = NSSize(width: 460, height: 420)
        self.init(window: window)
        buildUI()
        reloadThemes(selecting: HexpadTheme.light.rawValue)
        window.center()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    /// Re-reads the theme directory each time the window comes forward, so a
    /// file added or removed elsewhere is reflected before the user sees it.
    override func showWindow(_ sender: Any?) {
        reloadThemes(selecting: themePopup.titleOfSelectedItem)
        super.showWindow(sender)
    }

    // MARK: - UI

    private func buildUI() {
        guard let content = window?.contentView else { return }

        themePopup.target = self
        themePopup.action = #selector(themeSelected)
        themePopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        nameField.placeholderString = "Theme name"
        nameField.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true

        configure(saveButton, action: #selector(saveTheme))
        configure(saveAsNewButton, action: #selector(saveAsNew))
        configure(deleteButton, action: #selector(deleteTheme))
        configure(importButton, action: #selector(importTheme))
        configure(exportButton, action: #selector(exportTheme))

        let themeRow = NSStackView(views: [NSTextField(labelWithString: "Theme:"), themePopup])
        themeRow.orientation = .horizontal
        themeRow.alignment = .centerY
        themeRow.spacing = 8

        let nameRow = NSStackView(views: [NSTextField(labelWithString: "Name:"), nameField])
        nameRow.orientation = .horizontal
        nameRow.alignment = .centerY
        nameRow.spacing = 8

        let buttonRow = NSStackView(views: [saveButton, saveAsNewButton, deleteButton,
                                            importButton, exportButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        let topStack = NSStackView()
        topStack.orientation = .vertical
        topStack.alignment = .leading
        topStack.spacing = 10
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topStack.addArrangedSubview(themeRow)
        topStack.addArrangedSubview(nameRow)
        topStack.addArrangedSubview(buttonRow)
        content.addSubview(topStack)

        let wellsStack = NSStackView()
        wellsStack.orientation = .vertical
        wellsStack.alignment = .leading
        wellsStack.spacing = 6
        wellsStack.translatesAutoresizingMaskIntoConstraints = false

        for token in ThemeFile.tokenKinds {
            let well = NSColorWell()
            tokenWells[token] = well
            wellsStack.addArrangedSubview(makeColorRow(title: token.rawValue.capitalized, well: well))
        }

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 180).isActive = true
        wellsStack.addArrangedSubview(separator)
        wellsStack.addArrangedSubview(sectionLabel("Base Colors"))
        wellsStack.addArrangedSubview(makeColorRow(title: "Foreground", well: foregroundWell))
        wellsStack.addArrangedSubview(makeColorRow(title: "Background", well: backgroundWell))

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let documentView = FlippedView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        documentView.addSubview(wellsStack)
        content.addSubview(scrollView)

        let clipView = scrollView.contentView
        NSLayoutConstraint.activate([
            documentView.leadingAnchor.constraint(equalTo: clipView.leadingAnchor),
            documentView.topAnchor.constraint(equalTo: clipView.topAnchor),
            documentView.widthAnchor.constraint(equalTo: clipView.widthAnchor),

            wellsStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 8),
            wellsStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -8),
            wellsStack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 8),
            wellsStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -8),

            topStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            topStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            topStack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: topStack.bottomAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 220)
        ])
    }

    private func configure(_ button: NSButton, action: Selector) {
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
    }

    private func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func makeColorRow(title: String, well: NSColorWell) -> NSStackView {
        well.translatesAutoresizingMaskIntoConstraints = false
        well.widthAnchor.constraint(equalToConstant: 52).isActive = true
        well.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let row = NSStackView(views: [label, well])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    // MARK: - Theme list

    /// Rebuilds the popup from the built-in palettes followed by every user
    /// theme, then selects `name` when it is present.
    private func reloadThemes(selecting name: String?) {
        userThemes = ThemeStore.loadUserThemes()

        let builtIns = HexpadTheme.allCases.map(\.rawValue)
        let builtInSet = Set(builtIns)
        let userNames = userThemes.map(\.name).filter { !builtInSet.contains($0) }

        themePopup.removeAllItems()
        themePopup.addItems(withTitles: builtIns + userNames)

        let target = name ?? themePopup.titleOfSelectedItem ?? builtIns.first
        if let target, themePopup.item(withTitle: target) != nil {
            themePopup.selectItem(withTitle: target)
        } else if let first = builtIns.first {
            themePopup.selectItem(withTitle: first)
        }

        themeSelected()
    }

    @objc private func themeSelected() {
        guard let name = themePopup.titleOfSelectedItem else { return }

        if let builtIn = HexpadTheme(rawValue: name) {
            load(theme: builtIn.theme, name: name)
        } else if let theme = ThemeStore.theme(named: name) {
            load(theme: theme, name: name)
        }

        // Delete is a user-theme-only action; built-ins are immutable.
        let isBuiltIn = HexpadTheme(rawValue: name) != nil
        deleteButton.isEnabled = !isBuiltIn && userThemes.contains { $0.name == name }
    }

    private func load(theme: Theme, name: String) {
        nameField.stringValue = name
        foregroundWell.color = theme.foreground
        backgroundWell.color = theme.background
        for token in ThemeFile.tokenKinds {
            tokenWells[token]?.color = theme.colors[token] ?? theme.foreground
        }
    }

    private func themeFromControls(named name: String) -> Theme {
        var colors: [TokenType: NSColor] = [:]
        for token in ThemeFile.tokenKinds {
            colors[token] = tokenWells[token]?.color ?? foregroundWell.color
        }
        return Theme(name: name,
                     colors: colors,
                     background: backgroundWell.color,
                     foreground: foregroundWell.color)
    }

    // MARK: - Actions

    @objc private func saveTheme() {
        guard let name = validatedName(nameField.stringValue, requireUnique: false) else { return }
        let file = ThemeFile(name: name, theme: themeFromControls(named: name))
        do {
            try ThemeStore.save(file)
            NotificationCenter.default.post(name: .hexpadThemeDidChange, object: nil)
            reloadThemes(selecting: name)
        } catch {
            showError(error)
        }
    }

    @objc private func saveAsNew() {
        guard let proposed = promptForName(defaultName: suggestedNewName()),
              let name = validatedName(proposed, requireUnique: true) else {
            return
        }
        let file = ThemeFile(name: name, theme: themeFromControls(named: name))
        do {
            try ThemeStore.save(file)
            NotificationCenter.default.post(name: .hexpadThemeDidChange, object: nil)
            reloadThemes(selecting: name)
        } catch {
            showError(error)
        }
    }

    @objc private func deleteTheme() {
        guard let name = themePopup.titleOfSelectedItem,
              HexpadTheme(rawValue: name) == nil else {
            return
        }
        guard ThemeStore.delete(name: name) else {
            showMessage("“\(name)” could not be deleted.")
            return
        }
        NotificationCenter.default.post(name: .hexpadThemeDidChange, object: nil)
        reloadThemes(selecting: HexpadTheme.light.rawValue)
    }

    @objc private func importTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let file = try JSONDecoder().decode(ThemeFile.self, from: data)
            guard let theme = file.theme() else { throw InvalidThemeError() }
            // The name comes from inside the imported file, so it bypasses the
            // field's validatedName check. Run it through the same validation:
            // a user theme called "Dark" would shadow the built-in while the
            // theme popups hide it and Delete refuses it.
            guard let name = validatedName(file.name, requireUnique: false) else { return }
            try ThemeStore.save(ThemeFile(name: name, theme: theme))
            NotificationCenter.default.post(name: .hexpadThemeDidChange, object: nil)
            reloadThemes(selecting: name)
        } catch {
            showError(error)
        }
    }

    @objc private func exportTheme() {
        let name = currentThemeName()
        let file = ThemeFile(name: name, theme: themeFromControls(named: name))

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(name).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(file)
            try data.write(to: url, options: .atomic)
        } catch {
            showError(error)
        }
    }

    // MARK: - Validation / prompts

    private func currentThemeName() -> String {
        let typed = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        return themePopup.titleOfSelectedItem ?? "Theme"
    }

    private func validatedName(_ raw: String, requireUnique: Bool) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showMessage("Please enter a theme name.")
            return nil
        }

        let reserved = Set(HexpadTheme.allCases.map { $0.rawValue.lowercased() } + ["system"])
        if reserved.contains(name.lowercased()) {
            showMessage("“\(name)” is reserved for a built-in theme. Choose another name.")
            return nil
        }

        if requireUnique,
           userThemes.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            showMessage("A theme named “\(name)” already exists.")
            return nil
        }

        return name
    }

    private func suggestedNewName() -> String {
        let base = currentThemeName()
        let existing = Set(userThemes.map { $0.name.lowercased() })
        var candidate = "\(base) Copy"
        var index = 2
        while existing.contains(candidate.lowercased()) {
            candidate = "\(base) Copy \(index)"
            index += 1
        }
        return candidate
    }

    private func promptForName(defaultName: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Save Theme As New"
        alert.informativeText = "Enter a name for the new user theme."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultName
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    private func showMessage(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Theme Error"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

private struct InvalidThemeError: LocalizedError {
    var errorDescription: String? {
        "The selected file is not a valid Hexpad theme. Expected a name, foreground, "
            + "background and color map."
    }
}

/// Top-left origin document view so the color rows start at the top of the
/// scroll view instead of the bottom.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
