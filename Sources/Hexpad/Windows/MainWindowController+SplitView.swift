import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func openSplitView() {
        guard secondaryPane == nil else { return }
        let pane = TabGroupPane(group: .secondary)
        secondaryPane = pane

        view.addSubview(pane.tabScrollView)
        view.addSubview(pane.editor)
        wire(pane)

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.separatorColor.cgColor
        view.addSubview(divider)
        dividerView = divider

        pane.tabBar.siblingTabBar = primaryPane.tabBar
        primaryPane.tabBar.siblingTabBar = pane.tabBar

        updateLayout()
        updateEditor()
    }
    func closeSplitView() {
        guard let pane = secondaryPane else { return }

        pane.editor.bind(to: nil)
        pane.boundDocument = nil

        let docs = pane.tabStore.documents
        let previousSelection = primaryPane.tabStore.selectedIndex
        pane.tabStore.closeAll()
        primaryPane.tabStore.documents.append(contentsOf: docs)
        if !primaryPane.tabStore.documents.isEmpty {
            primaryPane.tabStore.selectedIndex = min(previousSelection,
                                                     primaryPane.tabStore.documents.count - 1)
        }

        pane.tabBar.siblingTabBar = nil
        primaryPane.tabBar.siblingTabBar = nil
        pane.tabScrollView.removeFromSuperview()
        pane.editor.removeFromSuperview()
        dividerView?.removeFromSuperview()
        dividerView = nil
        secondaryPane = nil
        focusedGroup = .primary
        findBar?.tabStoreRef = primaryPane.tabStore
        findBar?.editorRef = primaryPane.editor

        updateLayout()
        refreshTabBar()
        updateEditor()
    }
    func restoreSecondaryGroup(documents: [DocumentModel], selectedIndex: Int) {
        guard !documents.isEmpty else { return }
        if secondaryPane == nil {
            openSplitView()
        }
        guard let secondaryPane else { return }
        secondaryPane.tabStore.documents = documents
        secondaryPane.tabStore.selectedIndex = min(max(0, selectedIndex),
                                                   documents.count - 1)
        secondaryPane.editor.bind(to: secondaryPane.tabStore.selectedDocument)
        secondaryPane.boundDocument = secondaryPane.tabStore.selectedDocument
        applyPreferences(to: secondaryPane.editor, for: secondaryPane.tabStore.selectedDocument)
        if let doc = secondaryPane.tabStore.selectedDocument {
            applySyntaxHighlighting(to: secondaryPane.editor, for: doc, forceReset: true)
        }
        refreshTabBar()
        updateStatusBar()
    }
    func canMoveToOtherView() -> Bool {
        isSplitViewOpen && tabStore.selectedDocument != nil
    }
}
