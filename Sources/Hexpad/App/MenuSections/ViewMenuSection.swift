import AppKit
import HexpadKit

extension HexpadAppDelegate {
    func makeViewMenu() -> NSMenu {
        let viewMenu = NSMenu(title: "View")
        addDisplayItems(to: viewMenu)
        addFoldItems(to: viewMenu)
        addZoomItems(to: viewMenu)
        addWindowModeItems(to: viewMenu)
        addSplitViewItems(to: viewMenu)
        addTabItem(to: viewMenu)
        addViewCurrentFileInItem(to: viewMenu)
        addFontsItem(to: viewMenu)
        addAppearanceItem(to: viewMenu)
        return viewMenu
    }

    /// Show Fonts (⌘T) opens the system font panel. Moved from the old
    /// one-item Format menu; the View menu is its natural home.
    private func addFontsItem(to viewMenu: NSMenu) {
        let showFontsItem = NSMenuItem(title: "Show Fonts",
                                       action: #selector(NSFontManager.orderFrontFontPanel(_:)),
                                       keyEquivalent: "t")
        showFontsItem.keyEquivalentModifierMask = [.command, .shift]
        showFontsItem.target = NSFontManager.shared
        viewMenu.addItem(showFontsItem)
    }

    /// Word wrap, Document Map, Show Symbol, and the panel toggles.
    private func addDisplayItems(to viewMenu: NSMenu) {
        addWordWrapAndDocumentMap(to: viewMenu)
        addShowSymbolItem(to: viewMenu)
        addPanelItems(to: viewMenu)
        viewMenu.addItem(.separator())
    }

