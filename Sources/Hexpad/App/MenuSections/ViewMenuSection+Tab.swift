import AppKit
import HexpadKit

extension HexpadAppDelegate {
    /// View > Tab: per-tab navigation, ordering and colour bars.
    func addTabItem(to viewMenu: NSMenu) {
        // Notepad++'s per-tab navigation. Window already owns Cmd+1..9 for its
        // Tab 1..9 items, and AppKit dispatches a chord to the first matching
        // item in menu order (and would show the same shortcut twice), so these
        // leaves are deliberately menu-only. All are nil-targeted;
        // MainWindowController validates against the focused group's tab count.
        let tabItem = NSMenuItem(title: "Tab", action: nil, keyEquivalent: "")
        let tabMenu = NSMenu(title: "Tab")
        for number in 1...9 {
            let nthItem = NSMenuItem(title: "\(tabOrdinal(number)) Tab",
                                     action: #selector(MainWindowController.selectNthTabFromMenu(_:)),
                                     keyEquivalent: "")
            nthItem.tag = number
            nthItem.target = nil
            tabMenu.addItem(nthItem)
        }
        tabMenu.addItem(.separator())
        let firstTabItem = NSMenuItem(title: "First Tab",
                                      action: #selector(MainWindowController.selectFirstTab(_:)),
                                      keyEquivalent: "")
        firstTabItem.target = nil
        let lastTabItem = NSMenuItem(title: "Last Tab",
                                     action: #selector(MainWindowController.selectLastTab(_:)),
                                     keyEquivalent: "")
        lastTabItem.target = nil
        tabMenu.addItem(firstTabItem)
        tabMenu.addItem(lastTabItem)
        tabMenu.addItem(.separator())
        let moveTabToStartItem = NSMenuItem(title: "Move Tab to Start",
                                            action: #selector(MainWindowController.moveTabToStart(_:)),
                                            keyEquivalent: "")
        moveTabToStartItem.target = nil
        let moveTabToEndItem = NSMenuItem(title: "Move Tab to End",
                                          action: #selector(MainWindowController.moveTabToEnd(_:)),
                                          keyEquivalent: "")
        moveTabToEndItem.target = nil
        tabMenu.addItem(moveTabToStartItem)
        tabMenu.addItem(moveTabToEndItem)
        // N++'s per-tab colour bars. The tag on each Apply item is the 1-based
        // palette index; validation puts a checkmark on the document's current
        // colour and disables Remove until one is set.
        tabMenu.addItem(.separator())
        for color in 1...TabColorPalette.colorCount {
            let colorItem = NSMenuItem(title: "Apply Color \(color)",
                                       action: #selector(MainWindowController.applyTabColor(_:)),
                                       keyEquivalent: "")
            colorItem.tag = color
            colorItem.target = nil
            tabMenu.addItem(colorItem)
        }
        let removeColorItem = NSMenuItem(title: "Remove Color",
                                         action: #selector(MainWindowController.removeTabColor(_:)),
                                         keyEquivalent: "")
        removeColorItem.target = nil
        tabMenu.addItem(removeColorItem)
        tabItem.submenu = tabMenu
        viewMenu.addItem(tabItem)
    }

    /// Ordinal labels for the nine numbered tab items ("1st"…"9th").
    private func tabOrdinal(_ number: Int) -> String {
        switch number {
        case 1: return "\(number)st"
        case 2: return "\(number)nd"
        case 3: return "\(number)rd"
        default: return "\(number)th"
        }
    }
}
