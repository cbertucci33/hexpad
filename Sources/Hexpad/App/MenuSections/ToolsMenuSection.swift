import AppKit
import HexpadKit

extension HexpadAppDelegate {
    func makeToolsMenu() -> NSMenu {
        // commands, so the items use the shared performCommand action and the
        // full identifier/keybinding/macro path. They stay nil-targeted so the
        // controller owns the no-document validation.
        let toolsMenu = NSMenu(title: "Tools")
        let toolCommands = CommandRegistry.default.toolCommands
        addHashToolItems(to: toolsMenu, commands: toolCommands)
        toolsMenu.addItem(.separator())
        toolsMenu.addItem(makeJSONSubmenuItem(commands: toolCommands))
        toolsMenu.addItem(makeCSVTableItem())
        toolsMenu.addItem(makeDateTimeSubmenuItem(commands: toolCommands))
        toolsMenu.addItem(.separator())
        toolsMenu.addItem(makeTransformMenu(commands: toolCommands))
        toolsMenu.addItem(.separator())
        toolsMenu.addItem(makeMonitorFileItem())
        toolsMenu.addItem(makeCompareFilesItem())
        toolsMenu.addItem(makeDocumentSummaryItem())
        toolsMenu.addItem(makeSnippetManagerItem())
        toolsMenu.addItem(makeRegexTesterItem())
        return toolsMenu
    }

    private func addHashToolItems(to toolsMenu: NSMenu, commands: [EditorCommand]) {
        for command in commands where command.identifier.hasPrefix("hash-") {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            if let binding = KeybindingStore.resolvedBinding(for: command.identifier) {
                item.keyEquivalent = binding.keyEquivalent
                item.keyEquivalentModifierMask = binding.modifierMask
            }
            toolsMenu.addItem(item)
        }
    }

    private func makeJSONSubmenuItem(commands: [EditorCommand]) -> NSMenuItem {
        let jsonMenu = NSMenu(title: "JSON")
        for command in commands where command.identifier.hasPrefix("json-") {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            if let binding = KeybindingStore.resolvedBinding(for: command.identifier) {
                item.keyEquivalent = binding.keyEquivalent
                item.keyEquivalentModifierMask = binding.modifierMask
            }
            jsonMenu.addItem(item)
        }
        let validateJSONItem = NSMenuItem(title: "Validate JSON",
                                          action: #selector(MainWindowController.validateJSONDocument(_:)),
                                          keyEquivalent: "")
        validateJSONItem.target = nil
        jsonMenu.addItem(validateJSONItem)
        let jsonTreeItem = NSMenuItem(title: "JSON Tree View",
                                      action: #selector(MainWindowController.toggleJSONTree(_:)),
                                      keyEquivalent: "")
        jsonTreeItem.target = nil
        jsonMenu.addItem(jsonTreeItem)
        let jsonItem = NSMenuItem(title: "JSON", action: nil, keyEquivalent: "")
        jsonItem.submenu = jsonMenu
        return jsonItem
    }

    private func makeCSVTableItem() -> NSMenuItem {
        // Top-level like Monitor File: the controller owns both the checkmark
        // and the CSV/TSV applicability check.
        let csvTableItem = NSMenuItem(title: "CSV Table View",
                                      action: #selector(MainWindowController.toggleCSVTable(_:)),
                                      keyEquivalent: "")
        csvTableItem.target = nil
        return csvTableItem
    }

    private func makeDateTimeSubmenuItem(commands: [EditorCommand]) -> NSMenuItem {
        let dateTimeMenu = NSMenu(title: "Insert Date/Time")
        for command in commands where command.identifier.hasPrefix("insert-") {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            if let binding = KeybindingStore.resolvedBinding(for: command.identifier) {
                item.keyEquivalent = binding.keyEquivalent
                item.keyEquivalentModifierMask = binding.modifierMask
            }
            dateTimeMenu.addItem(item)
        }
        let dateTimeItem = NSMenuItem(title: "Insert Date/Time", action: nil, keyEquivalent: "")
        dateTimeItem.submenu = dateTimeMenu
        return dateTimeItem
    }

    private func makeMonitorFileItem() -> NSMenuItem {
        // V19g: per-document tail -f, the single monitoring surface. (The old
        // View > Monitoring watcher opt-out was removed: it contradicted this
        // toggle and could silently defeat it.) Checkmarked and nil-targeted so
        // MainWindowController owns both the state and the untitled-file
        // validation. Menu-only: no N++ macOS chord exists for this toggle.
        let monitorFileItem = NSMenuItem(title: "Monitor File",
                                         action: #selector(MainWindowController.toggleFileMonitoring(_:)),
                                         keyEquivalent: "")
        monitorFileItem.target = nil
        return monitorFileItem
    }

    private func makeCompareFilesItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Compare Files…",
                              action: #selector(MainWindowController.compareWithFile(_:)),
                              keyEquivalent: "")
        item.target = nil
        return item
    }

    private func makeDocumentSummaryItem() -> NSMenuItem {
        // Document statistics live here. The HIG ellipsis marks an item
        // that opens a window; the dialog title is "Document Summary".
        let documentSummaryItem = NSMenuItem(title: "Document Summary…",
                                             action: #selector(MainWindowController.showSummary(_:)),
                                             keyEquivalent: "")
        documentSummaryItem.target = nil
        return documentSummaryItem
    }

    private func makeSnippetManagerItem() -> NSMenuItem {
        // The Snippets manager is document-independent: the controller owns
        // the action and always validates it.
        let snippetItem = NSMenuItem(title: "Snippets…",
                                     action: #selector(MainWindowController.showSnippetManager(_:)),
                                     keyEquivalent: "")
        snippetItem.target = nil
        return snippetItem
    }

    private func makeRegexTesterItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Regex Tester…",
                              action: #selector(MainWindowController.showRegexTester(_:)),
                              keyEquivalent: "")
        item.target = nil
        return item
    }

    /// Builds the nil-targeted Transform submenu from the registered commands.
    private func makeTransformMenu(commands: [EditorCommand]) -> NSMenuItem {
        let transformMenu = NSMenu(title: "Transform")
        for command in commands where command.identifier.hasPrefix("transform-") {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            if let binding = KeybindingStore.resolvedBinding(for: command.identifier) {
                item.keyEquivalent = binding.keyEquivalent
                item.keyEquivalentModifierMask = binding.modifierMask
            }
            transformMenu.addItem(item)
        }
        let transformItem = NSMenuItem(title: "Transform", action: nil, keyEquivalent: "")
        transformItem.submenu = transformMenu
        return transformItem
    }
}
