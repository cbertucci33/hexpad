import AppKit
import HexpadKit

/// Side-by-side text compare window backed by ``TextDiff``.
final class CompareWindowController: NSWindowController {

    private let leftScrollView = NSScrollView()
    private let rightScrollView = NSScrollView()
    private let leftTextView = NSTextView()
    private let rightTextView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let previousButton = NSButton(title: "Previous", target: nil, action: nil)
    private let nextButton = NSButton(title: "Next", target: nil, action: nil)

    private var changedRows: [DiffDisplayRow] = []
    private var currentChangeIndex = -1
    private var isSyncingScroll = false
    private var scrollObserver: NSObjectProtocol?

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "Compare"
        window.minSize = NSSize(width: 700, height: 420)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
        installScrollSync()
    }

    deinit {
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
    }

    /// Compares two texts and displays the result in the left (old) and right (new) panes.
    func compare(old: String, new: String) {
        let model = TextDiff.diff(old: old, new: new)
        leftTextView.string = old
        rightTextView.string = new
        changedRows = model.rows.filter { $0.kind != .equal }
        currentChangeIndex = -1

        if model.isTruncated {
            statusLabel.stringValue = "Diff truncated (input too large)"
        } else if changedRows.isEmpty {
            statusLabel.stringValue = "No differences"
        } else {
            statusLabel.stringValue = "\(changedRows.count) change\(changedRows.count == 1 ? "" : "s")"
        }
    }

    /// Closes the compare window.
    func closePanel() {
        window?.close()
    }

    // MARK: - Navigation

    @objc private func goToNextChange(_ sender: Any?) {
        navigateChange(forward: true)
    }

    @objc private func goToPreviousChange(_ sender: Any?) {
        navigateChange(forward: false)
    }

    private func navigateChange(forward: Bool) {
        guard !changedRows.isEmpty else { return }
        if forward {
            currentChangeIndex = (currentChangeIndex + 1) % changedRows.count
        } else if currentChangeIndex <= 0 {
            currentChangeIndex = changedRows.count - 1
        } else {
            currentChangeIndex -= 1
        }
        let row = changedRows[currentChangeIndex]
        scroll(to: row)
    }

    private func scroll(to row: DiffDisplayRow) {
        let leftIndex = LineIndex(leftTextView.string)
        let rightIndex = LineIndex(rightTextView.string)
        let leftLength = (leftTextView.string as NSString).length
        let rightLength = (rightTextView.string as NSString).length
        isSyncingScroll = true
        defer { isSyncingScroll = false }
        if let oldLine = row.oldLine {
            let range = lineRange(line: oldLine, in: leftIndex, textLength: leftLength)
            leftTextView.scrollRangeToVisible(range)
        }
        if let newLine = row.newLine {
            let range = lineRange(line: newLine, in: rightIndex, textLength: rightLength)
            rightTextView.scrollRangeToVisible(range)
        }
    }

    private func lineRange(line: Int, in index: LineIndex, textLength: Int) -> NSRange {
        let start = index.firstCharIndex(of: line)
        let end: Int
        if line < index.count {
            end = index.firstCharIndex(of: line + 1)
        } else {
            end = textLength
        }
        return NSRange(location: start, length: max(0, end - start))
    }

    // MARK: - Scroll sync

    private func installScrollSync() {
        leftScrollView.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: leftScrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            self?.leftScrollViewDidScroll()
        }
    }

    private func leftScrollViewDidScroll() {
        guard !isSyncingScroll else { return }
        isSyncingScroll = true
        defer { isSyncingScroll = false }
        syncScroll(from: leftScrollView, to: rightScrollView)
    }

    private func syncScroll(from source: NSScrollView, to target: NSScrollView) {
        let sourceDocumentHeight = source.documentView?.bounds.height ?? 0
        let sourceClipHeight = source.contentView.bounds.height
        let targetDocumentHeight = target.documentView?.bounds.height ?? 0
        let targetClipHeight = target.contentView.bounds.height
        let sourceMax = max(1, sourceDocumentHeight - sourceClipHeight)
        let targetMax = max(0, targetDocumentHeight - targetClipHeight)
        let proportion = min(max(0, source.contentView.bounds.origin.y / sourceMax), 1)
        let targetY = proportion * targetMax
        let targetPoint = NSPoint(x: target.contentView.bounds.origin.x, y: targetY)
        target.contentView.scroll(to: targetPoint)
        target.reflectScrolledClipView(target.contentView)
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let contentView = window.contentView else { return }

        configureTextView(leftTextView)
        configureTextView(rightTextView)
        configureScrollView(leftScrollView, documentView: leftTextView)
        configureScrollView(rightScrollView, documentView: rightTextView)

        let splitView = NSSplitView()
        splitView.translatesAutoresizingMaskIntoConstraints = false
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.addArrangedSubview(leftScrollView)
        splitView.addArrangedSubview(rightScrollView)

        configureBottomBar()

        let bottomBar = makeBottomBar()
        contentView.addSubview(splitView)
        contentView.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: contentView.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 36)
        ])

        DispatchQueue.main.async {
            splitView.setPosition(splitView.bounds.width / 2, ofDividerAt: 0)
        }
    }

    private func configureBottomBar() {
        previousButton.target = self
        previousButton.action = #selector(goToPreviousChange(_:))
        previousButton.bezelStyle = .rounded
        previousButton.controlSize = .small

        nextButton.target = self
        nextButton.action = #selector(goToNextChange(_:))
        nextButton.bezelStyle = .rounded
        nextButton.controlSize = .small

        statusLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.stringValue = ""
    }

    private func makeBottomBar() -> NSView {
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [previousButton, nextButton, statusLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.setContentHuggingPriority(.defaultLow, for: .horizontal)

        bar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: bar.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ])
        return bar
    }

    private func configureScrollView(_ scrollView: NSScrollView, documentView: NSView) {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = documentView
    }

    private func configureTextView(_ textView: NSTextView) {
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                                       height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
    }
}
