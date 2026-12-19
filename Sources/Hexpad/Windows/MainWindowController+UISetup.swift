import AppKit
import Foundation
import HexpadKit

struct PaneLayoutMetrics {
    let originX: CGFloat
    let width: CGFloat
    let height: CGFloat
    let topInset: CGFloat
    let statusHeight: CGFloat
    let tabBarHeight: CGFloat
    let hidesTabBar: Bool
}

extension MainWindowController {
    func setupUI() {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // Group 1. A pane owns its tab bar, scroll view and editor, so opening
        // group 2 later is the same construction plus a divider.
        view.addSubview(primaryPane.tabScrollView)
        view.addSubview(primaryPane.editor)
        wire(primaryPane)

        let status = StatusBar()
        view.addSubview(status)
        statusBar = status
        status.autoresizingMask = [.width, .maxYMargin]
        status.onToggleOverwriteMode = { [weak self] in
            self?.toggleOverwriteMode()
        }

        let find = FindBar()
        view.addSubview(find)
        findBar = find
        find.tabStoreRef = primaryPane.tabStore
        find.editorRef = primaryPane.editor
        find.setupObservers()

        let incremental = IncrementalSearchBar()
        incremental.onClose = { [weak self] in
            self?.incrementalSearchBarDidHide()
        }
        view.addSubview(incremental)
        incrementalSearchBar = incremental

        updateLayout()
    }
    func wire(_ pane: TabGroupPane) {
        pane.editor.textView.delegate = self
        let group = pane.group
        pane.editor.onViewportChange = { [weak self] in
            self?.handleViewportChange(in: group)
        }
        pane.editor.onAppearanceChange = { [weak self] in
            self?.handleAppearanceChange()
        }

        let ruler = pane.editor.ruler as? LineNumberGutter
        ruler?.setClickHandler { [weak self] charIndex, anchorCharIndex in
            self?.selectCharacter(charIndex, anchorCharIndex: anchorCharIndex)
        }
        ruler?.onToggleFold = { [weak self] line in
            _ = self?.editorContainer?.toggleFold(atLine: line)
        }
        ruler?.onExpandFoldSubtree = { [weak self] line in
            _ = self?.editorContainer?.expandFoldSubtree(atLine: line)
        }
        ruler?.onCollapseFoldSubtree = { [weak self] line in
            _ = self?.editorContainer?.collapseFoldSubtree(atLine: line)
        }

        pane.tabBar.onFocus = { [weak self] in
            self?.focusGroup(group)
        }
        pane.tabBar.onChange = { [weak self] in
            self?.handlePaneTabChange()
        }
        pane.tabBar.onNewTabRequested = { [weak self] in self?.addNewTab() }
        pane.tabBar.onSwitchTab = { [weak self] direction in
            if direction > 0 { self?.selectNextTab() } else { self?.selectPreviousTab() }
        }
        pane.tabBar.contextMenuProvider = { [weak self] index in
            guard let self else { return nil }
            // Every action and every validation reads the focused group's
            // activePane store. Focus this pane *before* building the menu so
            // a right-click in the other split group acts on that tab.
            self.focusGroup(group)
            return self.buildTabContextMenu(for: index)
        }
    }
    func buildTabContextMenu(for index: Int,
                             delegate: HexpadAppDelegate? = nil) -> NSMenu {
        let delegate = delegate ?? (NSApp.delegate as? HexpadAppDelegate)
        // `index` identifies the clicked tab for the caller; every action
        // itself runs against the focused group's selected document.
        let menu = NSMenu(title: "Tab")

        func delegateItem(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = delegate
            return item
        }
        func responderItem(_ title: String, _ action: Selector) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: "")
        }

        // Close group.
        menu.addItem(delegateItem("Close Tab", #selector(HexpadAppDelegate.closeTab)))
        menu.addItem(delegateItem("Close All Tabs", #selector(HexpadAppDelegate.closeAllTabs)))
        menu.addItem(delegateItem("Close All but Active Document",
                                  #selector(HexpadAppDelegate.closeAllButActiveDocument)))
        menu.addItem(delegateItem("Close All to the Left",
                                  #selector(HexpadAppDelegate.closeAllDocumentsToLeft)))
        menu.addItem(delegateItem("Close All to the Right",
                                  #selector(HexpadAppDelegate.closeAllDocumentsToRight)))
        menu.addItem(delegateItem("Close All Unchanged",
                                  #selector(HexpadAppDelegate.closeAllUnchangedDocuments)))

        menu.addItem(.separator())

        // Save / reload / print group. Rename… and Save a Copy As are the
        // same-day-shipped File-menu commands; delegate-targeted like Save /
        // Save As above so their validation and confirmations run through
        // HexpadAppDelegate.
        menu.addItem(delegateItem("Save", #selector(HexpadAppDelegate.saveFile)))
        menu.addItem(delegateItem("Save As...", #selector(HexpadAppDelegate.saveAsFile)))
        menu.addItem(delegateItem("Rename…", #selector(HexpadAppDelegate.renameFile(_:))))
        menu.addItem(delegateItem("Save a Copy As",
                                  #selector(HexpadAppDelegate.saveACopyAs(_:))))
        menu.addItem(responderItem("Reload from Disk",
                                   #selector(MainWindowController.reloadActiveDocument(_:))))
        menu.addItem(responderItem("Print…",
                                   #selector(MainWindowController.printDocument(_:))))

        menu.addItem(.separator())

        // Open Containing Folder group, identical leaves to File menu.
        let containingItem = NSMenuItem(title: "Open Containing Folder",
                                        action: nil,
                                        keyEquivalent: "")
        let containingMenu = NSMenu(title: "Open Containing Folder")
        containingMenu.addItem(responderItem(
            "Finder", #selector(HexpadAppDelegate.openContainingFolderInFinder(_:))))
        containingMenu.addItem(responderItem(
            "Terminal", #selector(HexpadAppDelegate.openContainingFolderInTerminal(_:))))
        containingItem.submenu = containingMenu
        menu.addItem(containingItem)

        menu.addItem(.separator())

        // Move group: Move to Trash is the File-menu command (delegate-targeted
        // like the other save/close items).
        menu.addItem(responderItem("Move to Other View",
                                   #selector(MainWindowController.moveToOtherView(_:))))
        // Clone to Other View only exists while the other view is open —
        // mirrors Move's validation but hides the item entirely when split is
        // closed (TabContextMenuTests pin the exact closed-split contents).
        if isSplitViewOpen {
            menu.addItem(responderItem("Clone to Other View",
                                       #selector(MainWindowController.cloneDocumentToOtherView(_:))))
        }
        menu.addItem(responderItem("Move Tab to Start",
                                   #selector(MainWindowController.moveTabToStart(_:))))
        menu.addItem(responderItem("Move Tab to End",
                                   #selector(MainWindowController.moveTabToEnd(_:))))
        menu.addItem(delegateItem("Move to Trash",
                                  #selector(HexpadAppDelegate.moveToTrash(_:))))

        // Notepad++ puts Read-Only near the end of the tab menu. The item is a
        // checkmarked toggle of the focused document; its state is read here so
        // the next hover shows the right value.
        let readOnlyItem = delegateItem("Read-Only",
                                        #selector(HexpadAppDelegate.toggleReadOnly))
        readOnlyItem.state = tabStore.selectedDocument?.isReadOnly == true ? .on : .off
        menu.addItem(readOnlyItem)

        menu.addItem(.separator())
        // Sort By: the same submenu builder as Window > Sort By — same ten
        // commands and representedObject/tag encoding — so the controller's
        // sortDocumentsBy(_:) handles them identically.
        menu.addItem(TabSortMenu.makeItem())
        return menu
    }
    func updateLayout() {
        guard let status = statusBar else { return }

        // Post-It and Distraction Free collapse the tab bar and status bar to
        // zero height: the layout slot disappears, not just the paint. The
        // views themselves are untouched apart from visibility. The Settings
        // "Show tab bar" preference collapses only the tab bar the same way.
        let chromeHidden = chromeMode != .normal
        let distractionFree = chromeMode == .distractionFree
        let tabBarVisible = !chromeHidden && preferences.showTabBar
        let tabBarHeight: CGFloat = tabBarVisible ? 32 : 0
        let statusHeight: CGFloat = chromeHidden ? 0 : 22

        // The find bar is a tool, but "only the editor" includes it while chrome
        // is hidden. Its own `isVisible` flag is preserved so leaving the mode
        // restores exactly what the user had open.
        let findVisible = !chromeHidden && (findBar?.isVisible ?? false)
        findBar?.isHidden = !findVisible
        let findHeight = findBar?.preferredHeight(for: view.bounds.width) ?? 36
        let topInset = tabBarHeight + (findVisible ? findHeight : 0)
        let height = view.bounds.height
        let width = view.bounds.width

        // The docked Function List reserves its width on the left. Like the
        // find bar it yields to the chrome-less modes without losing its own
        // visibility flag, so leaving Post-It/Distraction Free restores it.
        // Everything below (split halves, divider, find bar) keeps working
        // from the reduced content width.
        let functionListVisible = !chromeHidden && isFunctionListSidebarVisible
        let functionListWidth = functionListVisible ? FunctionListSidebarView.preferredWidth : 0

        // Distraction Free pads the text column ~15% on each side (N++'s wide
        // margins). The inset applies to the whole content area, so a split
        // view keeps both groups side by side inside the margins.
        let horizontalInset = distractionFree ? floor(width * 0.15) : 0
        let contentX = horizontalInset + functionListWidth
        let contentWidth = max(0, width - horizontalInset * 2 - functionListWidth)

        if let sidebar = functionListSidebar {
            sidebar.isHidden = !functionListVisible
            sidebar.frame = functionListVisible
                ? NSRect(x: horizontalInset,
                         y: statusHeight,
                         width: functionListWidth,
                         height: max(0, height - statusHeight))
                : .zero
        }

        // The divider is one point of chrome between the two groups. Keeping
        // the single-group widths untouched when the split is closed preserves
        // the original layout math exactly.
        let dividerWidth: CGFloat = isSplitViewOpen ? 1 : 0
        let primaryWidth = isSplitViewOpen
            ? max(0, floor((contentWidth - dividerWidth) / 2))
            : contentWidth

        layoutPane(
            primaryPane,
            metrics: PaneLayoutMetrics(
                originX: contentX,
                width: primaryWidth,
                height: height,
                topInset: topInset,
                statusHeight: statusHeight,
                tabBarHeight: tabBarHeight,
                hidesTabBar: !tabBarVisible
            )
        )

        let editorTop = height - topInset
        let editorHeight = max(editorTop - statusHeight, 100)

        if let secondary = secondaryPane {
            let secondaryOriginX = contentX + primaryWidth + dividerWidth
            layoutPane(
                secondary,
                metrics: PaneLayoutMetrics(
                    originX: secondaryOriginX,
                    width: max(0, contentWidth - primaryWidth - dividerWidth),
                    height: height,
                    topInset: topInset,
                    statusHeight: statusHeight,
                    tabBarHeight: tabBarHeight,
                    hidesTabBar: !tabBarVisible
                )
            )
            dividerView?.isHidden = false
            dividerView?.frame = NSRect(
                x: contentX + primaryWidth,
                y: statusHeight,
                width: dividerWidth,
                height: editorHeight
            )
        } else {
            dividerView?.isHidden = true
        }

        findBar?.frame = findVisible
            ? NSRect(
                x: contentX,
                y: max(statusHeight, height - topInset),
                width: contentWidth,
                height: findHeight
            )
            : .zero

        // Incremental search floats over the focused editor's top-right corner
        // instead of reserving layout space, so opening it never reflows text.
        if let incremental = incrementalSearchBar {
            incremental.isHidden = chromeHidden || !incremental.isVisible
            if incremental.isVisible && !chromeHidden {
                let editorFrame = activePane.editor.frame
                let barWidth = min(380, max(220, editorFrame.width - 16))
                let barOriginY = max(
                    statusHeight,
                    editorFrame.maxY - IncrementalSearchBar.preferredHeight - 6
                )
                incremental.frame = NSRect(
                    x: editorFrame.maxX - barWidth - 8,
                    y: barOriginY,
                    width: barWidth,
                    height: IncrementalSearchBar.preferredHeight
                )
            }
        }

        status.isHidden = chromeHidden
        status.frame = chromeHidden
            ? .zero
            : NSRect(x: 0, y: 0, width: width, height: statusHeight)
    }

    func layoutPane(_ pane: TabGroupPane, metrics: PaneLayoutMetrics) {
        if metrics.hidesTabBar {
            pane.tabScrollView.frame = .zero
            pane.tabScrollView.isHidden = true
            pane.tabBar.isHidden = true
        } else {
            pane.tabScrollView.isHidden = false
            pane.tabBar.isHidden = false
            pane.tabScrollView.frame = NSRect(
                x: metrics.originX,
                y: max(0, metrics.height - metrics.tabBarHeight),
                width: metrics.width,
                height: metrics.tabBarHeight
            )
            pane.tabBar.frame.size.height = metrics.tabBarHeight
            pane.tabBar.fitWidthToClip()
            pane.tabBar.updateOverflowState()
        }

        let editorTop = metrics.height - metrics.topInset
        let editorHeight = max(editorTop - metrics.statusHeight, 100)
        pane.editor.frame = NSRect(
            x: metrics.originX,
            y: metrics.statusHeight,
            width: metrics.width,
            height: editorHeight
        )
    }
    override func viewDidLayout() {
        super.viewDidLayout()
        updateLayout()
    }
}
