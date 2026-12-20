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
        let menu = NSMenu(title: "Tab")

        func delegateItem(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = delegate
            return item
        }
        func responderItem(_ title: String, _ action: Selector) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: "")
        }

        addTabCloseMenuItems(to: menu, delegateItem: delegateItem)
        menu.addItem(.separator())
        addTabSaveMenuItems(to: menu, delegateItem: delegateItem, responderItem: responderItem)
        menu.addItem(.separator())
        menu.addItem(makeOpenContainingFolderMenuItem(responderItem: responderItem))
        menu.addItem(.separator())
        addTabMoveMenuItems(to: menu, delegateItem: delegateItem, responderItem: responderItem)
        menu.addItem(.separator())
        menu.addItem(TabSortMenu.makeItem())
        return menu
    }

    private func addTabCloseMenuItems(to menu: NSMenu,
                                      delegateItem: (String, Selector) -> NSMenuItem) {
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
    }

    private func addTabSaveMenuItems(to menu: NSMenu,
                                     delegateItem: (String, Selector) -> NSMenuItem,
                                     responderItem: (String, Selector) -> NSMenuItem) {
        menu.addItem(delegateItem("Save", #selector(HexpadAppDelegate.saveFile)))
        menu.addItem(delegateItem("Save As...", #selector(HexpadAppDelegate.saveAsFile)))
        menu.addItem(delegateItem("Rename…", #selector(HexpadAppDelegate.renameFile(_:))))
        menu.addItem(delegateItem("Save a Copy As", #selector(HexpadAppDelegate.saveACopyAs(_:))))
        menu.addItem(responderItem("Reload from Disk", #selector(MainWindowController.reloadActiveDocument(_:))))
        menu.addItem(responderItem("Print…", #selector(MainWindowController.printDocument(_:))))
    }

    private func makeOpenContainingFolderMenuItem(
        responderItem: (String, Selector) -> NSMenuItem
    ) -> NSMenuItem {
        let containingItem = NSMenuItem(title: "Open Containing Folder", action: nil, keyEquivalent: "")
        let containingMenu = NSMenu(title: "Open Containing Folder")
        containingMenu.addItem(responderItem("Finder",
                                             #selector(HexpadAppDelegate.openContainingFolderInFinder(_:))))
        containingMenu.addItem(responderItem("Terminal",
                                             #selector(HexpadAppDelegate.openContainingFolderInTerminal(_:))))
        containingItem.submenu = containingMenu
        return containingItem
    }

    private func addTabMoveMenuItems(to menu: NSMenu,
                                     delegateItem: (String, Selector) -> NSMenuItem,
                                     responderItem: (String, Selector) -> NSMenuItem) {
        menu.addItem(responderItem("Move to Other View",
                                   #selector(MainWindowController.moveToOtherView(_:))))
        if isSplitViewOpen {
            menu.addItem(responderItem("Clone to Other View",
                                       #selector(MainWindowController.cloneDocumentToOtherView(_:))))
        }
        menu.addItem(responderItem("Move Tab to Start", #selector(MainWindowController.moveTabToStart(_:))))
        menu.addItem(responderItem("Move Tab to End", #selector(MainWindowController.moveTabToEnd(_:))))
        menu.addItem(delegateItem("Move to Trash", #selector(HexpadAppDelegate.moveToTrash(_:))))

        let readOnlyItem = delegateItem("Read-Only", #selector(HexpadAppDelegate.toggleReadOnly))
        readOnlyItem.state = tabStore.selectedDocument?.isReadOnly == true ? .on : .off
        menu.addItem(readOnlyItem)
    }
    func updateLayout() {
        guard let status = statusBar else { return }

        let chromeHidden = chromeMode != .normal
        let distractionFree = chromeMode == .distractionFree
        let tabBarVisible = !chromeHidden && preferences.showTabBar
        let tabBarHeight: CGFloat = tabBarVisible ? 32 : 0
        let statusHeight: CGFloat = chromeHidden ? 0 : 22

        let findVisible = !chromeHidden && (findBar?.isVisible ?? false)
        findBar?.isHidden = !findVisible
        let findHeight = findBar?.preferredHeight(for: view.bounds.width) ?? 36
        let topInset = tabBarHeight + (findVisible ? findHeight : 0)
        let height = view.bounds.height
        let width = view.bounds.width

        let functionListVisible = !chromeHidden && isFunctionListSidebarVisible
        let functionListWidth = functionListVisible ? FunctionListSidebarView.preferredWidth : 0
        let horizontalInset = distractionFree ? floor(width * 0.15) : 0
        let contentX = horizontalInset + functionListWidth
        let contentWidth = max(0, width - horizontalInset * 2 - functionListWidth)

        layoutFunctionListSidebar(visible: functionListVisible,
                                  originX: horizontalInset,
                                  width: functionListWidth,
                                  height: height,
                                  statusHeight: statusHeight)
        let metrics = MainLayoutMetrics(contentX: contentX,
                                        contentWidth: contentWidth,
                                        height: height,
                                        topInset: topInset,
                                        statusHeight: statusHeight,
                                        tabBarHeight: tabBarHeight,
                                        tabBarVisible: tabBarVisible)
        layoutPanes(metrics)
        layoutFindBar(visible: findVisible, metrics: metrics, findHeight: findHeight)
        layoutIncrementalSearchBar(chromeHidden: chromeHidden, statusHeight: statusHeight)

        status.isHidden = chromeHidden
        status.frame = chromeHidden ? .zero : NSRect(x: 0, y: 0, width: width, height: statusHeight)
    }

    private struct MainLayoutMetrics {
        let contentX: CGFloat
        let contentWidth: CGFloat
        let height: CGFloat
        let topInset: CGFloat
        let statusHeight: CGFloat
        let tabBarHeight: CGFloat
        let tabBarVisible: Bool
    }

    private func layoutFunctionListSidebar(visible: Bool,
                                           originX: CGFloat,
                                           width: CGFloat,
                                           height: CGFloat,
                                           statusHeight: CGFloat) {
        guard let sidebar = functionListSidebar else { return }
        sidebar.isHidden = !visible
        sidebar.frame = visible
            ? NSRect(x: originX, y: statusHeight, width: width, height: max(0, height - statusHeight))
            : .zero
    }

    private func layoutPanes(_ metrics: MainLayoutMetrics) {
        let dividerWidth: CGFloat = isSplitViewOpen ? 1 : 0
        let primaryWidth = isSplitViewOpen
            ? max(0, floor((metrics.contentWidth - dividerWidth) / 2))
            : metrics.contentWidth
        layoutPane(primaryPane,
                   metrics: PaneLayoutMetrics(originX: metrics.contentX,
                                              width: primaryWidth,
                                              height: metrics.height,
                                              topInset: metrics.topInset,
                                              statusHeight: metrics.statusHeight,
                                              tabBarHeight: metrics.tabBarHeight,
                                              hidesTabBar: !metrics.tabBarVisible))

        let editorTop = metrics.height - metrics.topInset
        let editorHeight = max(editorTop - metrics.statusHeight, 100)
        guard let secondary = secondaryPane else {
            dividerView?.isHidden = true
            return
        }
        let secondaryOriginX = metrics.contentX + primaryWidth + dividerWidth
        layoutPane(secondary,
                   metrics: PaneLayoutMetrics(originX: secondaryOriginX,
                                              width: max(0, metrics.contentWidth - primaryWidth - dividerWidth),
                                              height: metrics.height,
                                              topInset: metrics.topInset,
                                              statusHeight: metrics.statusHeight,
                                              tabBarHeight: metrics.tabBarHeight,
                                              hidesTabBar: !metrics.tabBarVisible))
        dividerView?.isHidden = false
        dividerView?.frame = NSRect(x: metrics.contentX + primaryWidth,
                                    y: metrics.statusHeight,
                                    width: dividerWidth,
                                    height: editorHeight)
    }

    private func layoutFindBar(visible: Bool, metrics: MainLayoutMetrics, findHeight: CGFloat) {
        findBar?.frame = visible
            ? NSRect(x: metrics.contentX,
                     y: max(metrics.statusHeight, metrics.height - metrics.topInset),
                     width: metrics.contentWidth,
                     height: findHeight)
            : .zero
    }

    private func layoutIncrementalSearchBar(chromeHidden: Bool, statusHeight: CGFloat) {
        guard let incremental = incrementalSearchBar else { return }
        incremental.isHidden = chromeHidden || !incremental.isVisible
        guard incremental.isVisible && !chromeHidden else { return }
        let editorFrame = activePane.editor.frame
        let barWidth = min(380, max(220, editorFrame.width - 16))
        let barOriginY = max(statusHeight, editorFrame.maxY - IncrementalSearchBar.preferredHeight - 6)
        incremental.frame = NSRect(x: editorFrame.maxX - barWidth - 8,
                                   y: barOriginY,
                                   width: barWidth,
                                   height: IncrementalSearchBar.preferredHeight)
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
