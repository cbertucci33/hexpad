import AppKit
import HexpadKit

extension FindInFilesWindowController {
    func enterFilesMode() {
        guard mode != .files else { return }
        mode = .files
        window?.title = "Find in Files"
        setFileInputsVisible(true)
        rebuildResultRows()
        resultsTable.reloadData()
    }

    /// Shows Find All results for open documents. `searchDescription` is the
    /// query echoed in the status line; the controller stays dumb about how the
    /// search was produced. A different query appends a new foldable batch;
    /// the same query refreshes the existing batch in place.
    func showDocumentResults(groups: [DocumentSearchGroup], searchDescription: String) {
        mode = .documents
        window?.title = "Search Results"
        setFileInputsVisible(false)

        // Preserve fold state across the refresh. Capture identity keys before
        // mutating the batch list so groups that survive (same document + same
        // matches signature) keep their collapsed state; groups that vanished are
        // dropped automatically.
        let oldGroups = documentGroups
        let oldFoldedKeys = Set(foldedGroups.compactMap { index -> String? in
            guard oldGroups.indices.contains(index) else { return nil }
            return groupKey(oldGroups[index])
        })
        let oldFoldedBatches = foldedBatches

        let batch = DocumentSearchBatch(description: searchDescription, groups: groups)
        // Refresh in place when this query already exists anywhere in the
        // accumulated list (not just as the last batch), so an A->B->A sequence
        // reuses the existing batch instead of appending a duplicate.
        var removedBatchCount = 0
        if let existingIndex = searchBatches.firstIndex(where: { $0.description == searchDescription }) {
            searchBatches[existingIndex] = batch
        } else {
            searchBatches.append(batch)
            // Keep the list bounded by dropping the oldest queries. Batch fold
            // indices shift left by the number removed (remapped below).
            let overflow = searchBatches.count - Self.maximumBatchCount
            if overflow > 0 {
                searchBatches.removeFirst(overflow)
                removedBatchCount = overflow
            }
        }
        lastSearchDescription = searchDescription
        rebuildBatchLayouts()

        // Preserve group fold state for groups that still exist (keyed by
        // document id + matches signature); clear it for groups that vanished.
        let newGroups = documentGroups
        var newFoldedGroups: Set<Int> = []
        for (index, group) in newGroups.enumerated() where oldFoldedKeys.contains(groupKey(group)) {
            newFoldedGroups.insert(index)
        }
        foldedGroups = newFoldedGroups
        // Keep batch folds that still point at a valid batch. Indices shift when
        // appending a new batch pushed the oldest ones past the cap.
        var newFoldedBatches: Set<Int> = []
        for index in oldFoldedBatches where searchBatches.indices.contains(index - removedBatchCount) {
            newFoldedBatches.insert(index - removedBatchCount)
        }
        foldedBatches = newFoldedBatches

        rebuildDocumentRows()
        updateSummaryStatus()
    }

    func rebuildBatchLayouts() {
        var layouts: [BatchLayout] = []
        var nextGroup = 0
        for batch in searchBatches {
            let range = nextGroup..<(nextGroup + batch.groups.count)
            layouts.append(BatchLayout(description: batch.description, groupRange: range))
            nextGroup = range.upperBound
        }
        batchLayouts = layouts
    }

    func updateSummaryStatus() {
        // Reflect the current navigation state when the cursor is on a result,
        // rather than a stale aggregate. Otherwise report an aggregate that is
        // not misleadingly attributed to a single (last) query, and exclude
        // empty groups (0 matches left) from the file count.
        if currentResultIndex >= 0,
           resultRows.indices.contains(currentResultIndex) {
            statusLabel.stringValue = "Result \(currentResultIndex + 1) of \(resultRows.count)"
            return
        }
        let matchCount = documentResultCount
        let fileCount = documentGroups.filter { !$0.matches.isEmpty }.count
        if matchCount == 0 {
            statusLabel.stringValue = "No matches"
        } else {
            statusLabel.stringValue = "\(matchCount) matches in \(fileCount) files"
        }
    }

    /// Total hits currently listed in document mode. Used by app tests.
    var documentResultCount: Int {
        documentGroups.reduce(0) { $0 + $1.matches.count }
    }

    /// Identity key for a result group, used to preserve fold state across a
    /// refresh. Document id plus a cheap matches signature: count and the first
    /// and last range. The previous key concatenated every match's text, which
    /// rebuilt an O(matches × text) string per group on every refresh; range
    /// endpoints are enough to distinguish a changed result set without it.
    func groupKey(_ group: DocumentSearchGroup) -> String {
        let first = group.matches.first?.range
        let last = group.matches.last?.range
        let signature = "\(group.matches.count)"
            + "|\(first?.location ?? -1):\(first?.length ?? 0)"
            + "|\(last?.location ?? -1):\(last?.length ?? 0)"
        return "\(group.documentID)|\(signature)"
    }

    /// Number of rows F4 / Shift+F4 can visit. Used by app tests.
    var navigableResultCount: Int {
        guard mode == .documents else { return resultRows.count }
        return liveResultRows().count
    }

    /// Currently highlighted table row, or -1. Used by app tests.
    var selectedResultsRow: Int { resultsTable.selectedRow }

    /// Status line text. Used by app tests.
    var statusText: String { statusLabel.stringValue }

    /// Include globs parsed from the file-type filter field. Used by app tests.
    var includeGlobs: [String] { SearchEngine.parseFilterGlobs(filtersField.stringValue) }
    /// Exclude globs parsed from the directory-exclusion field. Used by app tests.
    var excludeGlobs: [String] { SearchEngine.parseFilterGlobs(excludeField.stringValue) }

    /// Test seam: installs the two filter fields without touching AppKit.
    func setFiltersForTesting(include: String, exclude: String) {
        filtersField.stringValue = include
        excludeField.stringValue = exclude
    }

}
