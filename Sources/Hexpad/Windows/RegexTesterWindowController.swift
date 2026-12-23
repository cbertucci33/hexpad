import AppKit
import HexpadKit

/// Tools > Regex Tester: a small utility window for trying a regex pattern
/// against a sample and seeing each match with its 1-based line number.
final class RegexTesterWindowController: NSWindowController,
    NSTextFieldDelegate,
    NSTextViewDelegate,
    NSTableViewDataSource,
    NSTableViewDelegate {

    private struct MatchRow {
        let line: Int
        let match: String
    }

    private let patternField = NSTextField()
    private let caseSensitiveCheckbox = NSButton(checkboxWithTitle: "Case sensitive",
                                                  target: nil,
                                                  action: nil)
    private let sampleTextView = NSTextView()
    private let resultsTable = NSTableView()
    private let statusLabel = NSTextField(labelWithString: "Enter a pattern to search.")

    private var rows: [MatchRow] = []
    private var pendingRun: DispatchWorkItem?

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 480),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Regex Tester"
        window.isReleasedWhenClosed = false
        self.init(window: window)
        buildUI()
    }

    override init(window: NSWindow?) {
        if let window {
            super.init(window: window)
        } else {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 480),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
            window.title = "Regex Tester"
            window.isReleasedWhenClosed = false
            super.init(window: window)
            buildUI()
        }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        buildPatternRow(in: content)
        buildSampleSection(in: content)
        buildResultsSection(in: content)

        statusLabel.frame = NSRect(x: 20, y: 16, width: 580, height: 18)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.autoresizingMask = [.width, .maxYMargin]
        content.addSubview(statusLabel)
    }

    private func buildPatternRow(in content: NSView) {
        let patternLabel = NSTextField(labelWithString: "Pattern:")
        patternLabel.frame = NSRect(x: 20, y: 440, width: 60, height: 18)
        patternLabel.autoresizingMask = [.minYMargin, .maxXMargin]
        content.addSubview(patternLabel)

        patternField.frame = NSRect(x: 84, y: 436, width: 360, height: 24)
        patternField.placeholderString = "Regular expression"
        patternField.autoresizingMask = [.width, .minYMargin]
        patternField.delegate = self
        content.addSubview(patternField)

        caseSensitiveCheckbox.frame = NSRect(x: 456, y: 438, width: 140, height: 20)
        caseSensitiveCheckbox.autoresizingMask = [.minXMargin, .minYMargin]
        caseSensitiveCheckbox.target = self
        caseSensitiveCheckbox.action = #selector(optionsChanged(_:))
        content.addSubview(caseSensitiveCheckbox)
    }

    private func buildSampleSection(in content: NSView) {
        let sampleLabel = NSTextField(labelWithString: "Sample text:")
        sampleLabel.frame = NSRect(x: 20, y: 408, width: 200, height: 18)
        sampleLabel.autoresizingMask = [.minYMargin, .maxXMargin]
        content.addSubview(sampleLabel)

        let sampleScroll = NSScrollView(frame: NSRect(x: 20, y: 270, width: 580, height: 134))
        sampleScroll.hasVerticalScroller = true
        sampleScroll.hasHorizontalScroller = false
        sampleScroll.borderType = .bezelBorder
        sampleScroll.autoresizingMask = [.width, .minYMargin, .height]

        sampleTextView.isEditable = true
        sampleTextView.isSelectable = true
        sampleTextView.isRichText = false
        sampleTextView.isAutomaticQuoteSubstitutionEnabled = false
        sampleTextView.isAutomaticDashSubstitutionEnabled = false
        sampleTextView.isAutomaticTextReplacementEnabled = false
        sampleTextView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        sampleTextView.delegate = self
        sampleTextView.frame = NSRect(x: 0, y: 0, width: 580, height: 134)
        sampleTextView.minSize = NSSize(width: 0, height: 134)
        sampleTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                        height: CGFloat.greatestFiniteMagnitude)
        sampleTextView.isVerticallyResizable = true
        sampleTextView.isHorizontallyResizable = false
        sampleTextView.textContainerInset = NSSize(width: 4, height: 4)
        sampleTextView.autoresizingMask = [.width]
        sampleTextView.textContainer?.containerSize = NSSize(width: 560,
                                                             height: CGFloat.greatestFiniteMagnitude)
        sampleTextView.textContainer?.widthTracksTextView = true
        sampleScroll.documentView = sampleTextView
        content.addSubview(sampleScroll)
    }

    private func buildResultsSection(in content: NSView) {
        let resultsLabel = NSTextField(labelWithString: "Matches:")
        resultsLabel.frame = NSRect(x: 20, y: 244, width: 200, height: 18)
        resultsLabel.autoresizingMask = [.maxXMargin, .maxYMargin]
        content.addSubview(resultsLabel)

        let tableScroll = NSScrollView(frame: NSRect(x: 20, y: 44, width: 580, height: 196))
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder
        tableScroll.autoresizingMask = [.width, .height]

        let lineColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("line"))
        lineColumn.title = "Line"
        lineColumn.width = 70
        lineColumn.minWidth = 50
        lineColumn.maxWidth = 120

        let matchColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("match"))
        matchColumn.title = "Match"
        matchColumn.width = 480
        matchColumn.minWidth = 120

        resultsTable.addTableColumn(lineColumn)
        resultsTable.addTableColumn(matchColumn)
        resultsTable.headerView = NSTableHeaderView()
        resultsTable.delegate = self
        resultsTable.dataSource = self
        resultsTable.usesAlternatingRowBackgroundColors = true
        resultsTable.allowsMultipleSelection = false
        resultsTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableScroll.documentView = resultsTable
        content.addSubview(tableScroll)
    }

    // MARK: - Actions

    @objc private func optionsChanged(_ sender: Any?) {
        scheduleRun()
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        scheduleRun()
    }

    // MARK: - NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextView) === sampleTextView else { return }
        scheduleRun()
    }

    // MARK: - Run

    private func scheduleRun() {
        pendingRun?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.runSearch()
        }
        pendingRun = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func runSearch() {
        let pattern = patternField.stringValue
        let sample = sampleTextView.string
        let caseSensitive = caseSensitiveCheckbox.state == .on

        var options: SearchOptions = [.regex]
        if caseSensitive {
            options.insert(.caseSensitive)
        }

        do {
            _ = try SearchEngine.compileRegex(pattern: pattern, options: options)
        } catch let error as RegexCompileError {
            showError(error.message)
            return
        } catch {
            showError(error.localizedDescription)
            return
        }

        if sample.utf8.count > 262_144 {
            statusLabel.stringValue = "Sample too large"
            clearResults()
            return
        }

        let matches = SearchEngine.search(sample,
                                          pattern: pattern,
                                          options: options,
                                          limit: 5000)
        let index = LineIndex(sample)
        rows = matches.map { match in
            MatchRow(line: index.line(of: match.range.location), match: match.text)
        }
        resultsTable.reloadData()

        if rows.isEmpty {
            statusLabel.stringValue = "No matches"
        } else {
            statusLabel.stringValue = "\(rows.count) matches"
        }
    }

    private func showError(_ message: String) {
        statusLabel.stringValue = message
        clearResults()
    }

    private func clearResults() {
        rows.removeAll()
        resultsTable.reloadData()
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        guard row >= 0, row < rows.count else { return nil }
        let identifier = tableColumn?.identifier ?? NSUserInterfaceItemIdentifier("match")
        let cellIdentifier = NSUserInterfaceItemIdentifier("RegexTesterCell.\(identifier.rawValue)")

        let cell: NSTextField
        if let reused = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? NSTextField {
            cell = reused
        } else {
            let field = NSTextField(labelWithString: "")
            field.identifier = cellIdentifier
            field.lineBreakMode = .byTruncatingTail
            cell = field
        }

        let matchRow = rows[row]
        if identifier.rawValue == "line" {
            cell.stringValue = "\(matchRow.line)"
            cell.alignment = .right
        } else {
            cell.stringValue = matchRow.match
            cell.alignment = .left
        }
        return cell
    }
}
