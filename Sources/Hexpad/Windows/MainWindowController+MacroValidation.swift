import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canSaveMacroRecording() -> Bool { !macroRecorder.isEmpty }
    func canPlayLastMacro() -> Bool {
        tabStore.selectedDocument != nil && !(lastMacro?.isEmpty ?? true)
    }
    func canPlaySavedMacro(named name: String) -> Bool {
        guard tabStore.selectedDocument != nil,
              let macro = MacroStore.macro(named: name) else { return false }
        return !macro.isEmpty
    }
    func canDeleteMacro(named name: String) -> Bool {
        MacroStore.macro(named: name) != nil
    }
    func promptForMacroName() -> String? {
        let alert = NSAlert()
        alert.messageText = "Save Macro"
        alert.informativeText = "Name this macro so it appears in the Macro menu."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = macroRecorder.name
        alert.accessoryView = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
    func flashStatus(_ message: String) {
        guard let window = mainWindow ?? view.window else { return }
        statusFlashWorkItem?.cancel()
        window.subtitle = message
        let item = DispatchWorkItem { [weak window] in
            window?.subtitle = ""
        }
        statusFlashWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }
}
