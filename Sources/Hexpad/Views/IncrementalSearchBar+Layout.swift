import AppKit

extension IncrementalSearchBar {

    func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor

        searchField.placeholderString = "Incremental search"
        searchField.font = NSFont.systemFont(ofSize: 12)
        searchField.delegate = self
        addSubview(searchField)

        matchCaseButton = NSButton(checkboxWithTitle: "Match case",
                                  target: self,
                                  action: #selector(matchCaseToggled))
        matchCaseButton.font = NSFont.systemFont(ofSize: 11)
        matchCaseButton.state = .off
        addSubview(matchCaseButton)

        highlightAllButton = NSButton(checkboxWithTitle: "Highlight all",
                                     target: self,
                                     action: #selector(highlightAllToggled))
        highlightAllButton.font = NSFont.systemFont(ofSize: 11)
        highlightAllButton.state = .on
        addSubview(highlightAllButton)

        countButton = NSButton(checkboxWithTitle: "Count",
                              target: self,
                              action: #selector(countToggled))
        countButton.font = NSFont.systemFont(ofSize: 11)
        countButton.state = .on
        addSubview(countButton)

        matchCountLabel = NSTextField(labelWithString: "")
        matchCountLabel.font = NSFont.systemFont(ofSize: 11)
        matchCountLabel.alignment = .center
        addSubview(matchCountLabel)

        wrapLabel = NSTextField(labelWithString: "")
        wrapLabel.font = NSFont.systemFont(ofSize: 11)
        wrapLabel.textColor = .secondaryLabelColor
        addSubview(wrapLabel)

        configure(previousButton, symbol: "chevron.up", action: #selector(findPreviousAction))
        previousButton.toolTip = "Previous match (Shift+Return)"
        configure(nextButton, symbol: "chevron.down", action: #selector(findNextAction))
        nextButton.toolTip = "Next match (Return)"
        configure(closeButton, symbol: "xmark", action: #selector(closeAction))
        closeButton.toolTip = "Close incremental search (Escape)"

        isHidden = true
    }

    private func configure(_ button: NSButton, symbol: String, action: Selector) {
        button.bezelStyle = .inline
        button.isBordered = false
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            button.image = image
            button.imagePosition = .imageOnly
        }
        button.target = self
        button.action = action
        addSubview(button)
    }

    override func layout() {
        super.layout()
        let inset: CGFloat = 5
        let buttonSize: CGFloat = 22
        let gap: CGFloat = 4
        let buttonsWidth = buttonSize * 3 + gap * 2
        let height = max(18, bounds.height - 8)
        let cbWidths: [CGFloat] = [74, 86, 56]
        let cbTotal = cbWidths.reduce(0, +) + gap * CGFloat(cbWidths.count - 1)
        let counterWidth: CGFloat = 40
        let wrapWidth: CGFloat = 120
        let reserved = inset + cbTotal + gap + counterWidth + gap + wrapWidth + gap + buttonsWidth + inset + 4
        let fieldWidth = max(60, bounds.width - reserved)
        var originX = inset
        searchField.frame = NSRect(x: originX, y: (bounds.height - height) / 2,
                                   width: fieldWidth, height: height)
        originX += fieldWidth + gap
        for (checkbox, width) in zip([matchCaseButton, highlightAllButton, countButton],
                                     cbWidths) {
            checkbox?.frame = NSRect(x: originX, y: (bounds.height - height) / 2,
                                     width: width, height: height)
            originX += width + gap
        }
        matchCountLabel?.frame = NSRect(x: originX, y: (bounds.height - height) / 2,
                                        width: counterWidth, height: height)
        originX += counterWidth + gap
        wrapLabel?.frame = NSRect(x: originX, y: (bounds.height - height) / 2,
                                  width: wrapWidth, height: height)
        originX += wrapWidth + gap
        var buttonX = bounds.width - inset - buttonsWidth
        for button in [previousButton, nextButton, closeButton] {
            button.frame = NSRect(x: buttonX, y: (bounds.height - buttonSize) / 2,
                                  width: buttonSize, height: buttonSize)
            buttonX += buttonSize + gap
        }
    }
}
