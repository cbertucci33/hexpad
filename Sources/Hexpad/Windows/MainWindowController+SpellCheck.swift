import AppKit
import Foundation

extension MainWindowController {
    @objc func setSpellCheckMode(_ sender: Any?) {
        guard let menuItem = sender as? NSMenuItem,
              let mode = menuItem.representedObject as? String else { return }
        try? PreferencesStore.update { $0.spellCheckMode = mode }
    }
}
