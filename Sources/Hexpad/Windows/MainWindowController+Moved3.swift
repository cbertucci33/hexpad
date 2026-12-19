import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    /// Highlights only the visible line band (plus a margin). Typing passes the
    /// edited range so the token cache re-tokenizes that line band only;
    /// programmatic edits force a viewport rebuild.

    /// Shared viewport hook: keep the incremental highlighting current for the
    /// pane that actually scrolled, then (when enabled and split) drive the
    /// other editor to the same fractional vertical offset.

    /// Leader/follower scroll sync. Whichever pane moved is the leader for that
    /// event; the follower is scrolled to the same fraction of its own maximum
    /// vertical offset, so documents of different lengths stay aligned.

    /// Current vertical position as a 0...1 fraction of the scrollable range.
    /// `nil` when the document cannot scroll vertically at all.

    /// Scroll/resize hook: only re-run the pipeline when the viewport leaves
    /// the band that is already highlighted.
    ///
    /// Uses the pane that scrolled, not the focused one: a mouse wheel over the
    /// other split group (which does not change first responder) must still
    /// tokenize the lines it brings into view.

    /// The theme used for token colors.
    ///
    /// Preferences are the persisted source of truth. System (the default)
    /// resolves through ``HexpadTheme/forAppearance(_:)`` against the editor's
    /// effective appearance at apply time, so a fresh install in dark mode
    /// paints the dark palette instead of white-on-white. An explicit
    /// Light/Dark/Classic/Monokai choice wins over the appearance. Re-resolution
    /// happens on every bind and appearance change; the saved preference is not
    /// rewritten.

    /// Re-resolves the palette after macOS light/dark switches. System follows
    /// the new appearance; explicit themes repaint identically (and are cheap
    /// to reapply because the cached theme record was invalidated).

    /// Repaints every token in the bound document with the current theme.
    /// Theme is global, not per document, so all cached theme records are
    /// invalidated and the visible band is re-tokenized once. Other documents'
    /// token caches survive: tokens describe grammar, not colours.

    /// Flips overwrite typing for the focused editor, driven by the status
    /// bar's INS/OVR field and the Search > Toggle Overwrite Mode command.
    /// Session-only UI state on the shared text view: no preference and no
    /// per-document persistence.
    @objc func toggleOverwriteMode(_ sender: Any? = nil) {
        guard let editor = editorContainer else { return }
        editor.toggleOverwriteMode()
        updateStatusBar()
        // The mode field is a label, so it never becomes first responder;
        // restoring the editor explicitly keeps the next keystroke in the
        // buffer, now in the new mode.
        view.window?.makeFirstResponder(editor.textView)
    }
    /// Search > Incremental Search. Opens/closes the floating incremental bar
    /// over the focused editor. The bar owns its query and match list, so the
    /// main FindBar's field, history and match counter are untouched.
    @objc func toggleIncrementalSearch(_ sender: Any?) {
        guard let bar = incrementalSearchBar else { return }
        if bar.isVisible {
            hideIncrementalSearch()
        } else {
            showIncrementalSearch()
        }
    }
    /// The range Select and Find / volatile find act on: the editor selection,
    /// or the word at the caret when the selection is empty. nil means the
    /// command no-ops (there is no query to derive), which is also why the menu
    /// validation can stay enabled.

    /// Search > Select and Find Next. Seeds the find bar with the current
    /// selection (or word at the caret) and selects the following match.
    @objc func selectAndFindNext(_ sender: Any?) {
        performSelectAndFind(forward: true)
    }
    /// Search > Select and Find Previous. See `selectAndFindNext`.
    @objc func selectAndFindPrevious(_ sender: Any?) {
        performSelectAndFind(forward: false)
    }
    /// Search > Find (Volatile) Next. One-shot search of the selection; leaves
    /// the find bar's query and history alone.
    @objc func findVolatileNext(_ sender: Any?) {
        performVolatileFind(forward: true)
    }
    /// Search > Find (Volatile) Previous. See `findVolatileNext`.
    @objc func findVolatilePrevious(_ sender: Any?) {
        performVolatileFind(forward: false)
    }
    /// Menu validation: the focused buffer must have text to search.

    /// Menu validation: at least one document open in either split group.

    /// Search > Find All in Current Document. The find bar owns the query and
    /// mode flags; the controller owns the results window and the jump back.
    @objc func findAllInCurrentDocument(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument,
              prepareFindAllQuery(),
              let matches = findBar?.findAllInCurrentDocument(doc) else { return }
        showDocumentSearchResults([DocumentSearchGroup(document: doc, matches: matches)])
    }
    /// Search > Find All in All Opened Documents. Every buffer in both groups
    /// is searched, untitled ones included (they are real text buffers). Only
    /// files with hits are listed, matching N++'s per-file grouping.
    @objc func findAllInAllOpenedDocuments(_ sender: Any?) {
        let docs = allPanes.flatMap { $0.tabStore.documents }
        guard !docs.isEmpty, prepareFindAllQuery(),
              let results = findBar?.findAllInAllOpenedDocuments(docs) else { return }
        let groups = results.compactMap { doc, matches in
            matches.isEmpty ? nil : DocumentSearchGroup(document: doc, matches: matches)
        }
        showDocumentSearchResults(groups)
    }
    /// Search > Next Result (F4). The results window owns the flat row model;
    /// this passthrough lets the menu item work from the main window too.
    /// Hidden or absent results window: no-op.
    @objc func nextSearchResult(_ sender: Any?) {
        guard searchResultsController?.window?.isVisible == true else { return }
        searchResultsController?.nextResult()
    }
    /// Search > Previous Result (Shift+F4). See `nextSearchResult`.
    @objc func previousSearchResult(_ sender: Any?) {
        guard searchResultsController?.window?.isVisible == true else { return }
        searchResultsController?.previousResult()
    }
    /// Search > Go to Matching Brace. The focused editor resolves the caret's
    /// language and selects the matching bracket; it no-ops when there is no
    /// adjacent bracket or no match.
    @objc func goToMatchingBrace(_ sender: Any?) {
        editorContainer?.goToMatchingBrace()
    }
    /// Search > Select All In-between. The focused editor selects the text
    /// strictly between the paired brackets at the caret.
    @objc func selectAllInBetweenBraces(_ sender: Any?) {
        editorContainer?.selectAllInBetweenBraces()
    }
    /// View > Function List. Shows or hides the docked sidebar. The item is
    /// nil-targeted so this method is both the action and (through
    /// `validateMenuItem`) the enabled state.
    ///
    /// When the floating panel is open it takes priority: this toggles it
    /// closed rather than leaving two Function Lists on screen. The sidebar's
    /// own state is untouched by that branch, so the next invocation hides it
    /// if it was also showing.
    @objc func toggleFunctionList(_ sender: Any?) {
        guard tabStore.selectedDocument != nil else { return }

        if isFloatingFunctionListVisible {
            functionListController?.close()
            return
        }

        setFunctionListSidebarVisible(!dockedFunctionListVisible)
    }
    /// View > Function List (Floating Window). The original reusable panel,
    /// kept as its own command now that the plain Function List item docks.
    @objc func toggleFloatingFunctionList(_ sender: Any?) {
        guard tabStore.selectedDocument != nil else { return }

        if isFloatingFunctionListVisible {
            functionListController?.close()
            return
        }

        let controller = functionListController ?? makeFunctionListController()
        // Always rebuild on open: the panel may have been closed while the
        // document changed, and a one-shot refresh is cheaper than keeping it
        // live in the background.
        controller.update(document: tabStore.selectedDocument)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.focusTable()
    }
    /// View > Document List. Shows or hides the panel listing every open document.
    @objc func toggleDocumentList(_ sender: Any?) {
        if let controller = documentListController, controller.window?.isVisible == true {
            controller.close()
            return
        }

        let controller = documentListController ?? makeDocumentListController()
        refreshDocumentList(using: controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.focusTable()
    }
    /// Run > Run… (F5). The panel itself is display-only: it never writes to
    /// the document or its undo stack, it only reads the current file path and
    /// caret line to fill `$(...)` placeholders.
    @objc func showRunCommandDialog(_ sender: Any?) {
        guard canRunCommand() else { return }
        let controller = runCommandPanel()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
    /// Lazily creates (and then always returns) the one Column Editor panel.
    /// Internal so app tests can inspect its wiring without showing it.

    /// Search > Column Editor… (N++ Alt+C). Without a column selection there
    /// are no rows to insert into, so the menu item stays disabled.
    @objc func showColumnEditor(_ sender: Any?) {
        guard canShowColumnEditor() else { return }
        let dialog = columnEditorDialog()
        dialog.showWindow(nil)
        dialog.window?.makeKeyAndOrderFront(nil)
    }
    /// True while `doc` is in tail-follow mode (Tools > Monitor File).

    /// Explicitly enables/disables tail-follow mode for one document.
    ///
    /// Enabling records the file's current mtime as the watcher baseline, so
    /// switching tail mode on never immediately reloads an edit that happened
    /// earlier. The poll interval shortens while any document is tailed.

    /// Tools > Monitor File. The menu item is nil-targeted so validation can
    /// disable it for untitled buffers and draw the per-document checkmark.
    @objc func toggleFileMonitoring(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }
        setFileMonitoring(!isFileMonitoring(doc), for: doc)
        refreshTabBar()
        updateEditor()
        updateStatusBar()
    }
    /// View > Fold All. Nil-targeted so menu validation can disable it when
    /// there is no document or nothing foldable. It dispatches through
    /// ``performCommand(identifier:)`` so the action is macro-recorded like any
    /// other command.
    @objc func foldAll(_ sender: Any?) {
        performCommand(identifier: "fold-all")
    }
    /// View > Unfold All. Recorded through the same capture point as Fold All.
    @objc func unfoldAll(_ sender: Any?) {
        performCommand(identifier: "unfold-all")
    }
    /// View > Fold Current Level. Targets the innermost fold containing the
    /// caret line; separate from Unfold Current Level (no toggle preference).
    @objc func foldCurrentLevel(_ sender: Any?) {
        performCommand(identifier: "fold-current-level")
    }
    /// View > Unfold Current Level. The inverse of Fold Current Level.
    @objc func unfoldCurrentLevel(_ sender: Any?) {
        performCommand(identifier: "unfold-current-level")
    }
    /// View > Fold Level > Fold Level 1...8. The menu item's tag carries the
    /// 1-based nesting depth, like the tab-colour items.
    @objc func foldLevel(_ sender: NSMenuItem) {
        guard (1...8).contains(sender.tag) else { return }
        performCommand(identifier: "fold-level-\(sender.tag)")
    }
    /// View > Unfold Level > Unfold Level 1...8. The tag carries the depth.
    @objc func unfoldLevel(_ sender: NSMenuItem) {
        guard (1...8).contains(sender.tag) else { return }
        performCommand(identifier: "unfold-level-\(sender.tag)")
    }
    /// Every fold-level command requires an open document with at least one
    /// foldable range, matching Fold All. The level commands validate the same
    /// way whether or not that depth currently exists: depth is cheap to ask
    /// for and the action is a no-op when the document has no such level.

    /// Both fold-all commands require an open document with at least one
    /// foldable range; plain text has nothing to collapse or expand.

    /// View > Hide Lines. Hides the selected whole lines, or the caret's line
    /// when nothing is selected. Presentation-only: the buffer is untouched,
    /// so find/replace and line operations still see the hidden text.
    @objc func hideLines(_ sender: Any?) {
        _ = editorContainer?.hideSelectedLines()
    }
    /// View > Unhide Lines. Reveals the hidden block at the caret; with none
    /// there, reveals the first hidden block. The margin symbol and selecting
    /// across a block are the two targeted gestures.
    @objc func unhideLines(_ sender: Any?) {
        _ = editorContainer?.unhideSelectedLines()
    }
    /// View > Tab > Apply Color 1...5. The tag carries the 1-based colour
    /// index. Colours live on the document, so a tab moved to the other pane
    /// keeps its bar and the session restores it.
    @objc func applyTabColor(_ sender: NSMenuItem) {
        guard let doc = tabStore.selectedDocument,
              sender.tag >= 1, sender.tag <= TabColorPalette.colorCount else { return }
        doc.tabColorIndex = sender.tag
        refreshTabBar()
    }
    /// View > Tab > Remove Color. Resets the document's bar to none.
    @objc func removeTabColor(_ sender: Any?) {
        guard let doc = tabStore.selectedDocument, doc.tabColorIndex != nil else { return }
        doc.tabColorIndex = nil
        refreshTabBar()
    }
    /// Edit > Read-Only: flip only the focused document. The editor veto reads
    /// the flag directly, so no rebind is needed; the dirty flag is untouched.
    @objc func toggleReadOnly() {
        guard let doc = tabStore.selectedDocument else { return }
        doc.setReadOnly(!doc.isReadOnly)
        refreshReadOnlyMenuCheckmarks()
    }
}
