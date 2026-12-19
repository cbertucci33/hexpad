import Foundation
enum BookmarkCommandOps {

    /// Bookmarks the current line, or removes its bookmark when present.
    static func toggle(_ state: DocumentState) -> DocumentState {
        var model = BookmarkModel(text: state.text, bookmarkState: state.bookmarkState)
        model.toggle(line: currentLine(in: state))
        return replacingBookmarks(in: state, with: model.bookmarkState)
    }

    /// Moves the caret to the start of the next bookmarked line, wrapping.
    ///
    /// With no bookmarks the state is returned unchanged. A single bookmark
    /// wraps onto itself, matching Notepad++.
    static func next(_ state: DocumentState) -> DocumentState {
        let model = BookmarkModel(text: state.text, bookmarkState: state.bookmarkState)
        guard let bookmark = model.next(afterLine: currentLine(in: state)) else {
            return state
        }
        return moved(to: bookmark, model: model, from: state)
    }

    /// Moves the caret to the start of the previous bookmarked line, wrapping.
    ///
    /// With no bookmarks the state is returned unchanged.
    static func previous(_ state: DocumentState) -> DocumentState {
        let model = BookmarkModel(text: state.text, bookmarkState: state.bookmarkState)
        guard let bookmark = model.previous(beforeLine: currentLine(in: state)) else {
            return state
        }
        return moved(to: bookmark, model: model, from: state)
    }

    /// Removes every bookmark.
    static func clearAll(_ state: DocumentState) -> DocumentState {
        var model = BookmarkModel(text: state.text, bookmarkState: state.bookmarkState)
        model.removeAll()
        return replacingBookmarks(in: state, with: model.bookmarkState)
    }

    // MARK: - Bookmarked-line operations

    /// Removes every bookmarked line. The clipboard-aware variant also
    /// returns those lines as the pasteboard payload.
    static func cutLines(_ state: DocumentState) -> DocumentState {
        applying(BookmarkLineOps.cut(state.text,
                                     selection: state.selection,
                                     bookmarks: state.bookmarkState),
                 tokenStyleState: state.tokenStyleState)
    }

    static func cutLinesWithClipboard(_ state: DocumentState,
                                      clipboard: String?) -> (state: DocumentState, clipboard: String?) {
        let result = BookmarkLineOps.cut(state.text,
                                        selection: state.selection,
                                        bookmarks: state.bookmarkState)
        return (applying(result, tokenStyleState: state.tokenStyleState),
                result.clipboardText)
    }

    /// Copies every bookmarked line and leaves the buffer alone.
    static func copyLinesWithClipboard(_ state: DocumentState,
                                       clipboard: String?) -> (state: DocumentState, clipboard: String?) {
        let result = BookmarkLineOps.copy(state.text,
                                         selection: state.selection,
                                         bookmarks: state.bookmarkState)
        return (state, result.clipboardText)
    }

    /// Replaces bookmarked lines' content with the clipboard's lines.
    static func pasteReplacingLines(_ state: DocumentState,
                                    clipboard: String?) -> (state: DocumentState, clipboard: String?) {
        guard let clipboard else { return (state, nil) }
        let result = BookmarkLineOps.pasteReplacing(state.text,
                                                   selection: state.selection,
                                                   bookmarks: state.bookmarkState,
                                                   clipboard: clipboard)
        return (applying(result, tokenStyleState: state.tokenStyleState), nil)
    }

    /// Removes every bookmarked line without changing the clipboard.
    static func removeLines(_ state: DocumentState) -> DocumentState {
        applying(BookmarkLineOps.remove(state.text,
                                        selection: state.selection,
                                        bookmarks: state.bookmarkState),
                 tokenStyleState: state.tokenStyleState)
    }

    /// Inverts the bookmark set line by line.
    static func inverse(_ state: DocumentState) -> DocumentState {
        applying(BookmarkLineOps.inverse(state.text,
                                         selection: state.selection,
                                         bookmarks: state.bookmarkState),
                 tokenStyleState: state.tokenStyleState)
    }

