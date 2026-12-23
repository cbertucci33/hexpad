import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    @objc func handleWindowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === view.window else { return }
        dismissWordCompletion()
        dismissCallTip()
    }
    @objc func handleFindBarClosed(_ notification: Notification) {
        updateLayout()
        if let editor = editorContainer {
            view.window?.makeFirstResponder(editor.textView)
        }
    }
    /// Applies a live preference change to the selected editor.
    ///
    /// This is the single live-apply path: `PreferencesStore` posts
    /// `.preferencesDidChange` with the normalized value, and observers apply
    /// that value directly.
    @objc func handlePreferencesDidChange(_ notification: Notification) {
        guard let updated = notification.object as? Preferences else { return }
        let previous = preferences
        preferences = updated.normalized()
        guard previous != preferences else { return }

        applyPreferenceChanges(from: previous)
        applyThemePreferenceChange(from: previous)
        applyTabBarPreferenceChange(from: previous)

        if !preferences.wordCompletionEnabled { dismissWordCompletion() }
        dismissCallTip()
        if previous.periodicBackupEnabled != preferences.periodicBackupEnabled
            || previous.periodicBackupIntervalMinutes != preferences.periodicBackupIntervalMinutes {
            updatePeriodicBackupTimer()
        }
    }

    private func applyPreferenceChanges(from previous: Preferences) {
        // Font and wrap are per editor container; theme is applied through the
        // highlighting pass. Every open group is updated so switching groups
        // never shows a stale font or palette.
        for pane in allPanes {
            pane.editor.setBodyFont(PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                                    size: preferences.fontSize))
            if previous.wordWrap != preferences.wordWrap {
                pane.editor.setWordWrapEnabled(preferences.wordWrap)
            }
            if previous.minimapVisible != preferences.minimapVisible {
                pane.editor.setMinimapVisible(preferences.minimapVisible)
            }
            applySymbolPreferenceChanges(from: previous, to: pane.editor)
            applyHighlightPreferenceChanges(from: previous, to: pane.editor)
            applyCaretPreferenceChanges(from: previous, to: pane.editor)
            applySpellCheckPreferenceChanges(from: previous, to: pane.editor)
        }
        if previous.spellCheckMode != preferences.spellCheckMode {
            refreshSpellCheck()
        }
    }

    private func applySymbolPreferenceChanges(from previous: Preferences, to editor: EditorContainer) {
        guard previous.showWhitespace != preferences.showWhitespace
            || previous.showEOL != preferences.showEOL
            || previous.showIndentGuide != preferences.showIndentGuide
            || previous.tabSize != preferences.tabSize else { return }
        editor.setShowSymbols(showWhitespace: preferences.showWhitespace,
                              showEOL: preferences.showEOL,
                              showIndentGuide: preferences.showIndentGuide,
                              tabSize: preferences.tabSize)
    }

    private func applyHighlightPreferenceChanges(from previous: Preferences, to editor: EditorContainer) {
        guard previous.smartHighlightEnabled != preferences.smartHighlightEnabled
            || previous.matchTagHighlightEnabled != preferences.matchTagHighlightEnabled else { return }
        editor.smartHighlightEnabled = preferences.smartHighlightEnabled
        editor.matchTagHighlightEnabled = preferences.matchTagHighlightEnabled
    }

    private func applyCaretPreferenceChanges(from previous: Preferences, to editor: EditorContainer) {
        guard previous.currentLineIndicator != preferences.currentLineIndicator
            || previous.currentLineFrameWidth != preferences.currentLineFrameWidth
            || previous.caretWidth != preferences.caretWidth
            || previous.caretStyle != preferences.caretStyle else { return }
        editor.setCaretAndCurrentLineAppearance(
            currentLineIndicator: CurrentLineIndicator(rawValue: preferences.currentLineIndicator) ?? .none,
            currentLineFrameWidth: preferences.currentLineFrameWidth,
            caretWidth: preferences.caretWidth,
            caretStyle: CaretStyle(rawValue: preferences.caretStyle) ?? .line)
    }

    private func applySpellCheckPreferenceChanges(from previous: Preferences, to editor: EditorContainer) {
        guard previous.spellCheckMode != preferences.spellCheckMode else { return }
        editor.textView.isContinuousSpellCheckingEnabled = preferences.spellCheckMode == "all"
    }

    private func applyThemePreferenceChange(from previous: Preferences) {
        guard previous.theme != preferences.theme else { return }
        for pane in panesFocusedLast {
            guard let doc = pane.tabStore.selectedDocument else { continue }
            rehighlightAll(in: pane.editor, document: doc)
        }
    }

    private func applyTabBarPreferenceChange(from previous: Preferences) {
        if previous.showTabBar != preferences.showTabBar {
            updateLayout()
        }
        guard previous.showTabBar != preferences.showTabBar
            || previous.lockTabBar != preferences.lockTabBar
            || previous.doubleClickTabCloses != preferences.doubleClickTabCloses
            || previous.maxTabLabelLength != preferences.maxTabLabelLength else { return }
        refreshTabBar()
    }
    /// Repaints every open editor after the Style Configurator saves, deletes,
    /// or imports a user theme. `applyPreferences()` refreshes the active
    /// document; the remaining panes are re-tokenized so a split window does
    /// not keep the previous palette in its unfocused group.
    @objc func handleThemeDidChange(_ notification: Notification) {
        applyPreferences()
        for pane in allPanes where pane !== activePane {
            guard let doc = pane.tabStore.selectedDocument else { continue }
            rehighlightAll(in: pane.editor, document: doc)
        }
    }
    @objc func handleTabCloseRequested(_ notification: Notification) {
        // The close button can live in either group's bar. Focus that group
        // first so the index and the save prompt act on its store.
        if let sourceBar = notification.userInfo?["tabBar"] as? TabBarView {
            if let secondaryPane, sourceBar === secondaryPane.tabBar {
                focusGroup(.secondary)
            } else if sourceBar === primaryPane.tabBar {
                focusGroup(.primary)
            }
        }
        guard let userInfo = notification.userInfo,
              let index = userInfo["index"] as? Int else { return }
        guard tabStore.count > 0, index >= 0, index < tabStore.count else { return }
        // Resolve the index to its document right here, at prompt time.
        let doc = tabStore.documents[index]

        guard doc.unsavedChanges else {
            closeDocument(doc)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Save changes to \(doc.name)?"
        alert.informativeText = "You have unsaved changes to this document."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")

        alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
            DispatchQueue.main.async {
                self.handleTabCloseResponse(response, for: doc)
            }
        }
    }

    private func handleTabCloseResponse(_ response: NSApplication.ModalResponse, for doc: DocumentModel) {
        switch response {
        case .alertFirstButtonReturn: // Save
            if doc.isUntitled {
                self.saveAsAndClose(doc)
            } else {
                guard self.saveDocument(doc) else { return }
                self.closeDocument(doc)
            }
        case .alertSecondButtonReturn: // Don't Save
            self.closeDocument(doc)
        default:
            break
        }
    }
    @objc func handleDocumentModified(_ notification: Notification) {
        // Persist the session on the same notice that refreshes the tab dots.
        // SessionStore coalesces bursts into one write, so this is not a
        // write per change.
        scheduleSessionSave()
        refreshDirtyIndicators()
        updateStatusBar()
        updateWindowTitle()
    }
    /// Keeps token style ranges aligned with character edits.
    ///
    /// Mirrors ``EditorContainer``'s bookmark remapping: NSTextStorage reports
    /// the post-edit range plus the length delta, which gives the pre-edit
    /// ``FoldTextEdit``. A whole-buffer replacement has no meaningful range
    /// mapping, so the styles are revalidated (clipped/dropped) instead.
    @objc func handleTokenStyleEdit(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage,
              storage.editedMask.contains(.editedCharacters) else { return }

        let documents = allPanes.flatMap { $0.tabStore.documents }
        // Identity check only: a lazily restored tab has no storage yet, and
        // this notification fires for the bound buffer. Reading `textStorage`
        // here would materialize every open tab on the first keystroke.
        guard let doc = documents.first(where: { $0.textStorageIfLoaded === storage }),
              !doc.editorState.tokenStyleState.isEmpty else { return }

        let insertedLength = storage.editedRange.length
        let replacedLength = max(0, insertedLength - storage.changeInLength)
        let edit = FoldTextEdit(location: storage.editedRange.location,
                                replacedLength: replacedLength,
                                insertedLength: insertedLength)
        let oldLength = storage.length - storage.changeInLength

        if edit.location == 0, edit.replacedLength > 0, edit.replacedLength >= oldLength {
            doc.editorState.tokenStyleState = doc.editorState.tokenStyleState
                .revalidated(in: doc.text)
        } else {
            doc.editorState.tokenStyleState = doc.editorState.tokenStyleState
                .remapped(from: doc.text, for: edit, to: doc.text)
        }

        // The remap above is pure range bookkeeping. `applyTokenStyles` writes
        // temporary attributes, which is layout work: doing it here would re-enter
        // TextKit from inside its editing notification. Defer it to the next
        // run-loop turn and let a burst of edits share one repaint.
        scheduleTokenStyleApply(for: doc)
    }
    @objc func handleModelTextChange(_ notification: Notification) {
        guard let doc = notification.object as? DocumentModel else { return }

        // Wave 5B: the one "modified" capture seam. Typing republishes this
        // notice from textDidChange with the edited range; programmatic edits
        // post it from the model without one. Coalescing into one menu row per
        // burst lives in ChangeHistoryModel; every edit still advances its
        // since-save count.
        let editedRange = (notification.userInfo?["editedRange"] as? NSValue)?.rangeValue
        recordTextMutation(for: doc, editedRange: editedRange)

        // Typing reaches this path too (NSTextViewDelegate republishes the
        // model notice), so this is the keystroke-driven session save. The
        // store's debounce collapses a typing burst into one write.
        scheduleSessionSave()

        // The Function List is a view of the same buffer: coalesce outline
        // rebuilds here, before the typing-specific early return below, so both
        // typing and programmatic edits keep it live.
        scheduleFunctionListUpdate()
        scheduleJSONTreeUpdate()
        scheduleCSVTableUpdate()

        // The Markdown preview renders the same buffer; debounce it the same
        // way so a keystroke burst costs one re-render, not one per character.
        scheduleMarkdownPreviewUpdate()
        scheduleLineFilterUpdate()
        scheduleDiagnosticsUpdate()
        scheduleSpellCheckRefresh()

        // Typing posts this notice from textDidChange after it has already
        // incrementally re-highlighted and refreshed the chrome. Handling it
        // again here would tokenize the same edit twice and refresh the tab
        // bar/status bar twice per keystroke. Other observers (FindBar gets
        // the original notification directly) still see the change.
        if notification.userInfo?["editedRange"] != nil {
            return
        }

        if doc === tabStore.selectedDocument, let editor = editorContainer {
            // Programmatic edits (find/replace, line ops, reloads) can replace
            // the whole buffer. Forget the theme record so the next pass
            // re-attributes the full storage, not just the visible band.
            docThemeNames.removeValue(forKey: doc.id)
            applySyntaxHighlighting(to: editor, for: doc, forceReset: true)
        }
        // Tab dirty dots, the status bar, and FindBar counts all key off this.
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
    }
}
