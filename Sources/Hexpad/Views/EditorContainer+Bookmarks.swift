import AppKit
import HexpadKit

extension EditorContainer {

    /// Toggles the bookmark on `line` for the selected document.
    ///
    /// - Returns: `true` when `line` exists and its bookmark was toggled.
    @discardableResult
    func toggleBookmark(atLine line: Int) -> Bool {
        syncBookmarkModelTextIfNeeded()
        guard var model = bookmarkModel, model.isValid(line: line) else { return false }
        model.toggle(line: line)
        adoptBookmarkModel(model)
        return true
    }

    /// Adopts `state` for the bound document, for example after a bookmark
    /// command ran through the registry.
    func applyBookmarkState(_ state: BookmarkState) {
        guard let document = boundDocument else { return }
        adoptBookmarkModel(BookmarkModel(text: document.text, bookmarkState: state))
    }

    /// Adopts a model, writing its state through to the per-document store and
    /// the document's persisted bookmark state.
    func adoptBookmarkModel(_ model: BookmarkModel) {
        bookmarkModel = model
        bookmarkModelTextIsStale = false
        if let document = boundDocument {
            bookmarkStates[document.id] = model.bookmarkState
            document.bookmarkState = model.bookmarkState
        }
        ruler.needsDisplay = true
    }

    /// Refreshes the bookmark model's copy of the document text after a run of
    /// edits that happened while no bookmarks existed. Only consumers that ask
    /// line-validity questions need this; marker drawing reads the empty state.
    func syncBookmarkModelTextIfNeeded() {
        guard bookmarkModelTextIsStale,
              let document = boundDocument,
              var model = bookmarkModel else { return }
        model.updateText(document.text)
        bookmarkModel = model
        bookmarkModelTextIsStale = false
    }

    /// Rebuilds the bookmark model for the bound document, preferring the
    /// in-memory state for this tab and falling back to the persisted state in
    /// `DocumentModel.bookmarkState`.
    func bindBookmarks(for document: DocumentModel?) {
        guard let document else {
            bookmarkModel = nil
            bookmarkModelTextIsStale = false
            ruler.needsDisplay = true
            return
        }
        let state = bookmarkStates[document.id] ?? document.bookmarkState
        // Building a model with no bookmarks is a pure state carrier: the
        // initializer skips the document-wide line-count scan for an empty
        // state, so bind stays free when the user has no bookmarks.
        let model = BookmarkModel(text: document.text, bookmarkState: state)
        bookmarkBindCount += 1
        bookmarkStates[document.id] = model.bookmarkState
        document.bookmarkState = model.bookmarkState
        bookmarkModel = model
        bookmarkModelTextIsStale = false
        ruler.needsDisplay = true
    }

    /// Writes the bound document's bookmark state back to it before unbinding.
    func flushBookmarkState() {
        guard let document = boundDocument, let model = bookmarkModel else { return }
        bookmarkStates[document.id] = model.bookmarkState
        document.bookmarkState = model.bookmarkState
    }

    /// Drops the per-document caches kept for a tab that has been closed.
    /// Called by the controller once the document is no longer open in either
    /// group, so a long session cannot retain every closed tab's state.
    func forgetDocumentState(for id: UUID) {
        foldStates.removeValue(forKey: id)
        bookmarkStates.removeValue(forKey: id)
        hideStates.removeValue(forKey: id)
    }
}