    /// Word Wrap (with its saved keybinding override) and Document Map.
    private func addWordWrapAndDocumentMap(to viewMenu: NSMenu) {
        let wordWrapItem = NSMenuItem(title: "Word Wrap", action: #selector(toggleWordWrap), keyEquivalent: "y")
        wordWrapItem.target = self
        // These three view actions are registry identifiers too, so a saved
        // keybinding override applies even though the items keep their stable
        // selectors (and Fold All/Unfold All keep nil targets for validation).
        wordWrapItem.representedObject = "toggle-word-wrap"
        if let binding = KeybindingStore.resolvedBinding(for: "toggle-word-wrap") {
            wordWrapItem.keyEquivalent = binding.keyEquivalent
            wordWrapItem.keyEquivalentModifierMask = binding.modifierMask
        }
        viewMenu.addItem(wordWrapItem)
        // Off by default (Notepad++'s Document Map is opt-in). Routed like
        // Word Wrap; the checkmark comes from menu validation.
        let documentMapItem = NSMenuItem(title: "Document Map",
                                         action: #selector(toggleDocumentMap),
                                         keyEquivalent: "")
        documentMapItem.target = self
        viewMenu.addItem(documentMapItem)
    }

    /// View > Show Symbol: Notepad++'s whitespace/EOL/indent-guide toggles.
    /// The leaves are nil-targeted (unlike Word Wrap/Document Map) so the
    /// first responder chain reaches the app delegate, whose validation
    /// owns the checkmarks from the live global preference.
    private func addShowSymbolItem(to viewMenu: NSMenu) {
        let showSymbolItem = NSMenuItem(title: "Show Symbol", action: nil, keyEquivalent: "")
        let showSymbolMenu = NSMenu(title: "Show Symbol")
        let showWhitespaceItem = NSMenuItem(title: "Show Space and Tab",
                                            action: #selector(HexpadAppDelegate.toggleShowWhitespace),
                                            keyEquivalent: "")
        showWhitespaceItem.target = nil
        let showEOLItem = NSMenuItem(title: "Show End of Line",
                                     action: #selector(HexpadAppDelegate.toggleShowEOL),
                                     keyEquivalent: "")
        showEOLItem.target = nil
        let showAllItem = NSMenuItem(title: "Show All Characters",
                                     action: #selector(HexpadAppDelegate.toggleShowAllCharacters),
                                     keyEquivalent: "")
        showAllItem.target = nil
        // Wave 4A: the two remaining N++ Show Symbol leaves. Targeted at the
        // app delegate (not nil-targeted) so their checkmarks can be owned here
        // without touching the shared Preferences struct or the controller's
        // large validateMenuItem, both owned by other lanes.
        let showControlCharsItem = NSMenuItem(
            title: "Show Non-Printing Characters",
            action: #selector(HexpadAppDelegate.toggleShowControlCharacters(_:)),
            keyEquivalent: "")
        showControlCharsItem.target = self
        showControlCharsItem.state = ShowSymbolExtras.showControlCharacters ? .on : .off
        let showWrapSymbolItem = NSMenuItem(
            title: "Show Wrap Symbol",
            action: #selector(HexpadAppDelegate.toggleShowWrapSymbol(_:)),
            keyEquivalent: "")
        showWrapSymbolItem.target = self
        showWrapSymbolItem.state = ShowSymbolExtras.showWrapSymbol ? .on : .off
        let showIndentGuideItem = NSMenuItem(title: "Show Indent Guide",
                                             action: #selector(HexpadAppDelegate.toggleShowIndentGuide),
                                             keyEquivalent: "")
        showIndentGuideItem.target = nil
        showSymbolMenu.addItem(showWhitespaceItem)
        showSymbolMenu.addItem(showEOLItem)
        showSymbolMenu.addItem(showAllItem)
        showSymbolMenu.addItem(showControlCharsItem)
        showSymbolMenu.addItem(showWrapSymbolItem)
        showSymbolMenu.addItem(.separator())
        showSymbolMenu.addItem(showIndentGuideItem)
        showSymbolItem.submenu = showSymbolMenu
        viewMenu.addItem(showSymbolItem)
    }

    /// The Function List / Document List items and Folder as Workspace.
    private func addPanelItems(to viewMenu: NSMenu) {
        // Notepad++ toggles the Function List with Ctrl+F12; the macOS
        // convention is the same chord with Command. F12 alone is left to the
        // system (Mission Control/Launchpad on some setups). The item is
        // nil-targeted so MainWindowController validates it against the open
        // document and can check it while the panel is visible.
        let functionListItem = NSMenuItem(title: "Function List",
                                          action: #selector(MainWindowController.toggleFunctionList(_:)),
                                          keyEquivalent: "\u{F70F}")
        functionListItem.keyEquivalentModifierMask = [.command]
        functionListItem.target = nil
        // The original floating form, now a separate command: the plain
        // Function List item docks. No chord; Cmd+F12 stays with the docked
        // toggle. Nil-targeted for the same validation as its sibling.
        let floatingFunctionListItem = NSMenuItem(
            title: "Function List (Floating Window)",
            action: #selector(MainWindowController.toggleFloatingFunctionList(_:)),
            keyEquivalent: "")
        floatingFunctionListItem.target = nil
        // View > Document List (N++ panel listing every open document).
        let documentListItem = NSMenuItem(title: "Document List",
                                          action: #selector(MainWindowController.toggleDocumentList(_:)),
                                          keyEquivalent: "")
        documentListItem.target = nil
        viewMenu.addItem(documentListItem)
        viewMenu.addItem(functionListItem)
        viewMenu.addItem(floatingFunctionListItem)
        // Wave 6: Folder as Workspace's toggle. The panel itself shipped earlier
        // (openFolderAsWorkspace), but the View menu had no on/off item. Check-
        // marked like Document Map; checkmark + enablement come from validation
        // reading the live panel visibility.
        let workspaceItem = NSMenuItem(title: "Folder as Workspace",
                                       action: #selector(MainWindowController.toggleWorkspacePanel(_:)),
                                       keyEquivalent: "")
        workspaceItem.target = nil
        viewMenu.addItem(workspaceItem)
    }

    /// Folding commands: Fold/Unfold All, per-level commands, and Hide/Unhide
    /// Lines.
    private func addFoldItems(to viewMenu: NSMenu) {
        addFoldAllItems(to: viewMenu)
        addFoldLevelItems(to: viewMenu)
        addHideLinesItems(to: viewMenu)
        viewMenu.addItem(.separator())
    }

    /// Fold All / Unfold All and the current-level pair.
    private func addFoldAllItems(to viewMenu: NSMenu) {
        // Notepad++ folding convention (Alt+0 / Alt+Shift+0) expressed with
        // Option. Both are nil-targeted so MainWindowController disables them
        // when the selected document has no foldable ranges.
        let foldAllItem = NSMenuItem(title: "Fold All",
                                     action: #selector(MainWindowController.foldAll(_:)),
                                     keyEquivalent: "0")
        foldAllItem.keyEquivalentModifierMask = [.option]
        foldAllItem.target = nil
        foldAllItem.representedObject = "fold-all"
        if let binding = KeybindingStore.resolvedBinding(for: "fold-all") {
            foldAllItem.keyEquivalent = binding.keyEquivalent
            foldAllItem.keyEquivalentModifierMask = binding.modifierMask
        }
        let unfoldAllItem = NSMenuItem(title: "Unfold All",
                                       action: #selector(MainWindowController.unfoldAll(_:)),
                                       keyEquivalent: "0")
        unfoldAllItem.keyEquivalentModifierMask = [.option, .shift]
        unfoldAllItem.target = nil
        unfoldAllItem.representedObject = "unfold-all"
        if let binding = KeybindingStore.resolvedBinding(for: "unfold-all") {
            unfoldAllItem.keyEquivalent = binding.keyEquivalent
            unfoldAllItem.keyEquivalentModifierMask = binding.modifierMask
        }
        // V19b fold-level commands. N++ groups them under Fold All/Unfold All;
        // on macOS they sit next to the existing pair. All are nil-targeted so
        // MainWindowController disables them without a foldable document.
        // Current Level targets the innermost fold containing the caret line.
        let foldCurrentLevelItem = NSMenuItem(title: "Fold Current Level",
                                              action: #selector(MainWindowController.foldCurrentLevel(_:)),
                                              keyEquivalent: "")
        foldCurrentLevelItem.target = nil
        configureFoldCommandItem(foldCurrentLevelItem, identifier: "fold-current-level")
        let unfoldCurrentLevelItem = NSMenuItem(title: "Unfold Current Level",
                                                action: #selector(MainWindowController.unfoldCurrentLevel(_:)),
                                                keyEquivalent: "")
        unfoldCurrentLevelItem.target = nil
        configureFoldCommandItem(unfoldCurrentLevelItem, identifier: "unfold-current-level")
        viewMenu.addItem(foldAllItem)
        viewMenu.addItem(unfoldAllItem)
        viewMenu.addItem(foldCurrentLevelItem)
        viewMenu.addItem(unfoldCurrentLevelItem)
    }

    /// Fold Level 1...8 and Unfold Level 1...8 submenus.
    private func addFoldLevelItems(to viewMenu: NSMenu) {
        // The tag on each leaf is the 1-based nesting depth the controller
        // forwards to the registry (`fold-level-1` ... `fold-level-8`).
        let foldLevelItem = NSMenuItem(title: "Fold Level", action: nil, keyEquivalent: "")
        let foldLevelMenu = NSMenu(title: "Fold Level")
        for level in 1...8 {
            let item = NSMenuItem(title: "Fold Level \(level)",
                                  action: #selector(MainWindowController.foldLevel(_:)),
                                  keyEquivalent: "")
            item.tag = level
            item.target = nil
            configureFoldCommandItem(item, identifier: "fold-level-\(level)")
            foldLevelMenu.addItem(item)
        }
        foldLevelItem.submenu = foldLevelMenu
        let unfoldLevelItem = NSMenuItem(title: "Unfold Level", action: nil, keyEquivalent: "")
        let unfoldLevelMenu = NSMenu(title: "Unfold Level")
        for level in 1...8 {
            let item = NSMenuItem(title: "Unfold Level \(level)",
                                  action: #selector(MainWindowController.unfoldLevel(_:)),
                                  keyEquivalent: "")
            item.tag = level
            item.target = nil
            configureFoldCommandItem(item, identifier: "unfold-level-\(level)")
            unfoldLevelMenu.addItem(item)
        }
        unfoldLevelItem.submenu = unfoldLevelMenu
        viewMenu.addItem(foldLevelItem)
        viewMenu.addItem(unfoldLevelItem)
    }

    /// Notepad++'s Hide Lines / Unhide Lines.
    private func addHideLinesItems(to viewMenu: NSMenu) {
        // Both nil-targeted so the controller disables Unhide when nothing is
        // hidden and Hide when no document is open.
        let hideLinesItem = NSMenuItem(title: "Hide Lines",
                                       action: #selector(MainWindowController.hideLines(_:)),
                                       keyEquivalent: "")
        hideLinesItem.target = nil
        viewMenu.addItem(hideLinesItem)
        let unhideLinesItem = NSMenuItem(title: "Unhide Lines",
                                         action: #selector(MainWindowController.unhideLines(_:)),
                                         keyEquivalent: "")
        unhideLinesItem.target = nil
        viewMenu.addItem(unhideLinesItem)
    }

    /// The zoom group.
    private func addZoomItems(to viewMenu: NSMenu) {
        let zoomInItem = NSMenuItem(title: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        zoomInItem.target = self
        let zoomOutItem = NSMenuItem(title: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        zoomOutItem.target = self
        // View > Synchronize Across Views. Sits inside the zoom group (the
        // app has no Zoom submenu; N++ parity treats Zoom In/Out/Reset Zoom
        // plus this toggle as the zoom block). Placed between Zoom Out and
        // Reset Zoom: MenuWiringTests pins that Reset Zoom leads the zoom
        // group, so nothing may be inserted after it. Nil-targeted; the
        // checkmark mirrors the stored state via
        // MainWindowController.validateMenuItem.
        let synchronizeZoomItem = NSMenuItem(title: "Synchronize Across Views",
                                             action: #selector(MainWindowController.toggleZoomSynchronize(_:)),
                                             keyEquivalent: "")
        synchronizeZoomItem.target = nil
        let resetZoomItem = NSMenuItem(title: "Reset Zoom", action: #selector(resetZoom), keyEquivalent: "0")
        resetZoomItem.target = self
        viewMenu.addItem(zoomInItem)
        viewMenu.addItem(zoomOutItem)
        viewMenu.addItem(synchronizeZoomItem)
        viewMenu.addItem(resetZoomItem)
        viewMenu.addItem(.separator())
    }

    /// V19e window modes (N++ View menu parity).
    private func addWindowModeItems(to viewMenu: NSMenu) {
        // All three are nil-targeted so MainWindowController owns both the
        // action and the per-window checkmark. Menu-only: KEYBINDINGS.md has
        // no Insert/Windows-only keys and these modes have no established
        // macOS chord.
        let alwaysOnTopItem = NSMenuItem(title: "Always on Top",
                                         action: #selector(MainWindowController.toggleAlwaysOnTop(_:)),
                                         keyEquivalent: "")
        alwaysOnTopItem.target = nil
        viewMenu.addItem(alwaysOnTopItem)
        let postItItem = NSMenuItem(title: "Post-It",
                                    action: #selector(MainWindowController.togglePostIt(_:)),
                                    keyEquivalent: "")
        postItItem.target = nil
        viewMenu.addItem(postItItem)
        let distractionFreeItem = NSMenuItem(title: "Distraction Free Mode",
                                             action: #selector(MainWindowController.toggleDistractionFreeMode(_:)),
                                             keyEquivalent: "")
        distractionFreeItem.target = nil
        viewMenu.addItem(distractionFreeItem)
        viewMenu.addItem(.separator())
    }

    /// Split-view commands and the document switcher.
    private func addSplitViewItems(to viewMenu: NSMenu) {
        // Split view: group 2 starts empty and tabs are dragged into it. The
        // item is nil-targeted so MainWindowController owns both the action and
        // the open/closed checkmark.
        let splitViewItem = NSMenuItem(title: "Toggle Split View",
                                       action: #selector(MainWindowController.toggleSplitView(_:)),
                                       keyEquivalent: "2")
        splitViewItem.keyEquivalentModifierMask = [.command, .shift]
        splitViewItem.target = nil
        viewMenu.addItem(splitViewItem)
        // Both are nil-targeted too: validation disables them while the split
        // is closed (sync has nothing to pair, and there is no other view).
        let synchronizeScrollItem = NSMenuItem(title: "Synchronize Scrolling",
                                               action: #selector(MainWindowController.toggleSynchronizeScrolling(_:)),
                                               keyEquivalent: "")
        synchronizeScrollItem.target = nil
        viewMenu.addItem(synchronizeScrollItem)
        let moveToOtherViewItem = NSMenuItem(title: "Move to Other View",
                                             action: #selector(MainWindowController.moveToOtherView(_:)),
                                             keyEquivalent: "")
        moveToOtherViewItem.target = nil
        viewMenu.addItem(moveToOtherViewItem)
        // Notepad++-style document switcher. Ctrl+Tab is the native in-app
        // chord (Cmd+Tab belongs to the system app switcher).
        let documentSwitcherItem = NSMenuItem(title: "Document Switcher…",
                                              action: #selector(MainWindowController.showDocumentSwitcher(_:)),
                                              keyEquivalent: "\t")
        documentSwitcherItem.keyEquivalentModifierMask = [.control]
        documentSwitcherItem.target = nil
        viewMenu.addItem(documentSwitcherItem)
        // AppKit allows one chord per menu item, so Ctrl+Shift+Tab is a second,
        // hidden item with the same action. `allowsKeyEquivalentWhenHidden`
        // keeps it live without cluttering the menu.
        let documentSwitcherBackItem = NSMenuItem(title: "Document Switcher",
                                                  action: #selector(MainWindowController.showDocumentSwitcher(_:)),
                                                  keyEquivalent: "\t")
        documentSwitcherBackItem.keyEquivalentModifierMask = [.control, .shift]
        documentSwitcherBackItem.target = nil
        documentSwitcherBackItem.isHidden = true
        documentSwitcherBackItem.allowsKeyEquivalentWhenHidden = true
        viewMenu.addItem(documentSwitcherBackItem)
    }

    /// View > View Current File In > Default Browser: hand the selected
    /// document to the system browser via Launch Services.
    private func addViewCurrentFileInItem(to viewMenu: NSMenu) {
        // The section parent is actionless; the Default Browser leaf owns the
        // selector and is nil-targeted so validation can disable it for
        // untitled docs.
        let viewCurrentFileInItem = NSMenuItem(title: "View Current File In", action: nil, keyEquivalent: "")
        let viewCurrentFileInMenu = NSMenu(title: "View Current File In")
        let defaultBrowserItem = NSMenuItem(title: "Default Browser",
                                             action: #selector(HexpadAppDelegate.viewCurrentFileInBrowser(_:)),
                                             keyEquivalent: "")
        defaultBrowserItem.target = nil
        viewCurrentFileInMenu.addItem(defaultBrowserItem)
        viewCurrentFileInItem.submenu = viewCurrentFileInMenu
        viewMenu.addItem(viewCurrentFileInItem)
        viewMenu.addItem(.separator())
    }

    /// The Appearance submenu, kept last in the View menu.
    private func addAppearanceItem(to viewMenu: NSMenu) {
        let appearanceItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Appearance")
        let useSystemItem = NSMenuItem(title: "Use System",
                                       action: #selector(setAppearanceSystem),
                                       keyEquivalent: "")
        useSystemItem.target = self
        useSystemItem.tag = 0
        let lightItem = NSMenuItem(title: "Light", action: #selector(setAppearanceLight), keyEquivalent: "")
        lightItem.target = self
        lightItem.tag = 1
        let darkItem = NSMenuItem(title: "Dark", action: #selector(setAppearanceDark), keyEquivalent: "")
        darkItem.target = self
        darkItem.tag = 2
        appearanceMenu.addItem(useSystemItem)
        appearanceMenu.addItem(lightItem)
        appearanceMenu.addItem(darkItem)
        appearanceItem.submenu = appearanceMenu
        self.appearanceMenu = appearanceMenu
        updateAppearanceCheckmarks()
        // Document statistics live in Tools > Document Summary… only.
        // One home for the dialog keeps the menu unambiguous. Tools is
        // where N++ users look for document utilities.
        viewMenu.addItem(appearanceItem)
    }

    /// Marks a fold-level menu leaf as a registry command and applies a saved
    /// keybinding override, if any. The selector and nil target stay stable so
    /// validation reaches MainWindowController.
    private func configureFoldCommandItem(_ item: NSMenuItem, identifier: String) {
        item.representedObject = identifier
        if let binding = KeybindingStore.resolvedBinding(for: identifier) {
            item.keyEquivalent = binding.keyEquivalent
            item.keyEquivalentModifierMask = binding.modifierMask
        }
    }
}
