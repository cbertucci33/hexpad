import AppKit
import HexpadKit

extension HexpadAppDelegate {
    func makeLineOpsMenu() -> NSMenu {
        // items share the same identifiers, macro capture and keybinding
        // override path as the Text menu.
        let lineOpsMenu = NSMenu(title: "Line Operations")
        let registry = CommandRegistry.default
        func addItem(for command: EditorCommand) {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            if let binding = KeybindingStore.resolvedBinding(for: command.identifier) {
                item.keyEquivalent = binding.keyEquivalent
                item.keyEquivalentModifierMask = binding.modifierMask
            }
            lineOpsMenu.addItem(item)
        }

        let splitJoin = ["split-lines", "join-lines"].compactMap { registry.command(for: $0) }
        let randomize = ["randomize-line-order"].compactMap { registry.command(for: $0) }
        let localeAscending = ["sort-lines-locale-ascending"].compactMap { registry.command(for: $0) }
        let decimalCommaAscending = ["sort-lines-decimal-comma-ascending"].compactMap { registry.command(for: $0) }
        let lengthAscending = ["sort-lines-by-length-ascending"].compactMap { registry.command(for: $0) }
        for command in registry.lineOpCommands {
            addItem(for: command)
            if command.identifier == "remove-consecutive-duplicate-lines" {
                splitJoin.forEach(addItem(for:))
            }
            if command.identifier == "reverse-line-order" {
                randomize.forEach(addItem(for:))
            }
            if command.identifier == "sort-lines-lexicographically-ascending" {
                localeAscending.forEach(addItem(for:))
            }
            if command.identifier == "sort-lines-integer-ascending" {
                decimalCommaAscending.forEach(addItem(for:))
            }
            if command.identifier == "sort-lines-decimal-ascending" {
                lengthAscending.forEach(addItem(for:))
            }
        }
        return lineOpsMenu
    }
}
