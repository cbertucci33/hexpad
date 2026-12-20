import AppKit
import HexpadKit
import Sparkle

extension HexpadAppDelegate {
    func makeAppMenu() -> NSMenu {
        let appSubMenu = NSMenu()
        let aboutItem = NSMenuItem(title: "About Hexpad",
                                   action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                   keyEquivalent: "")
        let checkForUpdatesItem = NSMenuItem(title: "Check for Updates…",
                                             action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                                             keyEquivalent: "")
        checkForUpdatesItem.target = updaterController
        let preferencesItem = NSMenuItem(title: "Preferences…", action: #selector(showPreferences), keyEquivalent: ",")
        preferencesItem.target = self
        // Notepad++ Settings > Style Configurator. No chord: Cmd+, belongs to
        // Preferences and the editor offers no other standard slot.
        let styleConfiguratorItem = NSMenuItem(title: "Style Configurator…",
                                               action: #selector(showStyleConfigurator),
                                               keyEquivalent: "")
        styleConfiguratorItem.target = self
        // Notepad++ Settings > Shortcut Mapper. Read-only in v1 (editing comes
        // in a later update). No chord: Cmd+, belongs to Preferences and no
        // other standard shortcut is free.
        let shortcutMapperItem = NSMenuItem(title: "Shortcut Mapper…",
                                            action: #selector(showShortcutMapper),
                                            keyEquivalent: "")
        shortcutMapperItem.target = self

        // Standard macOS Services submenu. The app registers NSServices in
        // Info.plist; assigning servicesMenu exposes them in this placeholder.
        let servicesItem = makeServicesItem()

        let hideItem = NSMenuItem(title: "Hide Hexpad",
                                  action: #selector(NSApplication.hide(_:)),
                                  keyEquivalent: "h")
        let hideOthersItem = NSMenuItem(title: "Hide Others",
                                        action: #selector(NSApplication.hideOtherApplications(_:)),
                                        keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        let showAllItem = NSMenuItem(title: "Show All",
                                     action: #selector(NSApplication.unhideAllApplications(_:)),
                                     keyEquivalent: "")
        let quitItem = NSMenuItem(title: "Quit Hexpad",
                                  action: #selector(NSApplication.terminate(_:)),
                                  keyEquivalent: "q")

        appSubMenu.addItem(aboutItem)
        appSubMenu.addItem(.separator())
        appSubMenu.addItem(checkForUpdatesItem)
        appSubMenu.addItem(.separator())
        appSubMenu.addItem(preferencesItem)
        appSubMenu.addItem(styleConfiguratorItem)
        appSubMenu.addItem(shortcutMapperItem)
        appSubMenu.addItem(.separator())
        appSubMenu.addItem(servicesItem)
        appSubMenu.addItem(.separator())
        appSubMenu.addItem(hideItem)
        appSubMenu.addItem(hideOthersItem)
        appSubMenu.addItem(showAllItem)
        appSubMenu.addItem(.separator())
        appSubMenu.addItem(quitItem)
        return appSubMenu
    }

    /// The placeholder Services item AppKit fills from the app's NSServices
    /// registrations.
    private func makeServicesItem() -> NSMenuItem {
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        return servicesItem
    }
}
