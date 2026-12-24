import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    /// Edit > Read-Only for All Documents: the focused document's NEW state
    /// wins, so a read-only toggle locks every tab and unlocking unlocks them.
    /// Spans both split panes, matching the other "all documents" commands.
    @objc func toggleReadOnlyForAll() {
        guard let doc = tabStore.selectedDocument else { return }
        let newState = !doc.isReadOnly
        for pane in allPanes {
            for document in pane.tabStore.documents {
                document.setReadOnly(newState)
            }
        }
        refreshReadOnlyMenuCheckmarks()
    }
    /// Tools > Document Summary… (the dialog's single home as of P-08). The
    /// dialog itself is the pure `SummaryWindowController` report generator
    /// over a copyable sheet; the menu item is nil-targeted and validated
    /// against a focused document.
    @objc func showSummary(_ sender: Any?) {
        SummaryWindowController.showSummary(activeController: self)
    }
    /// "Encode in": reinterpret the file's raw bytes with `encoding` without
    /// transcoding. The file on disk is left untouched; the buffer becomes the
    /// faithful decode of those same bytes, so the document stays clean.
    @objc func encodeIn(_ encoding: String) {
        guard let doc = tabStore.selectedDocument, doc.filePath != nil else { return }
        guard !doc.isReadOnly else {
            showError("This document is read-only. Edit > Read-Only to unlock it first.")
            return
        }
        guard doc.redecodeFromDisk(as: encoding) else {
            showError("This file's bytes are not valid \(encoding).")
            return
        }
        updateEditor(forceRebind: true)
        refreshTabBar()
        updateStatusBar()
    }
    /// "Convert to": retarget the next save at `encoding` and mark the document
    /// dirty. The buffer is not re-decoded, so "Encode in" and "Convert to" can
    /// mark different entries at the same time.
    @objc func convertToEncoding(_ encoding: String) {
        guard let doc = tabStore.selectedDocument else { return }
        do {
            try doc.convertEncoding(to: encoding)
        } catch {
            showError("Failed to convert to \(encoding): \(error.localizedDescription)")
            return
        }
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        refreshTabBar()
        updateStatusBar()
    }
    /// Whether a registry command would actually change the selected document.
    ///
    /// Menu validation uses the command's own pure transform, so "cannot apply"
    /// means the exact no-op cases: no document, an unknown identifier, or a
    /// command that would leave the buffer unchanged (move the first line up,
    /// change case with only a caret, delete an empty document, and so on).

    /// View commands are only applicable when the live editor can service
    /// their hook: folding needs foldable ranges, wrapping only needs an open
    /// document. The identifiers mirror ``CommandRegistry/defaultViewCommands``.

    /// Menu validation for the Search > Multi-select commands.
    ///
    /// Every command needs a focused, non-empty buffer. Query-driven commands
    /// also need a non-empty find query — without one there is no match list to
    /// select from. Undo Latest instead needs a caret that was actually added
    /// this session, which the editor tracks in its add-order stack.

    /// Menu validation for the Search > Begin/End Select pair.
    ///
    /// A focused, non-empty buffer is all either item needs. The Begin half
    /// anchors the caret; the End half is a no-op when no anchor is pending, but
    /// Notepad++ disables nothing here, so the item stays enabled — the command
    /// simply reports no change. An anchor being pending is therefore not a
    /// validation condition (it is exposed on the editor for tests/UI only).

    /// The 1-based depth encoded in a fold/unfold level command identifier.

    /// Applicability for the Search > token style commands, or `nil` when
    /// `identifier` is not one of them.
    ///
    /// The pure transform cannot express these rules: Copy only changes the
    /// pasteboard, and the style commands are enabled by what the document
    /// currently has, not by whether running them would move the caret.

    /// The style number encoded in `identifier` after `prefix`, if valid.

    /// Runs a registry command against the selected document.
    ///
    /// The command receives the full ``DocumentState`` (text, selection and
    /// bookmarks) so line edits and bookmark commands share one path. A text
    /// change is applied as one `DocumentModel` replacement on the document's
    /// undo stack; bookmark changes go back to the document and the editor
    /// container so the gutter markers update immediately.
    ///
    /// View-only commands (fold-all/unfold-all/toggle-word-wrap) take the same
    /// recording path but execute through ``EditorCommandContext`` against the
    /// live editor, because their effect is not part of the document text.

    /// Installs the live-editor hooks a view-only command needs.
    ///
    /// The closures read the current editor at execution time (not at definition
    /// time), and report whether anything actually changed.

    /// Resolves a registry command against the selected document's live state,
    /// passing the macro-style parameter when the command accepts one.
    ///
    /// Clipboard commands read the current pasteboard and write a returned
    /// payload. `wroteClipboard` lets ``performCommand(identifier:parameter:)``
    /// report success even when the buffer itself did not change (Copy).

    /// Whether a resolved command result would change document content or its
    /// token styles. Selection-only results are read-safe, so Copy, Select All
    /// and the styled-jump commands keep working on a locked document.

    /// Applies a command/replay result to the document as one undoable edit.
    ///
    /// Shared by ``performCommand(identifier:parameter:)`` and macro playback so
    /// a replayed macro lands on the same per-document undo stack as a single
    /// command: one undo restores the pre-command text, selection and bookmarks.

    /// First-responder menu entry point. The menu item carries the registry
    /// identifier in `representedObject`, keeping the action selector stable
    /// while the registry grows.
    @objc func performCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }
    /// First-responder entry point for Edit > Comment/Uncomment.
    ///
    /// The block command's delimiter pair belongs to the focused document's
    /// language, not to the menu: the same Comment/Uncomment menu serves every
    /// tab, so resolving the pair when the menu is built would bake in whichever
    /// language happened to be focused then. This reads it at action time and
    /// hands it to the registry as the macro-style parameter. A language with
    /// no complete pair resolves to `nil`, leaving the command a no-op — the
    /// no-fallback contract; validation disables the item for that language.
    @objc func performCommentCommand(_ sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        let parameter: String?
        switch identifier {
        case "single-line-comment", "single-line-uncomment":
            parameter = CommentPrefixResolver.lineCommentPrefix(
                for: tabStore.selectedDocument)
        default:
            parameter = CommentPrefixResolver.blockCommentParameter(
                for: tabStore.selectedDocument)
        }
        performCommand(identifier: identifier, parameter: parameter)
    }
    /// First-responder entry point for the bookmark group of the Text menu.
    ///
    /// It shares ``performCommand(identifier:)`` with the line-editing items so
    /// both groups run through the same ``DocumentState`` path; the separate
    /// selector only keeps the menu groups distinguishable for validation and
    /// for callers that iterate the line-editing items.
    @objc func performBookmarkCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }
    /// First-responder entry point for the Search > token style items.
    ///
    /// They share ``performCommand(identifier:)`` with every other registry
    /// command; the separate selector only groups them for menu validation.
    @objc func performTokenStyleCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }
    /// First-responder entry point for the Search > Multi-select items.
    ///
    /// Mirrors the token-style group: the menu item carries a registry
    /// identifier in `representedObject`, so one selector covers every command
    /// and validation runs through ``canPerformCommand(identifier:)``.
    @objc func performMultiSelectCommand(withIdentifier sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let identifier = item.representedObject as? String else { return }
        performCommand(identifier: identifier)
    }
    /// First-responder entry points for the Search > Begin/End Select items.
    ///
    /// The items are nil-targeted and take their titles from the registry, but
    /// use one action per toggle instead of a String `representedObject` so the
    /// P17g-1 menu-shape test keeps pinning its own group. Both route through
    /// ``performCommand(identifier:)`` and validate with the same rule.
    @objc func beginEndSelect(_ sender: Any?) {
        performCommand(identifier: "begin-end-select")
    }
    @objc func beginEndSelectColumn(_ sender: Any?) {
        performCommand(identifier: "begin-end-select-column")
    }
    /// Macro menu toggle: starts a fresh recording, or stops the current one.
    @objc func toggleMacroRecording(_ sender: Any?) {
        if macroRecorder.isRecording {
            stopMacroRecording()
        } else {
            startMacroRecording()
        }
    }
    /// Begins recording. Commands run through ``performCommand`` from now on
    /// become the macro's steps; a previous recording is discarded (the same
    /// Notepad++ behaviour of starting over).

    /// Stops recording and makes the result the current "last macro".

    /// Macro > Stop Recording. Separate selector so the menu item can be
    /// validated against the live recording state.
    @objc func stopRecordingMacro(_ sender: Any?) {
        stopMacroRecording()
    }
    /// Macro > Play Last Macro.
    @objc func playLastMacro(_ sender: Any?) {
        guard let macro = lastMacro else { return }
        playMacro(macro)
    }
    /// Macro > Play Macro > <saved name>. The saved name rides in
    /// `representedObject`, so one action covers every saved macro.
    @objc func playSavedMacro(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let macro = MacroStore.macro(named: name) else { return }
        playMacro(macro)
    }
    /// Macro > Save Recording As…: names the current recording and persists it.
    @objc func saveRecordingAs(_ sender: Any?) {
        guard !macroRecorder.isEmpty else { return }
        guard let name = promptForMacroName() else { return }
        do {
            try saveRecording(named: name)
        } catch {
            showError("Failed to save macro: \(error.localizedDescription)")
        }
    }
    /// Persists the current recording under `name`, replacing any saved macro
    /// with that name. Returns the saved macro, or nil when there is nothing to
    /// save. Exposed separately from the prompt so tests can save headlessly.

    /// Macro > Delete Macro > <saved name>.
    @objc func deleteMacro(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        do {
            try MacroStore.remove(named: name)
            flashStatus("Deleted macro “\(name)”")
        } catch {
            showError("Failed to delete macro: \(error.localizedDescription)")
        }
    }
    /// Macro > Run a Macro Multiple Times…. Nil-targeted; the dialog parses
    /// its count and "Run until end of file" choice and calls the core.
    @objc func showRunMacroMultipleTimesDialog(_ sender: Any?) {
        MacroRepeatWindowController.showRunMacroMultipleTimes(for: self)
    }
    /// Tools > MD5 / SHA-1 / SHA-256.
    ///
    /// The digest is computed by the registry (`hash-*` group); this action only
    /// maps the menu's legacy raw value to that identifier. The registry path
    /// digests the selection when there is one and the whole buffer otherwise,
    /// then inserts the digest at the caret as one undoable edit.
    @objc func insertHashDigest(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let algorithm = HashAlgorithm(rawValue: rawValue) else { return }
        performCommand(identifier: algorithm.commandIdentifier)
    }
    /// Tools > Insert Date/Time. The registry formats the timestamp when the
    /// command executes, so replay inserts a fresh value.
    @objc func insertDateTime(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let style = DateTimeStyle(rawValue: rawValue) else { return }
        performCommand(identifier: style.commandIdentifier)
    }
}
