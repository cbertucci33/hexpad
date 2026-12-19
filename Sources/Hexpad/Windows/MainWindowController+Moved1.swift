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
    /// that value directly. Nothing re-reads the file or applies preferences a
    /// second time, so font, wrap, and theme can never be applied twice or in
    /// two different orders.
    ///
    /// Font and theme are global editor settings. Word wrap is still owned by
    /// each document (`DocumentModel.editorState`), so changing the preference
    /// goes through ``EditorContainer/setWordWrapEnabled(_:)``, which writes the
    /// value through to the selected tab, making it that tab's explicit value;
    /// other tabs keep their own state and new tabs use the preference as their
    /// default.
    @objc func handlePreferencesDidChange(_ notification: Notification) {
        guard let updated = notification.object as? Preferences else { return }
        let previous = preferences
        // The notification object is the value the store normalized before
        // writing, so this is the applied truth; do not re-read from disk.
        preferences = updated.normalized()
        guard previous != preferences else { return }

        // Font and wrap are per editor container; theme is applied through the
        // highlighting pass. Every open group is updated so switching groups
        // never shows a stale font or palette.
        for pane in allPanes {
            pane.editor.setBodyFont(PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                                    size: preferences.fontSize))

            if previous.wordWrap != preferences.wordWrap {
                // Write-through: the container persists the new value on its
                // bound document. A direct text view or model write here would
                // be a second, order-dependent path.
                pane.editor.setWordWrapEnabled(preferences.wordWrap)
            }

            if previous.minimapVisible != preferences.minimapVisible {
                // The document map is global, not per document, so every pane
                // picks up the change immediately (including the unfocused
                // split group).
                pane.editor.setMinimapVisible(preferences.minimapVisible)
            }

            if previous.showWhitespace != preferences.showWhitespace
                || previous.showEOL != preferences.showEOL
                || previous.showIndentGuide != preferences.showIndentGuide
                || previous.tabSize != preferences.tabSize {
                // Show Symbol options are global and viewport-rendered, so the
                // same push covers every tab and the unfocused split group.
                pane.editor.setShowSymbols(showWhitespace: preferences.showWhitespace,
                                           showEOL: preferences.showEOL,
                                           showIndentGuide: preferences.showIndentGuide,
                                           tabSize: preferences.tabSize)
            }

            if previous.smartHighlightEnabled != preferences.smartHighlightEnabled
                || previous.matchTagHighlightEnabled != preferences.matchTagHighlightEnabled {
                pane.editor.smartHighlightEnabled = preferences.smartHighlightEnabled
                pane.editor.matchTagHighlightEnabled = preferences.matchTagHighlightEnabled
            }

            if previous.currentLineIndicator != preferences.currentLineIndicator
                || previous.currentLineFrameWidth != preferences.currentLineFrameWidth
                || previous.caretWidth != preferences.caretWidth
                || previous.caretStyle != preferences.caretStyle {
                pane.editor.setCaretAndCurrentLineAppearance(
                    currentLineIndicator: CurrentLineIndicator(rawValue: preferences.currentLineIndicator) ?? .none,
                    currentLineFrameWidth: preferences.currentLineFrameWidth,
                    caretWidth: preferences.caretWidth,
                    caretStyle: CaretStyle(rawValue: preferences.caretStyle) ?? .line)
            }
        }

        if previous.theme != preferences.theme {
            for pane in panesFocusedLast {
                if let doc = pane.tabStore.selectedDocument {
                    rehighlightAll(in: pane.editor, document: doc)
                }
            }
        }

        // Tab bar chrome is applied live: hiding reserves no layout slot, and
        // the interaction/label options take effect on the next reload.
        if previous.showTabBar != preferences.showTabBar {
            updateLayout()
        }
        if previous.showTabBar != preferences.showTabBar
            || previous.lockTabBar != preferences.lockTabBar
            || previous.doubleClickTabCloses != preferences.doubleClickTabCloses
            || previous.maxTabLabelLength != preferences.maxTabLabelLength {
            refreshTabBar()
        }
        if !preferences.wordCompletionEnabled {
            dismissWordCompletion()
        }
        dismissCallTip()
        if previous.periodicBackupEnabled != preferences.periodicBackupEnabled
            || previous.periodicBackupIntervalMinutes != preferences.periodicBackupIntervalMinutes {
            updatePeriodicBackupTimer()
        }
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
        // Resolve the index to its document right here, at prompt time. The
        // sheet below can outlive the strip it opened on, so the close has to
        // land on this document wherever it is by then — not on whatever sits
        // at this index once the sheet dismisses.
        let doc = tabStore.documents[index]

        if doc.unsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            alert.beginSheetModal(for: mainWindow ?? NSApplication.shared.windows.first ?? NSWindow()) { response in
                DispatchQueue.main.async {
                    switch response {
                    case .alertFirstButtonReturn: // Save
                        // Untitled docs need a save panel; doc.save() throws
                        // noFilePath for them. Only close once the save succeeded
                        // (or the user actually picked a destination).
                        if doc.isUntitled {
                            self.saveAsAndClose(doc)
                        } else {
                            // A failed write (or a cancelled/reload external-
                            // change prompt) must leave the tab open, exactly
                            // like the bulk-close sweep.
                            guard self.saveDocument(doc) else { return }
                            self.closeDocument(doc)
                        }
                    case .alertSecondButtonReturn: // Don't Save
                        self.closeDocument(doc)
                    case .alertThirdButtonReturn: // Cancel
                        break
                    default:
                        break
                    }
                }
            }
        } else {
            closeDocument(doc)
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
