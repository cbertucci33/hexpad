import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canPerformCommand(identifier: String) -> Bool {
        guard let editor = editorContainer,
              let doc = tabStore.selectedDocument,
              let command = commandRegistry.command(for: identifier) else {
            return false
        }
        if command.viewExecute != nil {
            return canPerformViewCommand(identifier)
        }
        if let blockComment = validateBlockComment(identifier, doc: doc) {
            return blockComment
        }
        if let bookmarked = validateBookmarkedLineCommands(identifier, doc: doc) {
            return bookmarked
        }
        if let applicable = tokenStyleApplicability(identifier: identifier,
                                                    doc: doc,
                                                    editor: editor) {
            return applicable
        }
        let state = DocumentState(text: doc.text,
                                  selection: editor.textView.selectedRange,
                                  bookmarkState: doc.bookmarkState,
                                  tokenStyleState: doc.editorState.tokenStyleState)
        // A registered cheap applicability check answers menu validation without
        // executing the whole command over the document. Read-only documents
        // keep the exact execution path because the read-only gate compares
        // the real result (a read-only document still allows bookmark-only
        // commands).
        if let applicable = cheapCommandApplicability(command, state: state, doc: doc) {
            return applicable
        }
        if let result = commandRegistry.execute(identifier, on: state), command.documentExecute != nil {
            // Read-only documents still allow selection and bookmark changes,
            // but a text or token-style mutation is a no-op there.
            guard !doc.isReadOnly || !commandMutatesDocument(from: state, to: result) else {
                return false
            }
            // Bookmark commands can change only the bookmarks or only the
            // selection; compare the whole state so those are not reported as
            // no-ops.
            return result != state
        }
        let result = command.execute(doc.text, editor.textView.selectedRange)
        return result.text != doc.text && !doc.isReadOnly
    }
    private func cheapCommandApplicability(_ command: EditorCommand,
                                           state: DocumentState,
                                           doc: DocumentModel) -> Bool? {
        guard let applicability = command.applicability, !doc.isReadOnly else { return nil }
        return applicability(state)
    }
    /// Block comment needs the focused language's delimiter pair, which the
    /// bare command does not carry. Validation therefore asks the same
    /// metadata resolver the menu action uses: enabled exactly when the
    /// language declares a complete pair and the document is writable, so
    /// Python/Shell/JSON/Plain/Diff stay disabled rather than guessing a
    /// C-family pair.
    private func validateBlockComment(_ identifier: String, doc: DocumentModel) -> Bool? {
        guard identifier == "toggle-block-comment" else { return nil }
        return !doc.isReadOnly && CommentPrefixResolver.blockCommentParameter(for: doc) != nil
    }
    /// The bookmarked-line commands have applicability rules that the pure
    /// transform cannot express: Copy changes only the pasteboard, Paste needs
    /// a clipboard the command cannot see here, and Inverse is available on any
    /// non-empty document. Copy and Inverse are read-safe; the three editing
    /// commands are disabled on a locked document, exactly as ``commandResult``
    /// would reject their text/bookmark result.
    private func validateBookmarkedLineCommands(_ identifier: String,
                                                doc: DocumentModel) -> Bool? {
        switch identifier {
        case "bookmark-copy-lines":
            return !doc.bookmarkState.isEmpty
        case "bookmark-cut-lines",
             "bookmark-paste-replace-lines",
             "bookmark-remove-lines":
            return !doc.isReadOnly && !doc.bookmarkState.isEmpty
        case "bookmark-inverse":
            return !doc.text.isEmpty
        default:
            return nil
        }
    }
    func canPerformViewCommand(_ identifier: String) -> Bool {
        switch identifier {
        case "select-all-occurrences",
             "multi-select-next-ignore-case",
             "multi-select-next-match-case",
             "multi-select-next-whole-word",
             "multi-select-skip-current",
             "multi-select-undo-latest":
            return canPerformMultiSelectCommand(identifier)
        case "begin-end-select", "begin-end-select-column":
            return canPerformBeginEndSelectCommand(identifier)
        case "fold-all": return canFoldAll()
        case "unfold-all": return canUnfoldAll()
        case "fold-current-level": return canFoldCurrentLevel()
        case "unfold-current-level": return canUnfoldCurrentLevel()
        case "toggle-word-wrap": return editorContainer != nil
        default:
            if let depth = levelCommandDepth(identifier, prefix: "fold-level-") {
                return canFoldLevel(depth)
            }
            if let depth = levelCommandDepth(identifier, prefix: "unfold-level-") {
                return canUnfoldLevel(depth)
            }
            return false
        }
    }
    func canPerformMultiSelectCommand(_ identifier: String) -> Bool {
        guard editorContainer != nil,
              (tabStore.selectedDocument?.textStorage.length ?? 0) > 0 else { return false }
        if identifier == "multi-select-undo-latest" {
            return editorContainer?.canUndoLatestMultiSelect ?? false
        }
        return !findQuery.isEmpty
    }
    func canPerformBeginEndSelectCommand(_ identifier: String) -> Bool {
        guard identifier == "begin-end-select" || identifier == "begin-end-select-column" else {
            return false
        }
        return editorContainer != nil && (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
    }
    func levelCommandDepth(_ identifier: String, prefix: String) -> Int? {
        guard identifier.hasPrefix(prefix),
              let depth = Int(identifier.dropFirst(prefix.count)),
              (1...8).contains(depth) else { return nil }
        return depth
    }
    func tokenStyleApplicability(
        identifier: String,
        doc: DocumentModel,
        editor: EditorContainer
    ) -> Bool? {
        let selection = editor.textView.selectedRange
        let styles = doc.editorState.tokenStyleState

        if let style = tokenStyleNumber(identifier, prefix: "style-all-occurrences-") {
            return !doc.isReadOnly && style > 0
                && SearchEngine.selectionSearchRange(text: doc.text,
                                                     selection: selection) != nil
        }
        if let style = tokenStyleNumber(identifier, prefix: "style-one-token-") {
            return !doc.isReadOnly && style > 0
                && SearchEngine.selectionSearchRange(text: doc.text,
                                                     selection: selection) != nil
        }
        if identifier == "clear-style-all" {
            return !doc.isReadOnly && !styles.isEmpty
        }
        if let style = tokenStyleNumber(identifier, prefix: "clear-style-") {
            return !doc.isReadOnly && styles.hasRanges(for: style)
        }
        if let style = tokenStyleNumber(identifier, prefix: "jump-up-") {
            return styles.hasRanges(for: style)
        }
        if let style = tokenStyleNumber(identifier, prefix: "jump-down-") {
            return styles.hasRanges(for: style)
        }
        if let style = tokenStyleNumber(identifier, prefix: "copy-styled-text-") {
            return styles.hasRanges(for: style)
        }
        if identifier == "copy-styled-text-all" {
            return !doc.text.isEmpty
        }
        return nil
    }
    func tokenStyleNumber(_ identifier: String, prefix: String) -> Int? {
        guard identifier.hasPrefix(prefix) else { return nil }
        let suffix = identifier.dropFirst(prefix.count)
        guard let style = Int(suffix),
              TokenStyleState.styleNumbers.contains(style) else { return nil }
        return style
    }
    @discardableResult
    func performCommand(identifier: String, parameter: String? = nil) -> Bool {
        guard let editor = editorContainer,
              let doc = tabStore.selectedDocument,
              let command = commandRegistry.command(for: identifier) else {
            return false
        }

        if command.viewExecute != nil {
            // The single macro capture point, view-command path. Recording
            // happens before execution, matching the text-command path.
            macroRecorder.record(identifier, parameter: parameter)
            return commandRegistry.executeView(identifier,
                                               context: editorCommandContext(for: editor)) ?? false
        }

        guard let outcome = commandResult(identifier: identifier,
                                          parameter: parameter,
                                          doc: doc,
                                          editor: editor) else {
            return false
        }

        // The single macro capture point: every command that actually runs
        // through the registry is appended while recording. Replay never calls
        // back into here — `MacroModel.replay` runs each step through the
        // registry directly and the app applies one final result — so playing a
        // macro cannot re-record its own steps.
        macroRecorder.record(identifier, parameter: parameter)

        let changed = applyCommandResult(outcome.state, to: doc, editor: editor)
        return changed || outcome.wroteClipboard
    }
    func editorCommandContext(for editor: EditorContainer) -> EditorCommandContext {
        EditorCommandContext(
            foldAll: { editor.foldAll() > 0 },
            unfoldAll: { editor.unfoldAll() > 0 },
            toggleWordWrap: { editor.setWordWrapEnabled(!editor.isWordWrapEnabled) },
            foldCurrentLevel: { editor.foldCurrentLevel() },
            unfoldCurrentLevel: { editor.unfoldCurrentLevel() },
            foldLevel: { editor.foldLevel($0) > 0 },
            unfoldLevel: { editor.unfoldLevel($0) > 0 },
            multiSelect: { [weak self] operation in
                guard let self else { return false }
                return editor.performMultiSelect(operation, query: self.findQuery)
            },
            beginEndSelect: { editor.performBeginEndSelect($0) }
        )
    }
    func commandResult(
        identifier: String,
        parameter: String?,
        doc: DocumentModel,
        editor: EditorContainer
    ) -> (state: DocumentState, wroteClipboard: Bool)? {
        let state = DocumentState(text: doc.text,
                                  selection: editor.textView.selectedRange,
                                  bookmarkState: doc.bookmarkState,
                                  tokenStyleState: doc.editorState.tokenStyleState)
        guard let command = commandRegistry.command(for: identifier) else { return nil }
        if let parameter, let makeAction = command.parameterizedExecute {
            let result = makeAction(parameter)(state.text, state.selection)
            let output = DocumentState(text: result.text,
                                       selection: result.selection,
                                       bookmarkState: state.bookmarkState,
                                       tokenStyleState: state.tokenStyleState)
            guard !doc.isReadOnly || !commandMutatesDocument(from: state, to: output) else {
                return nil
            }
            return (output, false)
        }
        if command.clipboardExecute != nil {
            let pasteboard = NSPasteboard.general
            let output = commandRegistry.execute(identifier,
                                                 on: state,
                                                 clipboard: pasteboard.string(forType: .string))
            guard let output else { return nil }
            // Read-only documents must not reach the pasteboard write for a
            // command whose content change the apply path would reject. Cut
            // Lines is the case that matters: writing the payload first would
            // empty the clipboard even though the buffer stays untouched. A
            // bookmark-only difference counts here too, because Cut removes the
            // bookmarks even when the removed line text is empty.
            let mutatesContent = commandMutatesDocument(from: state, to: output.state)
                || output.state.bookmarkState != state.bookmarkState
            guard !doc.isReadOnly || !mutatesContent else {
                return nil
            }
            if let payload = output.clipboard {
                pasteboard.clearContents()
                pasteboard.setString(payload, forType: .string)
            }
            return (output.state, output.clipboard != nil)
        }
        guard let result = commandRegistry.execute(identifier, on: state) else { return nil }
        guard !doc.isReadOnly || !commandMutatesDocument(from: state, to: result) else {
            return nil
        }
        return (result, false)
    }
    func commandMutatesDocument(
        from current: DocumentState,
        to result: DocumentState
    ) -> Bool {
        result.text != current.text || result.tokenStyleState != current.tokenStyleState
    }
    @discardableResult
    func applyCommandResult(
        _ result: DocumentState,
        to doc: DocumentModel,
        editor: EditorContainer
    ) -> Bool {
        let original = doc.text
        let originalTokenStyles = doc.editorState.tokenStyleState
        var didChange = false

        if result.text != original {
            // Apply the smallest replacement so bookmark remapping sees a
            // meaningful edit instead of a whole-buffer rewrite, and the whole
            // command stays a single undo step. On a read-only document the
            // model rejects both calls; report no change rather than a
            // rejected edit.
            if !doc.isReadOnly {
                if let change = MultiCaretEditing.change(from: original, to: result.text) {
                    doc.replaceCharacters(in: change.range, with: change.replacement)
                }
                // Defensive fallback: the diff must reproduce the command's text.
                if doc.text != result.text {
                    doc.replaceAllText(with: result.text)
                }
            }
            didChange = !doc.isReadOnly
        }

        if result.bookmarkState != doc.bookmarkState {
            doc.bookmarkState = result.bookmarkState
            editor.applyBookmarkState(result.bookmarkState)
            didChange = true
        }

        // Token styles live in the document's editor state. When the command
        // changed them (the style/clear commands), adopt the result. When the
        // command left them untouched but its text edit moved ranges, the
        // storage observer has already remapped the document's state, so the
        // stale pre-edit value must not be written back. Macro replay can hand
        // this path a style-only change the live command gate never saw, so a
        // locked document skips the write here too.
        if result.tokenStyleState != originalTokenStyles, !doc.isReadOnly {
            doc.editorState.tokenStyleState = result.tokenStyleState
            editor.textView.applyTokenStyles(result.tokenStyleState,
                                             theme: theme(for: editor))
            didChange = true
        }

        let textLength = (doc.text as NSString).length
        let location = min(max(0, result.selection.location), textLength)
        let length = min(max(0, result.selection.length), textLength - location)
        let restored = NSRange(location: location, length: length)
        if editor.textView.selectedRange != restored {
            editor.textView.setSelectedRange(restored)
            editor.textView.scrollRangeToVisible(restored)
            didChange = true
        }

        guard didChange else { return false }

        // The model already posted its own text-change notice. Republish the
        // document-modified notice as the existing save/close paths do so tab
        // dirty dots and the status bar update even when the command was the
        // only mutation in this run loop turn.
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        return true
    }
}
