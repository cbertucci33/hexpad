import AppKit
import HexpadKit

// MARK: - Panels and Help

extension HexpadAppDelegate {
    // MARK: - Help

    /// Help menu browser links. The URL travels in `representedObject`; the
    /// menu builder only creates an item for a URL that parsed.
    @objc func openHelpLink(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Preferences

    /// Standard Cmd+, entry point. The delegate owns the controller, so the
    /// same window is reused for the lifetime of the app instead of stacking
    /// up duplicate preferences windows.
    @objc func showPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController()
        }
        preferencesWindowController?.targetController = activeController
        preferencesWindowController?.showWindow(nil)
        preferencesWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Style Configurator

    /// Settings > Style Configurator… (N++ Settings > Style Configurator).
    /// Reuses one window for the app's lifetime, like Preferences. After it
    /// comes forward, nudge the editors to repaint so a theme saved in a
    /// previous session is reflected even if no preference change occurred.
    @objc func showStyleConfigurator() {
        if styleConfiguratorWindowController == nil {
            styleConfiguratorWindowController = StyleConfiguratorWindowController()
        }
        styleConfiguratorWindowController?.showWindow(nil)
        styleConfiguratorWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .hexpadThemeDidChange, object: nil)
    }

    // MARK: - Shortcut Mapper

    /// Settings > Shortcut Mapper… (N++ Settings > Shortcut Mapper, read-only
    /// basics in v1). Reuses one window for the app's lifetime, like
    /// Preferences. The table walks the real menu tree so displayed chords
    /// always reflect the live menus (KeybindingStore overrides included).
    @objc func showShortcutMapper() {
        if shortcutMapperWindowController == nil {
            shortcutMapperWindowController = ShortcutMapperWindowController()
        }
        shortcutMapperWindowController?.reloadData(from: NSApp.mainMenu)
        shortcutMapperWindowController?.showWindow(nil)
        shortcutMapperWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Define Your Language

    /// Language > Define Your Language…. Reuses one window for the app's
    /// lifetime and re-reads the UDL files whenever it is reopened, so edits
    /// made to `userDefineLang.xml` outside the app are picked up.
    @objc func showUDLDefinition() {
        if udlDefinitionWindowController == nil {
            udlDefinitionWindowController = UDLDefinitionWindowController()
        }
        if udlDefinitionWindowController?.window?.isVisible != true {
            udlDefinitionWindowController?.reload()
        }
        udlDefinitionWindowController?.showWindow(nil)
        udlDefinitionWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Character Panel

    /// Edit > Character Panel… floating character map. Reuses one panel for
    /// the lifetime of the app, like the Find in Files window.
    @objc func toggleCharacterPanel() {
        if let controller = characterPanelController,
           controller.window?.isVisible == true {
            controller.window?.close()
            return
        }
        if characterPanelController == nil {
            characterPanelController = CharacterPanelWindowController()
        }
        if let font = CharacterPanelWindowController.fontFromFocusedEditor() {
            characterPanelController?.setFont(font)
        }
        characterPanelController?.showWindow(nil)
        characterPanelController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showCharacterPanel() {
        toggleCharacterPanel()
    }

    // MARK: - Help

    @objc func showDebugInfo() {
        DebugInfoWindowController.showDebugInfo(activeController: activeController)
    }

    @objc func showCommandLineArguments() {
        DebugInfoWindowController.showCommandLineArguments()
    }

    /// Testable report generator (H25a). Delegates to the window controller so
    /// both call sites share one implementation.
    static func debugReport(activeController: MainWindowController?) -> String {
        DebugInfoWindowController.debugReport(activeController: activeController)
    }
    static func debugInfoReport(activeController: MainWindowController?) -> String {
        DebugInfoWindowController.debugReport(activeController: activeController)
    }

    static func commandLineArgumentsText() -> String {
        DebugInfoWindowController.commandLineArgumentsText()
    }
    static func commandLineArguments() -> String {
        DebugInfoWindowController.commandLineArgumentsText()
    }

    @objc func setEOLLF() { activeController?.setEOL("LF") }
    @objc func setEOLCRLF() { activeController?.setEOL("CRLF") }
    @objc func setEOLCR() { activeController?.setEOL("CR") }

    @objc private func sortLinesAscending() { activeController?.sortLinesAscending() }
    @objc private func sortLinesDescending() { activeController?.sortLinesDescending() }
    @objc private func removeDuplicateLines() { activeController?.removeDuplicateLines() }
    @objc private func removeBlankLines() { activeController?.removeBlankLines() }

    // MARK: - Keybindings

    /// Rebuilding the entire menu is the single path that applies persisted
    /// overrides to both the Text menu and the Keybindings submenu.
    @objc func keybindingsDidChange(_ notification: Notification) {
        NSApplication.shared.mainMenu = buildMainMenu()
    }

    /// Define Your Language edits change the Language menu's UDL entries, so
    /// the menu is rebuilt from the store rather than patched in place.
    @objc func udlListDidChange(_ notification: Notification) {
        NSApplication.shared.mainMenu = buildMainMenu()
    }

    @objc func editKeybinding(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String,
              let command = CommandRegistry.default.command(for: identifier) else {
            return
        }

        let current = KeybindingStore.resolvedBinding(for: identifier)
        guard let captured = KeybindingCapture.run(commandTitle: command.title, current: current) else {
            return
        }

        let binding = EditorCommandBinding(identifier: identifier,
                                           keyEquivalent: captured.keyEquivalent,
                                           modifierMask: captured.modifierMask)
        do {
            try KeybindingStore.setOverride(binding)
        } catch {
            showKeybindingError(error)
        }
    }

    @objc func resetKeybindings() {
        do {
            try KeybindingStore.resetToDefaults()
        } catch {
            showKeybindingError(error)
        }
    }

    private func showKeybindingError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could Not Save Shortcut"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

}
