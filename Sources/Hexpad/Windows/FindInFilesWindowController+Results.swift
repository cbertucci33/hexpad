import AppKit
import HexpadKit

extension FindInFilesWindowController {
    // MARK: - Group folding

    /// Builds the visible row list from `searchBatches` and the fold sets.
    /// Rebuilding (rather than filtering at read time) keeps navigation, the
    /// table view and openRow on one shared row model.
    func rebuildDocumentRows() {
        documentRows = []
        let showsBatchHeaders = searchBatches.count > 1
        for (batchIndex, batch) in searchBatches.enumerated() {
            if showsBatchHeaders {
                documentRows.append(.batchHeader(batch: batchIndex))
            }
            guard !foldedBatches.contains(batchIndex) else { continue }
            guard batchLayouts.indices.contains(batchIndex) else { continue }
            for groupIndex in batchLayouts[batchIndex].groupRange {
                documentRows.append(.header(group: groupIndex))
                guard !foldedGroups.contains(groupIndex) else { continue }
                for matchIndex in documentGroups[groupIndex].matches.indices {
                    documentRows.append(.match(group: groupIndex, index: matchIndex))
                }
            }
        }
        rebuildResultRows()
        resultsTable.reloadData()
    }

    /// Collapses/expands one document group. Files mode has no groups, so the
    /// call is a no-op there.
    func toggleGroupFold(at groupIndex: Int) {
        guard mode == .documents,
              documentGroups.indices.contains(groupIndex) else { return }
        if foldedGroups.contains(groupIndex) {
            foldedGroups.remove(groupIndex)
        } else {
            foldedGroups.insert(groupIndex)
        }
        rebuildDocumentRows()
    }

    /// Whether the group's match rows are currently hidden. Used by app tests.
    func isGroupFolded(_ groupIndex: Int) -> Bool {
        foldedGroups.contains(groupIndex)
    }

    /// Collapses/expands one accumulated search batch. Folding a batch hides
    /// its file headers and all of its hits from the table and F4 navigation.
    func toggleBatchFold(at batchIndex: Int) {
        guard mode == .documents, searchBatches.indices.contains(batchIndex) else { return }
        if foldedBatches.contains(batchIndex) {
            foldedBatches.remove(batchIndex)
        } else {
            foldedBatches.insert(batchIndex)
        }
        rebuildDocumentRows()
    }

    func isBatchFolded(_ batchIndex: Int) -> Bool { foldedBatches.contains(batchIndex) }

    /// Header text for one group. Folded groups report "N matches"; expanded
    /// groups keep the pre-existing "N match(es)" summary. Used by the table
    /// and by app tests.
    func headerText(for groupIndex: Int) -> String? {
        guard documentGroups.indices.contains(groupIndex) else { return nil }
        let group = documentGroups[groupIndex]
        let marker = foldedGroups.contains(groupIndex) ? "▸" : "▾"
        if !group.isDocumentOpen {
            return "\(marker) \(group.title)  —  \(group.matches.count) matches (document closed)"
        }
        if foldedGroups.contains(groupIndex) {
            return "▸ \(group.title)  —  \(group.matches.count) matches"
        }
        return "▾ \(group.title)  —  \(group.matches.count) match(es)"
    }

    /// Header text for an accumulated search batch, including its hit count.
    func batchHeaderText(for batchIndex: Int) -> String? {
        guard searchBatches.indices.contains(batchIndex),
              batchLayouts.indices.contains(batchIndex) else { return nil }
        let description = searchBatches[batchIndex].description
        let range = batchLayouts[batchIndex].groupRange
        let count = documentGroups[range].reduce(0) { $0 + $1.matches.count }
        let fileCount = documentGroups[range].filter { !$0.matches.isEmpty }.count
        let marker = foldedBatches.contains(batchIndex) ? "▸" : "▾"
        return "\(marker) Search \(description)  —  \(count) matches in \(fileCount) files"
    }

    /// Single-click handler. Only headers act; a match row's click is left to
    /// the normal selection machinery. The second click of a double-click
    /// arrives as `openSelected` (doubleAction), not here.
    @objc func handleResultsRowClick() {
        guard mode == .documents else { return }
        let row = resultsTable.clickedRow
        guard documentRows.indices.contains(row) else { return }
        switch documentRows[row] {
        case .header(let groupIndex):
            toggleGroupFold(at: groupIndex)
        case .batchHeader(let batchIndex):
            toggleBatchFold(at: batchIndex)
        case .match:
            break
        }
    }

