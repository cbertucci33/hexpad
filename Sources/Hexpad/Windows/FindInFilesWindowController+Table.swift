import AppKit
import HexpadKit

extension FindInFilesWindowController: NSTableViewDataSource, NSTableViewDelegate {

    func numberOfRows(in tableView: NSTableView) -> Int {
        switch mode {
        case .files: return results.count
        case .documents: return documentRows.count
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard mode == .documents else { return true }
        guard row >= 0, row < documentRows.count else { return false }
        switch documentRows[row] {
        case .header, .batchHeader: return false
        case .match(let groupIndex, _):
            return documentGroups[groupIndex].isDocumentOpen
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch mode {
        case .files:
            return fileResultView(row: row)
        case .documents:
            return documentResultView(row: row)
        }
    }

    func fileResultView(row: Int) -> NSView? {
        guard row >= 0, row < results.count else { return nil }
        let (url, matches) = results[row]
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle
        label.font = NSFont.systemFont(ofSize: 11)
        let firstOffset = matches.first?.range.location ?? 0
        let summary: String
        if matches.isEmpty {
            summary = "\(replaceCounts[url] ?? 0) replaced"
        } else if let replaced = replaceCounts[url] {
            summary = "\(matches.count) match(es), \(replaced) replaced, first at offset \(firstOffset)"
        } else {
            summary = "\(matches.count) match(es), first at offset \(firstOffset)"
        }
        label.stringValue = "\(url.path)\n\(summary)"
        label.maximumNumberOfLines = 2
        return label
    }

    func documentResultView(row: Int) -> NSView? {
        guard row >= 0, row < documentRows.count else { return nil }
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.font = NSFont.systemFont(ofSize: 11)

        switch documentRows[row] {
        case .batchHeader(let batchIndex):
            label.font = NSFont.boldSystemFont(ofSize: 11)
            label.stringValue = batchHeaderText(for: batchIndex) ?? ""
            label.maximumNumberOfLines = 1
        case .header(let groupIndex):
            let group = documentGroups[groupIndex]
            label.font = NSFont.boldSystemFont(ofSize: 11)
            label.stringValue = headerText(for: groupIndex) ?? ""
            label.toolTip = group.filePath?.path
            label.maximumNumberOfLines = 1
            if !group.isDocumentOpen {
                label.textColor = .disabledControlTextColor
            }
        case .match(let groupIndex, let matchIndex):
            let group = documentGroups[groupIndex]
            let match = group.matches[matchIndex]
            let preview = match.context.isEmpty ? "(blank line)" : match.context
            label.stringValue = "    \(match.line): \(preview)"
            label.toolTip = "Line \(match.line), column \(match.column): \(match.text)"
            label.maximumNumberOfLines = 1
            if !group.isDocumentOpen {
                label.stringValue = "    \(match.line): \(preview)  (document closed)"
                label.toolTip = "This document was closed; the hit can no longer be opened"
                label.textColor = .disabledControlTextColor
            }
        }
        return label
    }
}