    /// Removes every line without a bookmark, keeping the bookmarked lines in
    /// document order. Surviving bookmarks slide up to their new line numbers
    /// and keep their notes. With no bookmarks the buffer is emptied, matching
    /// Notepad++; with every line bookmarked the state is returned unchanged.
    static func removeNonBookmarked(_ state: DocumentState) -> DocumentState {
        let lineCount = GutterGeometry.lineCount(in: state.text)
        let valid = state.bookmarkState.bookmarks.filter { $0.line >= 1 && $0.line <= lineCount }
        if valid.count == lineCount { return state }

        let kept = Set(valid.map(\.line))
        let lines = state.text.components(separatedBy: "\n")
        let newText = LineOps.removeNonBookmarkedLines(lines, bookmarkedLines: kept)
            .joined(separator: "\n")
        let bookmarks = BookmarkState(bookmarks: valid.enumerated().map {
            Bookmark(line: $0.offset + 1, note: $0.element.note)
        })
        return DocumentState(text: newText,
                             selection: mappedSelection(state.selection,
                                                        in: state.text,
                                                        keptLines: kept.sorted(),
                                                        newText: newText),
                             bookmarkState: bookmarks,
                             tokenStyleState: state.tokenStyleState)
    }

    /// Puts the caret at the first surviving line at or after its old line.
    /// A whole-line removal has no meaningful column, so the selection collapses.
    private static func mappedSelection(_ selection: NSRange,
                                        in text: String,
                                        keptLines: [Int],
                                        newText: String) -> NSRange {
        let newLength = (newText as NSString).length
        guard !newText.isEmpty, !keptLines.isEmpty else {
            return NSRange(location: 0, length: 0)
        }
        let sourceText = text as NSString
        let clamped = HashCommandOps.clampedSelection(selection, in: sourceText.length)
        let originalLine = GutterGeometry.logicalLine(of: clamped.location, in: text)
        let position = keptLines.firstIndex { $0 >= originalLine } ?? keptLines.count - 1
        let location = min(GutterGeometry.firstCharIndex(of: position + 1, in: newText), newLength)
        return NSRange(location: location, length: 0)
    }

    /// Wraps a line-operation result as a document state, carrying the caller's
    /// token styles forward so line edits never wipe them.
    private static func applying(_ result: BookmarkLineOps.Result,
                                 tokenStyleState: TokenStyleState) -> DocumentState {
        DocumentState(text: result.text,
                      selection: result.selection,
                      bookmarkState: result.bookmarks,
                      tokenStyleState: tokenStyleState)
    }

    // MARK: - Helpers

    /// The 1-based logical line containing the selection's start.
    private static func currentLine(in state: DocumentState) -> Int {
        let length = state.text.utf16.count
        let location = state.selection.location == NSNotFound ? 0 : state.selection.location
        return GutterGeometry.logicalLine(of: max(0, min(location, length)), in: state.text)
    }

    /// Returns `state` with `bookmarkState` replaced and everything else intact.
    private static func replacingBookmarks(in state: DocumentState,
                                           with bookmarks: BookmarkState) -> DocumentState {
        var updated = state
        updated.bookmarkState = bookmarks
        return updated
    }

    /// Returns `state` with a caret at the start of `bookmark`'s line.
    private static func moved(to bookmark: Bookmark,
                              model: BookmarkModel,
                              from state: DocumentState) -> DocumentState {
        var updated = replacingBookmarks(in: state, with: model.bookmarkState)
        updated.selection = NSRange(
            location: GutterGeometry.firstCharIndex(of: bookmark.line, in: state.text),
            length: 0
        )
        return updated
    }
}

/// Implementations of the Search > token style commands.
///
/// Styles live in ``DocumentState/tokenStyleState``; these operations only
/// mutate that value or the selection, never the text. Target resolution for
/// the style commands is shared with Select and Find Next: the selection when
/// it has length, otherwise the word at the caret.
