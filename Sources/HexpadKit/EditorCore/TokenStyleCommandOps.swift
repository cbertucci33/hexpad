import Foundation
enum TokenStyleCommandOps {

    /// Styles every occurrence of the selection-or-word-at-caret.
    static func styleAllOccurrences(style: Int) -> EditorCommand.DocumentAction {
        { state in
            guard let target = targetRange(in: state) else { return state }
            let token = (state.text as NSString).substring(with: target)
            var model = TokenStyleModel(text: state.text,
                                        tokenStyleState: state.tokenStyleState)
            guard model.styleAllOccurrences(of: token, as: style) else { return state }
            return replacingStyles(in: state, with: model.tokenStyleState)
        }
    }

    /// Styles only the exact current selection-or-word range.
    static func styleOneToken(style: Int) -> EditorCommand.DocumentAction {
        { state in
            guard let target = targetRange(in: state) else { return state }
            var model = TokenStyleModel(text: state.text,
                                        tokenStyleState: state.tokenStyleState)
            guard model.style(target, as: style) else { return state }
            return replacingStyles(in: state, with: model.tokenStyleState)
        }
    }

    /// Removes every range carrying `style`.
    static func clear(style: Int) -> EditorCommand.DocumentAction {
        { state in
            var model = TokenStyleModel(text: state.text,
                                        tokenStyleState: state.tokenStyleState)
            guard model.removeAll(style: style) else { return state }
            return replacingStyles(in: state, with: model.tokenStyleState)
        }
    }

    /// Removes every styled range in every style.
    static func clearAll(_ state: DocumentState) -> DocumentState {
        var model = TokenStyleModel(text: state.text,
                                    tokenStyleState: state.tokenStyleState)
        guard model.removeAll() else { return state }
        return replacingStyles(in: state, with: model.tokenStyleState)
    }

    /// Moves the caret to the previous `style` range, wrapping.
    static func jumpUp(style: Int) -> EditorCommand.DocumentAction {
        { state in
            let model = TokenStyleModel(text: state.text,
                                        tokenStyleState: state.tokenStyleState)
            guard let range = model.previousRange(for: style, before: caret(in: state)) else {
                return state
            }
            return moved(to: range, from: state)
        }
    }

    /// Moves the caret to the next `style` range, wrapping.
    static func jumpDown(style: Int) -> EditorCommand.DocumentAction {
        { state in
            let model = TokenStyleModel(text: state.text,
                                        tokenStyleState: state.tokenStyleState)
            guard let range = model.nextRange(for: style, after: caret(in: state)) else {
                return state
            }
            return moved(to: range, from: state)
        }
    }

    /// Copies every range carrying `style` to the pasteboard.
    static func copyStyledText(style: Int) -> EditorCommand.ClipboardAction {
        { state, _ in
            let model = TokenStyleModel(text: state.text,
                                        tokenStyleState: state.tokenStyleState)
            guard let text = model.styledText(for: style) else { return (state, nil) }
            return (state, text)
        }
    }

    /// Copies every styled range across all styles to the pasteboard.
    static func copyAllStyledText(_ state: DocumentState,
                                  _ clipboard: String?) -> (state: DocumentState, clipboard: String?) {
        let model = TokenStyleModel(text: state.text,
                                    tokenStyleState: state.tokenStyleState)
        guard let text = model.allStyledText() else { return (state, nil) }
        return (state, text)
    }

    // MARK: - Helpers

    /// The selection when it has length, otherwise the word at the caret.
    private static func targetRange(in state: DocumentState) -> NSRange? {
        SearchEngine.selectionSearchRange(text: state.text, selection: state.selection)
    }

    /// The selection's location, clamped to a caret position.
    private static func caret(in state: DocumentState) -> Int {
        let length = (state.text as NSString).length
        guard state.selection.location != NSNotFound else { return 0 }
        return min(max(0, state.selection.location), length)
    }

    /// Returns `state` with the token styles replaced and everything else intact.
    private static func replacingStyles(in state: DocumentState,
                                        with styles: TokenStyleState) -> DocumentState {
        var updated = state
        updated.tokenStyleState = styles
        return updated
    }

    /// Returns `state` with a collapsed caret at the start of `range`.
    private static func moved(to range: NSRange, from state: DocumentState) -> DocumentState {
        var updated = state
        updated.selection = NSRange(location: range.location, length: 0)
        return updated
    }
}
