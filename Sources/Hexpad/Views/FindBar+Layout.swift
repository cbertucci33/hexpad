import AppKit

extension FindBar {

    func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        let font = NSFont.systemFont(ofSize: 12)
        let yCenter: CGFloat = 6

        configureSearchFields(font: font, yCenter: yCenter)
        configureModeButtons(font: font, yCenter: yCenter)
        configureOptionButtons(font: font)
        configureActionButtons(font: font, yCenter: yCenter)
        finishSetup()
    }

    private func configureSearchFields(font: NSFont, yCenter: CGFloat) {
        searchField.placeholderString = "Find..."
        searchField.font = font
        searchField.frame = NSRect(x: 8, y: yCenter, width: 180, height: 24)
        searchField.target = self
        searchField.action = #selector(searchTextChanged)
        // While typing, the field editor (firstResponder) consumes Enter/Escape
        // before our keyDown ever runs; the delegate sees them first.
        searchField.delegate = self
        searchField.setAccessibilityLabel("Find")
        addSubview(searchField)

        replaceField.placeholderString = "Replace..."
        replaceField.font = font
        replaceField.frame = NSRect(x: 196, y: yCenter, width: 180, height: 24)
        replaceField.target = self
        replaceField.action = #selector(replaceTextChanged)
        addSubview(replaceField)
    }

    private func configureModeButtons(font: NSFont, yCenter: CGFloat) {
        literalButton.title = "Literal"
        literalButton.bezelStyle = .rounded
        literalButton.font = font
        literalButton.state = .on
        literalButton.target = self
        literalButton.action = #selector(searchModeToggled(_:))
        literalButton.frame = NSRect(x: 384, y: yCenter, width: 60, height: 24)
        addSubview(literalButton)

        extendedButton.title = "Extended"
        extendedButton.bezelStyle = .rounded
        extendedButton.font = font
        extendedButton.state = .off
        extendedButton.toolTip = "Interpret \\n, \\r, \\t, \\0, \\xHH and \\\\ escapes as literal characters"
        extendedButton.target = self
        extendedButton.action = #selector(searchModeToggled(_:))
        extendedButton.frame = NSRect(x: 448, y: yCenter, width: 78, height: 24)
        addSubview(extendedButton)

        regexButton.title = "Regex"
        regexButton.bezelStyle = .rounded
        regexButton.font = font
        regexButton.state = .off
        regexButton.target = self
        regexButton.action = #selector(searchModeToggled(_:))
        regexButton.frame = NSRect(x: 530, y: yCenter, width: 60, height: 24)
        addSubview(regexButton)
    }

    private func configureOptionButtons(font: NSFont) {
        matchCaseButton.title = "Match Case"
        matchCaseButton.bezelStyle = .rounded
        matchCaseButton.font = font
        matchCaseButton.state = .off
        matchCaseButton.target = self
        matchCaseButton.action = #selector(matchCaseToggled)
        addSubview(matchCaseButton)
        restoreMatchCasePreference()

        wholeWordButton.title = "Whole Word"
        wholeWordButton.bezelStyle = .rounded
        wholeWordButton.font = font
        wholeWordButton.state = .off
        wholeWordButton.target = self
        wholeWordButton.action = #selector(wholeWordToggled)
        addSubview(wholeWordButton)

        inSelectionButton.title = "Selection"
        inSelectionButton.toolTip = "Search only inside the current selection"
        inSelectionButton.bezelStyle = .rounded
        inSelectionButton.font = font
        inSelectionButton.state = .off
        inSelectionButton.target = self
        inSelectionButton.action = #selector(inSelectionToggled)
        addSubview(inSelectionButton)

        matchCountLabel.font = font
        matchCountLabel.alignment = .center
        matchCountLabel.setAccessibilityLabel("Match count")
        addSubview(matchCountLabel)

        wrapButton.title = "Wrap"
        wrapButton.bezelStyle = .rounded
        wrapButton.font = font
        wrapButton.state = .on
        wrapButton.target = self
        wrapButton.action = #selector(wrapToggled)
        addSubview(wrapButton)
    }

    private func configureActionButtons(font: NSFont, yCenter: CGFloat) {
        findPrevButton.title = "Prev"
        findPrevButton.bezelStyle = .rounded
        findPrevButton.font = font
        findPrevButton.target = self
        findPrevButton.action = #selector(findPreviousAction)
        findPrevButton.frame = NSRect(x: 596, y: yCenter, width: 60, height: 24)
        findPrevButton.setAccessibilityLabel("Previous match")
        addSubview(findPrevButton)

        findNextButton.title = "Next"
        findNextButton.bezelStyle = .rounded
        findNextButton.font = font
        findNextButton.target = self
        findNextButton.action = #selector(findNextAction)
        findNextButton.frame = NSRect(x: 660, y: yCenter, width: 60, height: 24)
        findNextButton.setAccessibilityLabel("Next match")
        addSubview(findNextButton)

        replaceButton.title = "Replace"
        replaceButton.bezelStyle = .rounded
        replaceButton.font = font
        replaceButton.target = self
        replaceButton.action = #selector(replaceAction)
        replaceButton.frame = NSRect(x: 724, y: yCenter, width: 70, height: 24)
        addSubview(replaceButton)

        replaceAllButton.title = "Replace All"
        replaceAllButton.bezelStyle = .rounded
        replaceAllButton.font = font
        replaceAllButton.target = self
        replaceAllButton.action = #selector(replaceAllAction)
        replaceAllButton.frame = NSRect(x: 800, y: yCenter, width: 80, height: 24)
        addSubview(replaceAllButton)

        closeButton.title = "×"
        closeButton.bezelStyle = .regularSquare
        closeButton.isBordered = false
        closeButton.font = NSFont.systemFont(ofSize: 14)
        closeButton.target = self
        closeButton.action = #selector(closeAction)
        addSubview(closeButton)
    }

    private func finishSetup() {
        // Children are positioned in layout(), never from init-time bounds:
        // the bar is created with an empty frame, so anything computed here
        // would be baked at zero. Every child tracks width so a resize keeps
        // the row usable instead of stranding controls off the right edge.
        for child in subviews {
            child.autoresizingMask.insert(.maxXMargin)
        }
        closeButton.autoresizingMask = [.minXMargin, .maxYMargin]

        // The bar exists from launch but must not paint until asked for.
        // isHidden=false at a zero frame used to leave a phantom bar whose
        // custom isVisible flag disagreed with AppKit state from birth.
        isHidden = true

        loadSearchHistory()
    }

    /// Controls that flow left-to-right in the option rows, in visual order.
    /// Widths match the titles at the 12pt system font; layout() and
    /// preferredHeight() share this list so the bar height can never disagree
    /// with the number of rows actually drawn.
    private var inlineControls: [(NSView, CGFloat)] {
        [(literalButton, 58), (extendedButton, 78), (regexButton, 58),
         (matchCaseButton, 88), (wholeWordButton, 82), (inSelectionButton, 86),
         (wrapButton, 62), (matchCountLabel, 80),
         (findPrevButton, 56), (findNextButton, 56)]
    }

    /// Replace controls hug the right edge when the single-row layout has room.
    /// Find-only mode omits them entirely, so it also needs a narrower window
    /// before the controls pack onto one row.
    private var rightAlignedControls: [(NSView, CGFloat)] {
        isReplaceMode ? [(replaceButton, 70), (replaceAllButton, 80)] : []
    }

    /// Single row needs ~1340pt once modes, flags and replace controls share
    /// it; find-only drops the replacement controls and needs ~1120pt.
    /// Narrower windows get one option row per line.
    private var wideThreshold: CGFloat {
        isReplaceMode ? 1340 : 1120
    }

    /// Hides the replacement row in find-only mode. Frames stay assigned by
    /// layout(), so switching modes never strands a control off the bar.
    func setReplaceControlsHidden(_ hidden: Bool) {
        replaceField.isHidden = hidden
        replaceButton.isHidden = hidden
        replaceAllButton.isHidden = hidden
    }

    /// Height the bar needs at a given width: one row when there is room, then
    /// as many compact rows as the controls require. The match-case and
    /// extended controls pushed the two-row minimum past 900pt.
    func preferredHeight(for width: CGFloat) -> CGFloat {
        if width >= wideThreshold { return 36 }
        return Self.barHeight(rows: 1 + packedOptionRows(for: width).count)
    }

    private static func barHeight(rows: Int) -> CGFloat {
        24 * CGFloat(rows) + 6 * CGFloat(rows - 1) + 12
    }

    /// Greedy row packing with the same 8pt left inset layout() uses.
    private func packedOptionRows(for width: CGFloat) -> [[(NSView, CGFloat)]] {
        var rows: [[(NSView, CGFloat)]] = [[]]
        var originX: CGFloat = 8
        let limit = max(width - 4, 8)
        for control in inlineControls + rightAlignedControls {
            if originX > 8, originX + control.1 > limit {
                rows.append([])
                originX = 8
            }
            rows[rows.count - 1].append(control)
            originX += control.1 + 6
        }
        return rows
    }

    /// Single place that positions the control rows from the real bounds width.
    /// Runs on every bounds change (init frame, toggle, window resize).
    override func layout() {
        super.layout()
        let controlHeight: CGFloat = 24
        let closeWidth: CGFloat = 24
        let rightInset: CGFloat = 4
        let closeX = max(8, bounds.width - rightInset - closeWidth)
        let topInset: CGFloat = 8
        let rowStep = controlHeight + 6
        // Anchor from the top so extra rows grow downward when the window
        // narrows instead of pushing the query fields out of view.
        let topY = bounds.height - topInset - controlHeight

        if bounds.width >= wideThreshold {
            searchField.frame = NSRect(x: 8, y: topY, width: 180, height: controlHeight)
            replaceField.frame = NSRect(x: 196, y: topY, width: 180, height: controlHeight)
            closeButton.frame = NSRect(x: closeX, y: topY, width: closeWidth,
                                       height: controlHeight)

            // Find-only has no replacement field, so the options start where
            // it would have ended instead of leaving a 180pt hole.
            var originX: CGFloat = isReplaceMode ? 384 : 196
            for (control, width) in inlineControls {
                control.frame = NSRect(x: originX, y: topY, width: width,
                                       height: controlHeight)
                originX += width + 6
            }
            // Replace controls hug the close button on the right. They keep a
            // valid (hidden) frame in find-only mode so a later resize cannot
            // leave stale geometry behind.
            let replaceAllX = max(8, closeX - 84)
            let replaceX = max(8, replaceAllX - 74)
            replaceAllButton.frame = NSRect(x: replaceAllX, y: topY, width: 80,
                                            height: controlHeight)
            replaceButton.frame = NSRect(x: replaceX, y: topY, width: 70,
                                         height: controlHeight)
            return
        }

        // Row 1: the query and (in replace mode) replacement fields plus close.
        let fieldWidth = max(120, (closeX - 24) / 2)
        searchField.frame = NSRect(x: 8, y: topY, width: fieldWidth, height: controlHeight)
        replaceField.frame = NSRect(x: 12 + fieldWidth, y: topY, width: fieldWidth,
                                    height: controlHeight)
        closeButton.frame = NSRect(x: closeX, y: topY, width: closeWidth,
                                   height: controlHeight)
        if !isReplaceMode {
            // Give the query the whole first row; the hidden replacement
            // controls collapse to zero so they can never overlap it.
            searchField.frame = NSRect(x: 8, y: topY,
                                       width: max(120, closeX - 16),
                                       height: controlHeight)
            replaceField.frame = .zero
            replaceButton.frame = .zero
            replaceAllButton.frame = .zero
        }

        // Rows 2…n: every other control, wrapping when the width runs out.
        for (rowIndex, row) in packedOptionRows(for: bounds.width).enumerated() {
            let rowY = topY - CGFloat(rowIndex + 1) * rowStep
            var controlX: CGFloat = 8
            for (control, width) in row {
                control.frame = NSRect(x: controlX, y: rowY, width: width,
                                       height: controlHeight)
                controlX += width + 6
            }
        }
    }
}
