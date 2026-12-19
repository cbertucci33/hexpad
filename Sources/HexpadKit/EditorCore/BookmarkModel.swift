import Foundation

/// The bookmarks of one document, kept in step with its current text.
///
/// The model owns the document text only to answer line questions: which lines
/// exist, where a line starts, and which line survives an edit. Bookmark state
/// lives in a ``BookmarkState`` so a later session slice can persist it without
/// persisting the text.
///
/// Like ``FoldModel`` the model is pure and Kit-side. It has no `NSTextView`
/// dependency; the gutter margin and command layers consume it.
public struct BookmarkModel {

    /// The document text the bookmarks are valid against.
    public private(set) var text: String

    /// The bookmarks, persisted independently of the text.
    public private(set) var bookmarkState: BookmarkState

    /// Creates a model, dropping bookmarks on lines the text does not have.
    ///
    /// Restoring a state before the document is loaded is allowed; invalid
    /// lines are discarded rather than clamped, because a bookmark should never
    /// silently jump to an unrelated line.
    public init(text: String, bookmarkState: BookmarkState = BookmarkState()) {
        self.text = text
        // Nothing to validate: skip the document-wide line-count scan. This is
        // the common case on tab bind for documents the user never bookmarked.
        guard !bookmarkState.isEmpty else {
            self.bookmarkState = bookmarkState
            return
        }
        let lineCount = GutterGeometry.lineCount(in: text)
        self.bookmarkState = BookmarkState(
            bookmarks: bookmarkState.bookmarks.filter { $0.line <= lineCount }
        )
    }

    /// The bookmarks, sorted by line.
    public var bookmarks: [Bookmark] { bookmarkState.bookmarks }

    /// Number of bookmarked lines.
    public var count: Int { bookmarkState.count }

    /// Whether no line is bookmarked.
    public var isEmpty: Bool { bookmarkState.isEmpty }

    /// Number of logical lines in the current text.
    public var lineCount: Int { GutterGeometry.lineCount(in: text) }

    /// Whether `line` exists in the current text.
    public func isValid(line: Int) -> Bool {
        line >= 1 && line <= lineCount
    }

    /// Whether `line` is bookmarked.
    public func isBookmarked(line: Int) -> Bool {
        bookmarkState.isBookmarked(line: line)
    }

    /// The bookmark on `line`, if any.
    public func bookmark(atLine line: Int) -> Bookmark? {
        bookmarkState.bookmark(atLine: line)
    }

    /// The note attached to `line`, if any.
    public func note(forLine line: Int) -> String? {
        bookmarkState.note(forLine: line)
    }

    /// Bookmarks `line`, optionally attaching a note.
    ///
    /// - Returns: `true` when the line exists and was not already bookmarked.
    @discardableResult
    public mutating func add(line: Int, note: String? = nil) -> Bool {
        guard isValid(line: line) else { return false }
        return bookmarkState.add(line: line, note: note)
    }

    /// Removes the bookmark on `line`.
    ///
    /// - Returns: `true` when the line was bookmarked.
    @discardableResult
    public mutating func remove(line: Int) -> Bool {
        bookmarkState.remove(line: line)
    }

    /// Removes every bookmark.
    public mutating func removeAll() {
        bookmarkState.removeAll()
    }

    /// Removes every bookmark. Alias for ``removeAll()``.
    public mutating func clear() {
        bookmarkState.removeAll()
    }

    /// Adds `line` when absent, or removes it when present.
    ///
    /// - Returns: `true` when the line is bookmarked afterwards. A line outside
    ///   the document cannot be toggled.
    @discardableResult
    public mutating func toggle(line: Int, note: String? = nil) -> Bool {
        if bookmarkState.isBookmarked(line: line) {
            bookmarkState.remove(line: line)
            return false
        }
        guard isValid(line: line) else { return false }
        bookmarkState.add(line: line, note: note)
        return true
    }

    /// Replaces the note attached to `line`.
    ///
    /// - Returns: `true` when the line was bookmarked.
    @discardableResult
    public mutating func setNote(_ note: String?, forLine line: Int) -> Bool {
        bookmarkState.setNote(note, forLine: line)
    }

    /// The next bookmark strictly after `line`, wrapping to the first.
    public func next(afterLine line: Int) -> Bookmark? {
        bookmarkState.next(afterLine: line)
    }

    /// The previous bookmark strictly before `line`, wrapping to the last.
    public func previous(beforeLine line: Int) -> Bookmark? {
        bookmarkState.previous(beforeLine: line)
    }

    // MARK: - Remapping

    /// Remaps the bookmarks across an edit, returning a new state.
    ///
    /// Pure: the receiver's text and bookmarks are unchanged.
    public func remappedState(for edit: FoldTextEdit, in newText: String) -> BookmarkState {
        bookmarkState.remapped(from: text, for: edit, to: newText)
    }

    /// Remaps the bookmarks across an edit, returning a new model over
    /// `newText`.
    public func remapped(for edit: FoldTextEdit, in newText: String) -> BookmarkModel {
        BookmarkModel(text: newText, bookmarkState: remappedState(for: edit, in: newText))
    }

    /// Applies an edit: remaps the bookmarks and adopts `newText`.
    public mutating func remap(for edit: FoldTextEdit, in newText: String) {
        bookmarkState = remappedState(for: edit, in: newText)
        text = newText
    }

    /// Adopts `newText` without an edit, keeping only bookmarks on lines that
    /// still exist.
    ///
    /// Use this for changes that are not a single text edit, such as reloading
    /// a file from disk.
    public mutating func updateText(_ newText: String) {
        text = newText
        let lineCount = GutterGeometry.lineCount(in: newText)
        bookmarkState = BookmarkState(
            bookmarks: bookmarkState.bookmarks.filter { $0.line <= lineCount }
        )
    }

    /// The state revalidated against `newText`, dropping lines that no longer
    /// exist.
    public func revalidatedState(in newText: String) -> BookmarkState {
        let lineCount = GutterGeometry.lineCount(in: newText)
        return BookmarkState(bookmarks: bookmarkState.bookmarks.filter { $0.line <= lineCount })
    }
}
