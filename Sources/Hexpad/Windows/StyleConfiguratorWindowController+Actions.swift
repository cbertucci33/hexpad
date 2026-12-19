import AppKit
import HexpadKit

extension StyleConfiguratorWindowController {
    // MARK: - Actions

    @objc func saveTheme() {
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

    @objc func saveAsNew() {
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

    @objc func deleteTheme() {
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

    @objc func importTheme() {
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

    @objc func exportTheme() {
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

    func currentThemeName() -> String {
        let typed = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        return themePopup.titleOfSelectedItem ?? "Theme"
    }

    func validatedName(_ raw: String, requireUnique: Bool) -> String? {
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

    func suggestedNewName() -> String {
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

    func promptForName(defaultName: String) -> String? {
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

    func showMessage(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.alertStyle = .warning
        alert.runModal()
    }

    func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Theme Error"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

struct InvalidThemeError: LocalizedError {
    var errorDescription: String? {
        "The selected file is not a valid Hexpad theme. Expected a name, foreground, "
            + "background and color map."
    }
}

/// Top-left origin document view so the color rows start at the top of the
/// scroll view instead of the bottom.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
