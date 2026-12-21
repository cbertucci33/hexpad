import AppKit
import HexpadKit

extension HexpadAppDelegate {
    func makeLanguageMenu() -> NSMenu {
        let languageMenu = NSMenu(title: "Language")
        languageMenu.delegate = self
        // Plain Text stays first; every other language sorts alphabetically.
        // Tags keep the Language.allCases index so setLanguage(_:) resolves
        // the same enum cases regardless of menu order.
        let ordered = [Language.plain]
            + Language.allCases
            .filter { $0 != .plain }
            .sorted { $0.rawValue.localizedCaseInsensitiveCompare($1.rawValue) == .orderedAscending }
        for lang in ordered {
            let item = NSMenuItem(title: lang.rawValue, action: #selector(setLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Language.allCases.firstIndex(of: lang) ?? 0
            languageMenu.addItem(item)
        }
        let udlNames = UserDefineLangStore.allNames()
        if !udlNames.isEmpty {
            languageMenu.addItem(.separator())
            for name in udlNames {
                let item = NSMenuItem(title: name, action: #selector(setLanguage(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = name
                languageMenu.addItem(item)
            }
        }
        languageMenu.addItem(.separator())
        let defineItem = NSMenuItem(title: "Define Your Language…",
                                    action: #selector(showUDLDefinition),
                                    keyEquivalent: "")
        defineItem.target = self
        languageMenu.addItem(defineItem)
        return languageMenu
    }
}
