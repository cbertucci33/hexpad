import AppKit
import HexpadKit

extension FindBar {

    func performFind(select: Bool = true, debounce: Bool = false) {
        // The regex button state must track the live query immediately: typing
        // an invalid pattern flags it without waiting for the debounce.
        updateRegexButtonValidity()

        pendingFindWorkItem?.cancel()
        pendingFindWorkItem = nil

        let length = tabStore?.selectedDocument?.textStorage.length ?? 0
        if debounce, SearchBarTiming.shouldDebounce(length: length) {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingFindWorkItem = nil
                self.performFindNow(select: select)
            }
            pendingFindWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval,
                                          execute: work)
            return
        }

        performFindNow(select: select)
    }

    /// Synchronous search used by the debounce's trailing edge and by every
    /// non-typing caller (navigation, toggles, tab switches).
    private func performFindNow(select: Bool) {
        guard let doc = tabStore?.selectedDocument, let textView = editorContainer?.textView else { return }

        let rawPattern = searchField.stringValue
        let pattern = searchPattern
        // A new query starts at the first match; navigation/edits keep the
        // current index so Replace still targets the match the user sees.
        // Compare the raw field text: two different queries can translate to
        // the same extended-mode pattern and must still reset the index.
        if rawPattern != lastQuery {
            currentMatchIndex = 0
        }
        lastQuery = rawPattern
        let scope = activeSearchScope()
        // Ask for one past the cap so the counter can tell an exact list from a
        // truncated one; only the capped prefix is stored and painted.
        let found = SearchEngine.search(doc.text, pattern: pattern, options: searchOptions,
                                        range: scope, limit: Self.maximumMatchCount + 1)
        matchesWereTruncated = found.count > Self.maximumMatchCount
        allMatches = matchesWereTruncated ? Array(found.prefix(Self.maximumMatchCount)) : found
        matchesDocumentID = doc.id
        matchesRevision = doc.textRevision

        if rawPattern.isEmpty {
            // Empty query: show nothing
            matchCountLabel.stringValue = ""
            currentMatchIndex = 0
            matchesWereTruncated = false
            clearHighlights()
            return
        }

        if allMatches.isEmpty {
            // Distinguish a broken regex from an honest zero-result search:
            // SearchEngine silently degrades invalid regex to a literal pass.
            if searchMode == .regex, !SearchEngine.isValidRegex(rawPattern) {
                matchCountLabel.stringValue = "Bad regex"
            } else {
                matchCountLabel.stringValue = "No matches"
            }
            currentMatchIndex = 0
            matchesWereTruncated = false
            clearHighlights()
            return
        }

        // Clamp BEFORE labelling so the counter can never read "7 of 3"
        // after an edit shrank the match list.
        if currentMatchIndex >= allMatches.count {
            currentMatchIndex = 0
        }
        let total = "\(allMatches.count)\(matchesWereTruncated ? "+" : "")"
        matchCountLabel.stringValue = "\(currentMatchIndex + 1) of \(total)"
        applyHighlights()

        // Selection is only applied on explicit navigation/toggle so that
        // typing in the document does not yank the caret to a match.
        guard select else { return }
        let match = allMatches[currentMatchIndex]
        let range = clampedMatchRange(match.range, in: textView)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        lastSelectedMatchRange = range
    }

    /// Returns the selection captured for "In selection", or nil when the
    /// option is off / there was no selection to begin with (Notepad++ falls
    /// back to the whole document in that case).
    ///
    /// A selection equal to the match we last highlighted is our own doing, not
    /// a new user scope, so it must not shrink the search region.
    func activeSearchScope() -> NSRange? {
        guard searchOptions.contains(.inSelection), let textView = editorContainer?.textView else {
            return nil
        }
        let selected = textView.selectedRange
        if let last = lastSelectedMatchRange, NSEqualRanges(selected, last) {
            return selectionScope
        }
        if selected.length > 0 {
            selectionScope = selected
        }
        return selectionScope
    }
}
