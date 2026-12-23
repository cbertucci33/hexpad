import AppKit
import HexpadKit

extension HexpadAppDelegate {
    func makeEditMenu() -> NSMenu {
        let editMenu = NSMenu(title: "Edit")
        let undoItem = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        let cutItem = NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        let copyItem = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let pasteItem = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let selectAllItem = NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let emojiItem = NSMenuItem(title: "Emoji & Symbols",
                                   action: #selector(NSApplication.orderFrontCharacterPalette(_:)),
                                   keyEquivalent: " ")
        emojiItem.keyEquivalentModifierMask = [.command, .control]
        let findItem = NSMenuItem(title: "Find...", action: #selector(toggleFindBar), keyEquivalent: "f")
        findItem.target = self

        // Notepad++ nests the path-copying commands right under Copy. All five
        // share one action; the tag selects the variant (and drives validation).
        let copyPathItem = makeCopyPathItem()

        // Wave 5B: Notepad++'s Edit > Change History. Rows depend on the
        // focused document and change on every save/typing burst, so the
        // submenu is rebuilt from the controller's Kit model whenever it opens
        // (NSMenuDelegate conformance at the bottom of this file). With no
        // history it shows a single disabled "No History" row.
        let changeHistoryItem = makeChangeHistoryItem()

        // Notepad++ nests the eight text-case conversions under Edit >
        // Convert Case to. They run through the shared registry command path,
        // so validation (no-op cases disabled) and macro recording match the
        // other editor commands.
        let convertCaseItem = makeConvertCaseItem()

        // Notepad++ nests Increase/Decrease Line Indent under Edit > Indent.
        // Cmd+] / Cmd+[ are the standard Mac editor chords; the Window menu's
        // Cmd+Shift+] / Cmd+Shift+[ previous/next-tab items are the shifted
        // variants, so there is no collision. The target reads the focused
        // controller's Preferences at action time and passes the tabs-vs-spaces
        // policy through the command's macro-style parameter, keeping the
        // single registry/undo path.
        let indentItem = makeIndentItem()

        // Notepad++ nests its three Date Time inserts under Edit > Insert >
        // Date Time. The short/long commands format the current clock when they
        // run; the customized one receives the live Settings pattern through
        // the same parameter path the Indent commands use, so a macro replay
        // reproduces the format the user had at record time.
        let insertItem = makeInsertItem()

        // Wave 3A: Notepad++ groups comment toggles, blank operations and the
        // non-bookmarked-line removal under Edit. The block-comment leaf is
        // nil-targeted but uses a parameter-carrying action: one menu serves
        // every tab, so the focused language's delimiter pair must be resolved
        // when the item runs, not when this menu is built. Recording,
        // validation and the single undo path still run through the registry.
        // The controller disables the item when the grammar declares no pair;
        // no C-family default is ever guessed.
        let commentItem = makeCommentItem()
        editMenu.addItem(commentItem)

        let blankOpsItem = makeBlankOpsItem()
        editMenu.addItem(blankOpsItem)
        // Line Operations lives under Edit, matching Notepad++.
        editMenu.addItem(makeLineOpsItem())

        // Notepad++ files this command under Search > Bookmark. That menu
        // section is owned by another lane, so the Edit mirror carries the same
        // registry command and bookmark selector.
        let bookmarkOpsItem = makeBookmarkOpsItem()
        editMenu.addItem(bookmarkOpsItem)

        editMenu.addItem(undoItem)
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(cutItem)
        editMenu.addItem(copyItem)
        editMenu.addItem(copyPathItem)
        editMenu.addItem(pasteItem)
        editMenu.addItem(selectAllItem)
        editMenu.addItem(emojiItem)
        editMenu.addItem(.separator())
        editMenu.addItem(convertCaseItem)
        editMenu.addItem(indentItem)
        editMenu.addItem(insertItem)
        editMenu.addItem(.separator())
        editMenu.addItem(findItem)
        editMenu.addItem(.separator())
        let characterPanelItem = NSMenuItem(title: "Character Panel…",
                                           action: #selector(HexpadAppDelegate.toggleCharacterPanel),
                                           keyEquivalent: "")
        characterPanelItem.target = self
        editMenu.addItem(characterPanelItem)
        editMenu.addItem(changeHistoryItem)
        // Notepad++ puts Read-Only near the end of Edit. Two delegate-targeted
        // entries: one toggles the focused document, the other applies the
        // focused document's NEW state to every open tab in both split groups.
        // Both are stored on the delegate so checkmarks can be refreshed from
        // the controller's tab-switch path as well as from menu validation.
        addReadOnlyItems(to: editMenu)
        editMenu.addItem(makeSpellingItem())
        return editMenu
    }

    /// The Read-Only / Read-Only for All Documents pair, retained on the
    /// delegate for checkmark refreshes.
    private func addReadOnlyItems(to editMenu: NSMenu) {
        editMenu.addItem(.separator())
        let readOnlyItem = NSMenuItem(title: "Read-Only",
                                      action: #selector(HexpadAppDelegate.toggleReadOnly),
                                      keyEquivalent: "")
        readOnlyItem.target = self
        let readOnlyAllItem = NSMenuItem(title: "Read-Only for All Documents",
                                         action: #selector(HexpadAppDelegate.toggleReadOnlyForAll),
                                         keyEquivalent: "")
        readOnlyAllItem.target = self
        readOnlyMenuItem = readOnlyItem
        readOnlyAllMenuItem = readOnlyAllItem
        editMenu.addItem(readOnlyItem)
        editMenu.addItem(readOnlyAllItem)
    }

    /// Edit > Copy to Clipboard and its five path variants. The item tag is
    /// the variant's raw value, so one action serves them all.
    private func makeCopyPathItem() -> NSMenuItem {
        let copyPathItem = NSMenuItem(title: "Copy to Clipboard", action: nil, keyEquivalent: "")
        let copyPathMenu = NSMenu(title: "Copy to Clipboard")
        let pathVariants: [(CopyPathVariant, String)] = [
            (.currentFullPath, "Copy Current Full File Path"),
            (.currentFilename, "Copy Current Filename"),
            (.currentDirectory, "Copy Current Dir. Path"),
            (.allFilenames, "Copy All Filenames"),
            (.allPaths, "Copy All File Paths")
        ]
        for (variant, title) in pathVariants {
            let item = NSMenuItem(title: title,
                                  action: #selector(copyPathToClipboard(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.tag = variant.rawValue
            copyPathMenu.addItem(item)
        }
        copyPathItem.submenu = copyPathMenu
        return copyPathItem
    }

    /// Edit > Change History. The rows are rebuilt by the menu delegate every
    /// time the submenu opens.
    private func makeChangeHistoryItem() -> NSMenuItem {
        let changeHistoryItem = NSMenuItem(title: Self.changeHistoryTitle,
                                           action: nil, keyEquivalent: "")
        let changeHistoryMenu = NSMenu(title: Self.changeHistoryTitle)
        changeHistoryMenu.delegate = self
        changeHistoryItem.submenu = changeHistoryMenu
        Self.populateChangeHistoryMenu(changeHistoryMenu, controller: activeController)
        return changeHistoryItem
    }

    /// Edit > Convert Case to, one leaf per registry case command.
    private func makeConvertCaseItem() -> NSMenuItem {
        let convertCaseItem = NSMenuItem(title: "Convert Case to", action: nil, keyEquivalent: "")
        let convertCaseMenu = NSMenu(title: "Convert Case to")
        for command in CommandRegistry.default.caseCommands {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            convertCaseMenu.addItem(item)
        }
        convertCaseItem.submenu = convertCaseMenu
        return convertCaseItem
    }

    /// Edit > Indent, one leaf per registry indent command with the standard
    /// bracket chords attached.
    private func makeIndentItem() -> NSMenuItem {
        let indentItem = NSMenuItem(title: "Indent", action: nil, keyEquivalent: "")
        let indentMenu = NSMenu(title: "Indent")
        for command in CommandRegistry.default.indentCommands {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(performIndentCommand(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = command.identifier
            switch command.identifier {
            case "indent-increase":
                item.keyEquivalent = "]"
                item.keyEquivalentModifierMask = [.command]
            case "indent-decrease":
                item.keyEquivalent = "["
                item.keyEquivalentModifierMask = [.command]
            default:
                break
            }
            indentMenu.addItem(item)
        }
        indentItem.submenu = indentMenu
        return indentItem
    }

    /// Edit > Insert > Date Time, one leaf per registry date command.
    private func makeInsertItem() -> NSMenuItem {
        let insertItem = NSMenuItem(title: "Insert", action: nil, keyEquivalent: "")
        let insertMenu = NSMenu(title: "Insert")
        let dateTimeItem = NSMenuItem(title: "Date Time", action: nil, keyEquivalent: "")
        let dateTimeMenu = NSMenu(title: "Date Time")
        for command in CommandRegistry.default.dateCommands {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(performDateInsertCommand(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = command.identifier
            dateTimeMenu.addItem(item)
        }
        dateTimeItem.submenu = dateTimeMenu
        insertMenu.addItem(dateTimeItem)
        insertItem.submenu = insertMenu
        return insertItem
    }

    /// Edit > Comment/Uncomment, one leaf per registry comment command.
    private func makeCommentItem() -> NSMenuItem {
        let commentItem = NSMenuItem(title: "Comment/Uncomment", action: nil, keyEquivalent: "")
        let commentMenu = NSMenu(title: "Comment/Uncomment")
        for command in CommandRegistry.default.commentCommands {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommentCommand(_:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            commentMenu.addItem(item)
        }
        commentItem.submenu = commentMenu
        return commentItem
    }

    /// Edit > Blank Operations, one leaf per registry blank-op command.
    private func makeBlankOpsItem() -> NSMenuItem {
        let blankOpsItem = NSMenuItem(title: "Blank Operations", action: nil, keyEquivalent: "")
        let blankOpsMenu = NSMenu(title: "Blank Operations")
        for command in CommandRegistry.default.blankOpCommands {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            blankOpsMenu.addItem(item)
        }
        blankOpsItem.submenu = blankOpsMenu
        return blankOpsItem
    }

    /// Edit > Line Operations, the registry's line-op command group.
    private func makeLineOpsItem() -> NSMenuItem {
        let lineOpsItem = NSMenuItem(title: "Line Operations", action: nil, keyEquivalent: "")
        lineOpsItem.submenu = makeLineOpsMenu()
        return lineOpsItem
    }

    /// Edit > Bookmark, mirroring the registry's bookmark line-op group.
    private func makeBookmarkOpsItem() -> NSMenuItem {
        let bookmarkOpsItem = NSMenuItem(title: "Bookmark", action: nil, keyEquivalent: "")
        let bookmarkOpsMenu = NSMenu(title: "Bookmark")
        for command in CommandRegistry.default.bookmarkLineOpCommands {
            let item = NSMenuItem(title: command.title,
                                  action: #selector(MainWindowController.performBookmarkCommand(withIdentifier:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = command.identifier
            bookmarkOpsMenu.addItem(item)
        }
        bookmarkOpsItem.submenu = bookmarkOpsMenu
        return bookmarkOpsItem
    }

    /// Edit > Spelling, choosing the global spell-check scope.
    private func makeSpellingItem() -> NSMenuItem {
        let spellingItem = NSMenuItem(title: "Spelling", action: nil, keyEquivalent: "")
        let spellingMenu = NSMenu(title: "Spelling")
        for (title, mode) in [("Off", "off"), ("All Text", "all"), ("Comments Only", "commentsOnly")] {
            let item = NSMenuItem(title: title,
                                  action: #selector(MainWindowController.setSpellCheckMode(_:)),
                                  keyEquivalent: "")
            item.target = nil
            item.representedObject = mode
            spellingMenu.addItem(item)
        }
        spellingItem.submenu = spellingMenu
        return spellingItem
    }

    /// Mirrors the focused document's read-only flag onto both Edit items.
    /// Called by menu validation and by the controller whenever the focused tab
    /// changes, so the checkmark is correct even before the menu next opens.
    func updateReadOnlyCheckmarks() {
        let isReadOnly = activeController?.tabStore.selectedDocument?.isReadOnly == true
        let state: NSControl.StateValue = isReadOnly ? .on : .off
        readOnlyMenuItem?.state = state
        readOnlyAllMenuItem?.state = state
    }

    /// Runs an Edit > Indent item against the focused window with the user's
    /// live tab policy.
    ///
    /// The menu item keeps the registry identifier in `representedObject`; the
    /// Preferences policy is encoded as the command parameter so macro replay
    /// reproduces the same indentation without the Kit reading app state.
    @objc private func performIndentCommand(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String,
              let controller = indentTargetController else {
            return
        }
        let settings = IndentSettings(tabSize: controller.preferences.tabSize,
                                      useTabs: controller.preferences.useTabs)
        controller.performCommand(identifier: identifier, parameter: settings.parameter)
    }

    /// Runs an Edit > Insert > Date Time item against the focused window. The
    /// customized entry passes the live Settings pattern to the registry; the
    /// two fixed styles read only the clock.
    @objc func performDateInsertCommand(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String,
              let controller = indentTargetController else { return }
        let parameter = identifier == "insert-datetime-custom"
            ? controller.preferences.dateFormatString
            : nil
        controller.performCommand(identifier: identifier, parameter: parameter)
    }

    /// The controller for the focused window, falling back to the main window
    /// and then any open Hexpad window when a panel owns key status.
    private var indentTargetController: MainWindowController? {
        if let controller = NSApp.keyWindow?.contentViewController as? MainWindowController {
            return controller
        }
        if let controller = NSApp.mainWindow?.contentViewController as? MainWindowController {
            return controller
        }
        return NSApp.windows.lazy.compactMap { $0.contentViewController as? MainWindowController }.first
    }
}

// MARK: - Edit > Change History (Wave 5B)

extension HexpadAppDelegate {

    static let changeHistoryTitle = "Change History"

    /// Rebuilds the submenu from the focused document's history. Kept as a
    /// static, controller-driven seam so tests can verify the rows without
    /// opening a real menu (and so `menuNeedsUpdate` stays a two-line shim).
    static func populateChangeHistoryMenu(_ menu: NSMenu, controller: MainWindowController?) {
        menu.removeAllItems()

        let entries: [ChangeHistoryEntry]
        if let controller, let document = controller.tabStore.selectedDocument {
            entries = controller.history(for: document).menuEntries
        } else {
            entries = []
        }

        guard !entries.isEmpty else {
            let empty = NSMenuItem(title: "No History", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }

        for entry in entries {
            // Only saved rows have a snapshot to revert to; modified rows are
            // shown for parity with N++ but stay greyed out.
            let canRevert = entry.isSaved
            let item = NSMenuItem(title: entry.title,
                                  action: canRevert
                                      ? #selector(MainWindowController.revertToHistoryEntry(_:))
                                      : nil,
                                  keyEquivalent: "")
            item.isEnabled = canRevert
            item.target = canRevert ? controller : nil
            item.representedObject = entry
            menu.addItem(item)
        }
    }
}
