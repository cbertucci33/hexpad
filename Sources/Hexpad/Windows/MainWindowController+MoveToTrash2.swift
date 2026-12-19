import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func moveSelectedTab(to destination: Int) {
        let source = tabStore.selectedIndex
        guard tabStore.count > 1, source >= 0, source != destination else { return }
        activePane.tabBar.moveTab(from: source, to: destination)
    }
    func refreshTabBar() {
        allPanes.forEach { pane in
            // Interaction and caption options are live: the bar re-reads them
            // on every reload, and the notification handler calls this path.
            pane.tabBar.lockTabBar = preferences.lockTabBar
            pane.tabBar.doubleClickTabCloses = preferences.doubleClickTabCloses
            pane.tabBar.maxTabLabelLength = preferences.maxTabLabelLength
            pane.tabBar.closeButtonVisibility = preferences.closeButtonVisibility
            pane.tabBar.reloadTabs()
        }
        synchronizeMRU()
        refreshDocumentList()
    }
    func synchronizeMRU() {
        mruOrder.synchronize(with: tabStore.documents.map(\.id))
    }
    func noteTabActivated() {
        synchronizeMRU()
        guard let doc = tabStore.selectedDocument else { return }
        mruOrder.touch(doc.id)
    }
    func updateEditor(forceRebind: Bool = false) {
        // Tab switches, rebinds and focus changes funnel through here; a
        // completion list belongs to the document and caret it was computed
        // for, so it never survives a rebind.
        dismissWordCompletion()
        dismissCallTip()
        bindChangedPanes(force: forceRebind)
        // Tab switches, language changes and focus changes all land here. The
        // registry is shared across documents, so retarget its comment command
        // to the focused document's language before any command can run.
        commandRegistry.updatedLineCommentPrefix(
            commentPrefix(for: activePane.tabStore.selectedDocument)
        )
        refreshChrome()
        // The Edit > Read-Only checkmark belongs to the focused document; a tab
        // or pane switch must refresh it even if the menu has not reopened.
        refreshReadOnlyMenuCheckmarks()
    }
    func refreshReadOnlyMenuCheckmarks() {
        (NSApp.delegate as? HexpadAppDelegate)?.updateReadOnlyCheckmarks()
    }
    func bindChangedPanes(force: Bool) {
        for pane in allPanes {
            let doc = pane.tabStore.selectedDocument
            let everBound = pane.group == .primary ? hasBoundPrimaryPane : hasBoundSecondaryPane
            let languageChanged = pane.editor.boundLanguage != doc?.language
            if force || !everBound || pane.boundDocument?.id != doc?.id || languageChanged {
                bind(pane, force: force)
            }
        }
    }
    func bind(_ pane: TabGroupPane, force: Bool) {
        if pane.group == .primary {
            hasBoundPrimaryPane = true
        } else {
            hasBoundSecondaryPane = true
        }
        if let doc = pane.tabStore.selectedDocument {
            pane.boundDocument = doc
            // bind() captures the outgoing document's caret/scroll/wrap/zoom
            // and applies the incoming document's state. Same-document binds
            // are skipped inside the container unless `force` asks for a real
            // re-adoption (language change, reload).
            pane.editor.bind(to: doc, force: force)
            // Font is a global preference; wrap comes from the document once
            // it exists. bind() has already restored the caret, so nothing
            // here can clobber a restored selection.
            applyPreferences(to: pane.editor, for: doc)
            pane.editor.apply(theme: theme(for: pane.editor))
        } else {
            pane.boundDocument = nil
            pane.editor.bind(to: nil, force: force)
            applyPreferences(to: pane.editor, for: nil)
            pane.editor.apply(theme: theme(for: pane.editor))
        }
    }
    func refreshChrome() {
        let pane = activePane
        findBar?.tabStoreRef = pane.tabStore
        findBar?.editorRef = pane.editor
        incrementalSearchBar?.editorRef = pane.editor

        if let doc = pane.tabStore.selectedDocument {
            // This runs on every focus change, including a click between split
            // panes showing the same document. Only a language change
            // invalidates that document's token store; a same-document refresh
            // reuses it instead of re-tokenizing the visible band.
            let languageName = doc.language
            let cachedLanguageName = syntaxHighlightCache.existingEntry(for: doc)?.store.languageName
            let needsReset = cachedLanguageName == nil || cachedLanguageName != languageName
            applySyntaxHighlighting(to: pane.editor, for: doc, forceReset: needsReset)
        } else {
            syntaxHighlightCache.removeAll()
        }

        updateStatusBar()
        updateWindowTitle()
        // Tab/language changes replace the outline rather than editing it, so
        // this path is not debounced. A no-op when the panel is closed.
        refreshFunctionListImmediately()
        refreshDocumentList()
    }
    func handlePaneTabChange() {
        noteTabActivated()
        updateEditor()
    }
    func focusGroup(_ group: TabGroup) {
        if group == .secondary && secondaryPane == nil { return }
        guard group != focusedGroup else { return }
        // The incremental bar highlights the focused editor with temporary
        // attributes; close it while the old editor is still injected so those
        // highlights are cleared from the buffer they belong to.
        incrementalSearchBar?.hide()
        focusedGroup = group
        noteTabActivated()
        // Bind first, then refresh chrome. A focus change can be the first thing
        // to happen after a store's selection moved (Move to Other View and a
        // cross-group drop both select the incoming tab before focusing its
        // group), so highlighting the new document against the pane's previous
        // storage would index past the old buffer. updateEditor is
        // bind-guarded: an unchanged pane costs no document work.
        updateEditor()
        if findBar?.isVisible == true {
            findBar?.performFind()
        }
    }
    func refreshDirtyIndicators() {
        allPanes.forEach { $0.tabBar.updateDirtyIndicators() }
    }
    func pane(containing textView: NSTextView) -> TabGroupPane? {
        allPanes.first { $0.editor.textView === textView }
    }
}
