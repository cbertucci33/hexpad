import AppKit
import HexpadKit

extension FindBar {

    // MARK: - Search history

    func loadSearchHistory() {
        searchHistory = Array((UserDefaults.standard.stringArray(forKey: Self.searchHistoryKey) ?? [])
            .prefix(Self.searchHistoryLimit))
    }

    func commitSearchHistory() {
        let query = searchField.stringValue
        guard !query.isEmpty else { return }
        searchHistory.removeAll { $0 == query }
        searchHistory.insert(query, at: 0)
        if searchHistory.count > Self.searchHistoryLimit {
            searchHistory.removeLast(searchHistory.count - Self.searchHistoryLimit)
        }
        UserDefaults.standard.set(searchHistory, forKey: Self.searchHistoryKey)
        historyIndex = nil
    }

    /// Up/Down cycle through recent queries. Starting from an empty field
    /// loads the newest; Down past the newest clears the field again.
    func moveInHistory(up goOlder: Bool) {
        guard !searchHistory.isEmpty else { return }
        if let index = historyIndex {
            if goOlder {
                guard index + 1 < searchHistory.count else { NSSound.beep(); return }
                historyIndex = index + 1
                searchField.stringValue = searchHistory[index + 1]
            } else {
                if index > 0 {
                    historyIndex = index - 1
                    searchField.stringValue = searchHistory[index - 1]
                } else {
                    historyIndex = nil
                    searchField.stringValue = ""
                }
            }
        } else {
            // From an empty field either arrow opens history at the newest
            // entry; Up then walks older, Down walks newer / clears.
            guard searchField.stringValue.isEmpty else { return }
            historyIndex = 0
            searchField.stringValue = searchHistory[0]
        }
        performFind()
    }

    /// Ensures `allMatches` describes the focused document's current text.
    ///
    /// The bar can be hidden while the document keeps changing, and tab
    /// switches change the document underneath an open bar. Either case makes
    /// the cached list unreliable, so Find Next/Previous re-run the search
    /// (without moving the selection) before navigating.
    private func prepareForNavigation() -> Bool {
        guard let doc = tabStore?.selectedDocument else { return false }
        if !isVisible || doc.id != matchesDocumentID || doc.textRevision != matchesRevision {
            performFind(select: false)
        }
        return !allMatches.isEmpty
    }

    func findNext() {
        guard prepareForNavigation() else { return }
        commitSearchHistory()
        if !searchOptions.contains(.wrapAround), currentMatchIndex == allMatches.count - 1 {
            NSSound.beep()
            updateMatchDisplay()
            return
        }
        currentMatchIndex = (currentMatchIndex + 1) % allMatches.count
        updateMatchDisplay()
    }

    func findPrevious() {
        guard prepareForNavigation() else { return }
        commitSearchHistory()
        if !searchOptions.contains(.wrapAround), currentMatchIndex == 0 {
            NSSound.beep()
            updateMatchDisplay()
            return
        }
        currentMatchIndex = (currentMatchIndex - 1 + allMatches.count) % allMatches.count
        updateMatchDisplay()
    }

    // MARK: - Select and Find / Find (Volatile)

    /// Search > Select and Find Next/Previous.
    ///
    /// Seeds the find state from `term` (the caller resolved the selection or
    /// word at the caret) exactly as if it had been typed: field, history and
    /// `lastQuery` move together, so a following Cmd+G continues from here.
    /// Then jumps to the neighbouring match, skipping the occurrence the
    /// command was invoked from.
    @discardableResult
    func selectAndFind(_ term: String, direction: SearchDirection, anchor: NSRange) -> Bool {
        guard let doc = tabStore?.selectedDocument, !term.isEmpty else { return false }
        searchField.stringValue = term
        commitSearchHistory()
        // Build the match list without yanking the selection first; the jump
        // below is the only selection change this action makes.
        performFind(select: false)
        guard let index = SearchEngine.targetMatchIndex(
            in: allMatches, from: anchor, direction: direction,
            wrap: searchOptions.contains(.wrapAround)) else { return false }
        currentMatchIndex = index
        updateMatchDisplay()
        return true
    }

    /// Search > Find (Volatile) Next/Previous.
    ///
    /// One-shot: searches `term` with the bar's current mode and flags but
    /// leaves the whole find state untouched (no field, history, match list or
    /// label update). The selection *is* the query here, so the "Selection"
    /// scope flag is not applied and the whole buffer is searched.
    @discardableResult
    func findVolatile(_ term: String, direction: SearchDirection, anchor: NSRange) -> Bool {
        guard let doc = tabStore?.selectedDocument,
              let textView = editorContainer?.textView,
              !term.isEmpty else { return false }
        // Extended mode rewrites escapes before matching, exactly like the
        // field-driven searchPattern path.
        let pattern = searchMode == .extended ? ExtendedSearch.translate(term) : term
        let matches = SearchEngine.search(doc.text, pattern: pattern, options: searchOptions)
        guard let index = SearchEngine.targetMatchIndex(
            in: matches, from: anchor, direction: direction,
            wrap: searchOptions.contains(.wrapAround)) else { return false }
        let range = clampedMatchRange(matches[index].range, in: textView)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        return true
    }

    private func updateMatchDisplay() {
        guard let textView = editorContainer?.textView,
              allMatches.indices.contains(currentMatchIndex) else { return }
        let range = clampedMatchRange(allMatches[currentMatchIndex].range, in: textView)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        lastSelectedMatchRange = range
        let total = "\(allMatches.count)\(matchesWereTruncated ? "+" : "")"
        matchCountLabel.stringValue = "\(currentMatchIndex + 1) of \(total)"
    }
}
