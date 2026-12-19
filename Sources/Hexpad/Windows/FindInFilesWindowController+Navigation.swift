import AppKit
import HexpadKit

extension FindInFilesWindowController {
    // MARK: - Result navigation

    /// Rebuilds the flat navigation order for the current mode and clears the
    /// cursor. Files mode lists each file once (its first hit is the target);
    /// documents mode lists each match row and skips all header rows.
    func rebuildResultRows() {
        switch mode {
        case .files:
            resultRows = results.indices.filter { !results[$0].1.isEmpty }
        case .documents:
            resultRows = liveResultRows()
        }
        currentResultIndex = -1
        resultsTable.deselectAll(nil)
    }

    /// Table rows for matches whose documents are still open, in display order.
    /// Header rows and matches owned by closed documents are excluded, so the
    /// next F4 / Shift+F4 jump always lands on a live buffer.
    func liveResultRows() -> [Int] {
        documentRows.indices.filter { row in
            guard case .match(let groupIndex, _) = documentRows[row] else { return false }
            return documentGroups[groupIndex].isDocumentOpen
        }
    }

    /// Drops match rows whose documents were closed since the row model was
    /// last rebuilt, so F4 / Shift+F4 never land on a dead hit. Dead groups stay
    /// in the table (headers and rows) but render disabled; keeping their
    /// indices stable means fold state and group indices do not shift when a
    /// tab closes. The cursor stays on the same match while it is still live.
    func pruneClosedResultRows() {
        guard mode == .documents else { return }
        let previousRow = resultRows.indices.contains(currentResultIndex)
            ? resultRows[currentResultIndex] : nil
        let liveRows = liveResultRows()
        guard liveRows != resultRows else { return }
        resultRows = liveRows
        if let previousRow, let index = liveRows.firstIndex(of: previousRow) {
            currentResultIndex = index
        } else {
            currentResultIndex = -1
        }
        // Re-render so rows for the closed document show their disabled state.
        resultsTable.reloadData()
    }

    /// Search > Next Result (F4). Moves to the next row in navigation order,
    /// wrapping from the last result back to the first.
    func nextResult() {
        pruneClosedResultRows()
        guard !resultRows.isEmpty else {
            if documentsClosedMessageNeeded() {
                statusLabel.stringValue = "Matching documents are closed"
            }
            return
        }
        if currentResultIndex < 0 {
            currentResultIndex = 0
        } else {
            currentResultIndex = (currentResultIndex + 1) % resultRows.count
        }
        jumpToCurrentResult()
    }

    /// Search > Previous Result (Shift+F4). Wrapping mirrors `nextResult`;
    /// with no cursor yet it starts at the last result, N++ style.
    func previousResult() {
        pruneClosedResultRows()
        guard !resultRows.isEmpty else {
            if documentsClosedMessageNeeded() {
                statusLabel.stringValue = "Matching documents are closed"
            }
            return
        }
        if currentResultIndex < 0 {
            currentResultIndex = resultRows.count - 1
        } else {
            currentResultIndex = (currentResultIndex - 1 + resultRows.count) % resultRows.count
        }
        jumpToCurrentResult()
    }

    /// True when an empty navigation list is explained by closed documents
    /// rather than by a search with no hits.
    func documentsClosedMessageNeeded() -> Bool {
        mode == .documents
            && documentGroups.contains { !$0.isDocumentOpen && !$0.matches.isEmpty }
    }

    /// Same action names as the main window's passthroughs. The results
    /// window is its own responder chain root, so its menu items stay live
    /// while it is key.
    @objc func nextSearchResult(_ sender: Any?) { nextResult() }
    @objc func previousSearchResult(_ sender: Any?) { previousResult() }

    func jumpToCurrentResult() {
        guard resultRows.indices.contains(currentResultIndex) else { return }
        let row = resultRows[currentResultIndex]
        resultsTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        resultsTable.scrollRowToVisible(row)
        updateSummaryStatus()
        openRow(row)
    }