    // MARK: - Delete pruning and context menu

    /// Removes the selected hit (Delete key or the context menu's Remove Hit).
    /// Header rows are not selectable, so the common case is always a hit.
    func deleteSelectedResult() {
        let row = resultsTable.selectedRow
        guard row >= 0 else { return }
        switch mode {
        case .files:
            guard results.indices.contains(row) else { return }
            results.remove(at: row)
            rebuildResultRows()
            resultsTable.reloadData()
        case .documents:
            guard documentRows.indices.contains(row),
                  case .match(let groupIndex, let matchIndex) = documentRows[row] else { return }
            removeHit(group: groupIndex, match: matchIndex)
        }
    }

    /// Removes one match from its group, keeping an (empty) file header so
    /// group indices — and therefore fold state and navigation — stay stable.
    func removeHit(group groupIndex: Int, match matchIndex: Int) {
        guard documentGroups.indices.contains(groupIndex) else { return }
        guard documentGroups[groupIndex].matches.indices.contains(matchIndex) else { return }
        guard let batchIndex = batchLayouts.firstIndex(where: {
            $0.groupRange.contains(groupIndex)
        }) else { return }
        let localIndex = groupIndex - batchLayouts[batchIndex].groupRange.lowerBound
        var groups = searchBatches[batchIndex].groups
        guard groups.indices.contains(localIndex) else { return }
        let old = groups[localIndex]
        // A closed document has no live model to build the trimmed group from;
        // its rows are already non-selectable, so leave the group untouched.
        guard let document = old.document else { return }
        let trimmed = DocumentSearchGroup(
            document: document,
            matches: old.matches.enumerated()
                .filter { $0.offset != matchIndex }
                .map { $0.element })
        groups[localIndex] = trimmed
        searchBatches[batchIndex] = DocumentSearchBatch(
            description: searchBatches[batchIndex].description, groups: groups)
        rebuildDocumentRows()
        updateSummaryStatus()
    }

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu(title: "Search Result")
        menu.addItem(NSMenuItem(title: "Copy Path",
                                action: #selector(copySelectedPath(_:)),
                                keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Copy Line",
                                action: #selector(copySelectedLine(_:)),
                                keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Remove Hit",
                                action: #selector(removeSelectedHit(_:)),
                                keyEquivalent: ""))
        for item in menu.items { item.target = self }
        return menu
    }

    /// Titles of the result-row context menu items. Used by app tests.
    var contextMenuTitles: [String] { resultsTable.menu?.items.map(\.title) ?? [] }

    /// Path the Copy Path menu item would place on the pasteboard for `row`.
    func copyablePath(forRow row: Int) -> String? {
        switch mode {
        case .files:
            guard results.indices.contains(row) else { return nil }
            return results[row].0.path
        case .documents:
            guard documentRows.indices.contains(row),
                  case .match(let groupIndex, _) = documentRows[row] else { return nil }
            return documentGroups[groupIndex].filePath?.path
        }
    }

    /// Line the Copy Line menu item would place on the pasteboard for `row`.
    func copyableLine(forRow row: Int) -> String? {
        switch mode {
        case .files:
            guard results.indices.contains(row) else { return nil }
            let (_, matches) = results[row]
            return matches.first?.text ?? ""
        case .documents:
            guard documentRows.indices.contains(row),
                  case .match(let groupIndex, let matchIndex) = documentRows[row] else { return nil }
            let match = documentGroups[groupIndex].matches[matchIndex]
            return "\(match.line): \(match.context)"
        }
    }

    @objc func copySelectedPath(_ sender: Any?) {
        let row = resultsTable.clickedRow >= 0 ? resultsTable.clickedRow : resultsTable.selectedRow
        guard let path = copyablePath(forRow: row) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    @objc func copySelectedLine(_ sender: Any?) {
        let row = resultsTable.clickedRow >= 0 ? resultsTable.clickedRow : resultsTable.selectedRow
        guard let line = copyableLine(forRow: row) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(line, forType: .string)
    }

    @objc func removeSelectedHit(_ sender: Any?) { deleteSelectedResult() }

}