    @objc func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        directory = url
        folderLabel.stringValue = url.path
    }

    @objc func runSearch() {
        enterFilesMode()
        guard let directory else {
            statusLabel.stringValue = "Choose a folder first"
            return
        }
        let pattern = patternField.stringValue
        guard !pattern.isEmpty else { return }

        var options: SearchOptions = []
        if regexCheckbox.state == .on { options.insert(.regex) }
        if caseCheckbox.state == .on { options.insert(.caseSensitive) }

        searchButton.isEnabled = false
        replaceAllButton.isEnabled = false
        statusLabel.stringValue = "Searching…"
        results = []
        replaceCounts = [:]

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let includeGlobs = self?.includeGlobs ?? []
            let excludeGlobs = self?.excludeGlobs ?? []
            let hits = SearchEngine.searchInFiles(directory: directory, pattern: pattern,
                                                  options: options,
                                                  includeGlobs: includeGlobs,
                                                  excludeGlobs: excludeGlobs)
            DispatchQueue.main.async {
                guard let self else { return }
                self.results = hits
                self.rebuildResultRows()
                self.resultsTable.reloadData()
                self.searchButton.isEnabled = true
                self.replaceAllButton.isEnabled = true
                let fileCount = hits.count
                let matchCount = hits.reduce(0) { $0 + $1.1.count }
                self.statusLabel.stringValue = fileCount == 0
                    ? "No matches"
                    : "\(matchCount) matches in \(fileCount) files"
            }
        }
    }

    /// Replaces every match under the chosen folder, then reports per-file
    /// replacement counts in the same table used for search hits.
    @objc func replaceAllInFiles() {
        enterFilesMode()
        guard let directory else {
            statusLabel.stringValue = "Choose a folder first"
            return
        }
        let pattern = patternField.stringValue
        guard !pattern.isEmpty else { return }
        let replacement = replaceField.stringValue

        var options: SearchOptions = []
        if regexCheckbox.state == .on { options.insert(.regex) }
        if caseCheckbox.state == .on { options.insert(.caseSensitive) }

        searchButton.isEnabled = false
        replaceAllButton.isEnabled = false
        statusLabel.stringValue = "Replacing…"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let includeGlobs = self?.includeGlobs ?? []
            let excludeGlobs = self?.excludeGlobs ?? []
            let replaced = SearchEngine.replaceInFiles(directory: directory, pattern: pattern,
                                                       replacement: replacement, options: options,
                                                       includeGlobs: includeGlobs,
                                                       excludeGlobs: excludeGlobs)
            DispatchQueue.main.async {
                guard let self else { return }
                self.searchButton.isEnabled = true
                self.replaceAllButton.isEnabled = true

                self.replaceCounts = Dictionary(replaced, uniquingKeysWith: { first, _ in first })
                // Keep existing hit rows where possible; add rows for files the
                // replace touched but a prior search may not have listed.
                var knownURLs = Set(self.results.map { $0.0 })
                for (url, _) in replaced where !knownURLs.contains(url) {
                    self.results.append((url, []))
                    knownURLs.insert(url)
                }
                self.rebuildResultRows()
                self.resultsTable.reloadData()

                let total = replaced.reduce(0) { $0 + $1.1 }
                self.statusLabel.stringValue = replaced.isEmpty
                    ? "No matches to replace"
                    : "Replaced \(total) matches in \(replaced.count) files"
            }
        }
    }

    /// Double-click on a row. `clickedRow` is set for the mouse gesture; fall
    /// back to the selection for programmatic/test callers.
    @objc func openSelected() {
        let row = resultsTable.clickedRow >= 0 ? resultsTable.clickedRow : resultsTable.selectedRow
        openRow(row)
    }

    /// Enter on the selected row: the Mac equivalent of N++'s results-window
    /// F7 focus + Enter jump. Kept separate from the double-click handler so
    /// tests and the key handler share one entry point.
    func openSelectedRow() {
        openRow(resultsTable.selectedRow)
    }

    /// Jumps to the result on `row`, using the mode's existing path. Shared by
    /// double-click, Enter and keyboard result navigation.
    func openRow(_ row: Int) {
        switch mode {
        case .files:
            guard row >= 0, row < results.count else { return }
            let (url, matches) = results[row]
            guard let first = matches.first else { return }
            onOpenMatch?(url, first.range)
        case .documents:
            guard row >= 0, row < documentRows.count else { return }
            guard case .match(let groupIndex, let matchIndex) = documentRows[row] else { return }
            let group = documentGroups[groupIndex]
            guard group.matches.indices.contains(matchIndex) else { return }
            // Double-click can still target a row whose document closed after
            // the table was built. Refresh the disabled styling and say why
            // instead of silently doing nothing.
            guard let document = group.document else {
                pruneClosedResultRows()
                statusLabel.stringValue = "\(group.title) is closed"
                return
            }
            onOpenDocumentMatch?(document, group.matches[matchIndex].range)
        }
    }
}
