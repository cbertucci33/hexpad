import AppKit
import HexpadKit

extension PreferencesWindowController {
    func makeFontPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Editor Font"))

        fontFamilyPopup.addItems(withTitles: Self.monospacedFamilies())
        fontFamilyPopup.target = self
        fontFamilyPopup.action = #selector(fontFamilyChanged)
        fontFamilyPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        pane.addArrangedSubview(row("Family:", fontFamilyPopup))

        fontSizeField.alignment = .right
        fontSizeField.target = self
        fontSizeField.action = #selector(fontSizeChanged)
        let sizeFormatter = NumberFormatter()
        sizeFormatter.allowsFloats = false
        sizeFormatter.minimum = NSNumber(value: Double(Preferences.fontSizeRange.lowerBound))
        sizeFormatter.maximum = NSNumber(value: Double(Preferences.fontSizeRange.upperBound))
        fontSizeField.formatter = sizeFormatter
        fontSizeField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        fontSizeStepper.minValue = Double(Preferences.fontSizeRange.lowerBound)
        fontSizeStepper.maxValue = Double(Preferences.fontSizeRange.upperBound)
        fontSizeStepper.increment = 1
        fontSizeStepper.target = self
        fontSizeStepper.action = #selector(fontSizeChanged)

        let sizeRow = NSStackView(views: [fontSizeField, fontSizeStepper])
        sizeRow.orientation = .horizontal
        sizeRow.spacing = 4
        pane.addArrangedSubview(row("Size:", sizeRow))

        fontPreview.maximumNumberOfLines = 1
        fontPreview.lineBreakMode = .byTruncatingTail
        fontPreview.textColor = .labelColor
        pane.addArrangedSubview(fontPreview)

        pane.addArrangedSubview(hintLabel("Family and size apply to the active editor immediately. "
            + "Files opened later inherit the same font."))
        return pane
    }

    func makeEditorPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Editor Behavior"))
        configureEditorCheckboxes(in: pane)
        configureEditorPairs(in: pane)
        configureWordCompletion(in: pane)
        configureCurrentLine(in: pane)
        configureCaret(in: pane)
        configureTabs(in: pane)
        configureTabBar(in: pane)
        configureNewDocument(in: pane)
        pane.addArrangedSubview(hintLabel("Word wrap applies to the active editor immediately and "
            + "becomes the default for new documents. Each open document keeps its own setting. "
            + "The document map and the Show Symbol options are global, off by default, and apply "
            + "to every tab. New documents are seeded with the encoding and line endings chosen "
            + "above. "
            + "Auto-indent, auto-close, tab width, and the spaces/tabs choice apply to the active "
            + "editor immediately: auto-indent and auto-close affect typing, and tab width and "
            + "the spaces/tabs choice affect indentation."))
        return pane
    }

    func configureEditorCheckboxes(in pane: NSStackView) {
        for checkbox in [wordWrapCheckbox, autoIndentCheckbox, autoCloseCheckbox,
                         whitespaceCheckbox, eolCheckbox, indentGuideCheckbox,
                         minimapCheckbox, smartHighlightCheckbox, matchTagCheckbox,
                         wordCompletionCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(editorCheckboxChanged)
            pane.addArrangedSubview(checkbox)
        }
        autoCloseTagsCheckbox.target = self
        autoCloseTagsCheckbox.action = #selector(editorCheckboxChanged)
        pane.addArrangedSubview(autoCloseTagsCheckbox)
    }

    func configureEditorPairs(in pane: NSStackView) {
        for (index, field) in [customAutoClosePair1Field, customAutoClosePair2Field,
                               customAutoClosePair3Field].enumerated() {
            field.widthAnchor.constraint(equalToConstant: 52).isActive = true
            field.placeholderString = "«»"
            field.target = self
            field.action = #selector(customAutoClosePairChanged)
            pane.addArrangedSubview(row("Custom pair \(index + 1):", field))
        }
        pane.addArrangedSubview(hintLabel("Custom pairs: two characters, e.g. «» (leave empty to "
            + "disable). The first character opens and the second closes."))
    }

    func configureNumberField(
        _ field: NSTextField,
        stepper: NSStepper,
        range: ClosedRange<Int>,
        action: Selector
    ) {
        field.alignment = .right
        field.target = self
        field.action = action
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = NSNumber(value: range.lowerBound)
        formatter.maximum = NSNumber(value: range.upperBound)
        field.formatter = formatter
        field.widthAnchor.constraint(equalToConstant: 52).isActive = true
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        stepper.increment = 1
        stepper.target = self
        stepper.action = action
    }

    func configureWordCompletion(in pane: NSStackView) {
        configureNumberField(
            wordCompletionMinLengthField,
            stepper: wordCompletionMinLengthStepper,
            range: Preferences.wordCompletionMinLengthRange,
            action: #selector(wordCompletionMinLengthChanged)
        )
        let rowView = NSStackView(views: [wordCompletionMinLengthField, wordCompletionMinLengthStepper])
        rowView.orientation = .horizontal
        rowView.spacing = 4
        pane.addArrangedSubview(row("Min. prefix:", rowView))
    }

    func configureCurrentLine(in pane: NSStackView) {
        currentLineIndicatorPopup.addItems(withTitles: CurrentLineIndicator.allCases.map(\.rawValue))
        currentLineIndicatorPopup.target = self
        currentLineIndicatorPopup.action = #selector(currentLineIndicatorChanged)
        pane.addArrangedSubview(row("Current line indicator:", currentLineIndicatorPopup))
        configureNumberField(
            currentLineFrameWidthField,
            stepper: currentLineFrameWidthStepper,
            range: Preferences.currentLineFrameWidthRange,
            action: #selector(currentLineFrameWidthChanged)
        )
        let frameWidthRow = NSStackView(views: [currentLineFrameWidthField, currentLineFrameWidthStepper])
        frameWidthRow.orientation = .horizontal
        frameWidthRow.spacing = 4
        pane.addArrangedSubview(row("Frame width:", frameWidthRow))
    }

    func configureCaret(in pane: NSStackView) {
        caretStylePopup.addItems(withTitles: CaretStyle.allCases.map(\.rawValue))
        caretStylePopup.target = self
        caretStylePopup.action = #selector(caretStyleChanged)
        pane.addArrangedSubview(row("Caret style:", caretStylePopup))
        configureNumberField(
            caretWidthField,
            stepper: caretWidthStepper,
            range: Preferences.caretWidthRange,
            action: #selector(caretWidthChanged)
        )
        let caretWidthRow = NSStackView(views: [caretWidthField, caretWidthStepper])
        caretWidthRow.orientation = .horizontal
        caretWidthRow.spacing = 4
        pane.addArrangedSubview(row("Caret width:", caretWidthRow))
    }

    func configureTabs(in pane: NSStackView) {
        configureNumberField(tabSizeField, stepper: tabSizeStepper, range: Preferences.tabSizeRange,
                             action: #selector(tabSizeChanged))
        let tabRow = NSStackView(views: [tabSizeField, tabSizeStepper])
        tabRow.orientation = .horizontal
        tabRow.spacing = 4
        pane.addArrangedSubview(row("Tab width:", tabRow))
        useTabsPopup.addItems(withTitles: ["Spaces", "Tabs"])
        useTabsPopup.target = self
        useTabsPopup.action = #selector(useTabsChanged)
        pane.addArrangedSubview(row("Indent with:", useTabsPopup))
    }

    func configureTabBar(in pane: NSStackView) {
        pane.addArrangedSubview(sectionLabel("Tab Bar"))
        for checkbox in [showTabBarCheckbox, lockTabBarCheckbox,
                         doubleClickTabClosesCheckbox, mruTabSwitchingCheckbox,
                         closeButtonVisibilityCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(tabBarCheckboxChanged)
            pane.addArrangedSubview(checkbox)
        }
        configureNumberField(
            maxTabLabelLengthField,
            stepper: maxTabLabelLengthStepper,
            range: Preferences.maxTabLabelLengthRange,
            action: #selector(maxTabLabelLengthChanged)
        )
        let labelLengthRow = NSStackView(views: [maxTabLabelLengthField, maxTabLabelLengthStepper])
        labelLengthRow.orientation = .horizontal
        labelLengthRow.spacing = 4
        pane.addArrangedSubview(row("Max label:", labelLengthRow))
        pane.addArrangedSubview(hintLabel("0 means no limit; longer names end with an ellipsis."))
    }

    func configureNewDocument(in pane: NSStackView) {
        pane.addArrangedSubview(sectionLabel("New Document"))
        defaultEncodingPopup.addItems(withTitles: MainWindowController.encodingOptions.map(\.title))
        defaultEncodingPopup.target = self
        defaultEncodingPopup.action = #selector(defaultEncodingChanged)
        pane.addArrangedSubview(row("Encoding:", defaultEncodingPopup))
        defaultEOLPopup.addItems(withTitles: ["LF", "CRLF", "CR"])
        defaultEOLPopup.target = self
        defaultEOLPopup.action = #selector(defaultEOLChanged)
        pane.addArrangedSubview(row("Line endings:", defaultEOLPopup))
    }

    func makeAppearancePane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Syntax Theme"))

        themePopup.addItems(withTitles: Self.themeTitles())
        themePopup.target = self
        themePopup.action = #selector(themeChanged)
        themePopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        pane.addArrangedSubview(row("Theme:", themePopup))

        pane.addArrangedSubview(hintLabel("System follows the macOS light or dark appearance and "
            + "repaints when it changes. An explicit theme overrides the appearance. The choice "
            + "repaints the active editor immediately and is reused for every tab, including "
            + "after a relaunch."))
        return pane
    }

    func makeAdvancedPane() -> NSView {
        let pane = makePane()
        configureSessionSection(in: pane)
        configureBackupSection(in: pane)
        configureDateFormatSection(in: pane)
        configureAdvancedFooter(in: pane)
        return pane
    }

    func configureSessionSection(in pane: NSStackView) {
        pane.addArrangedSubview(sectionLabel("Session & Recents"))
        sessionSnapshotCheckbox.target = self
        sessionSnapshotCheckbox.action = #selector(advancedCheckboxChanged)
        pane.addArrangedSubview(sessionSnapshotCheckbox)
        pane.addArrangedSubview(hintLabel("When off, quitting does not write the tab session; the "
            + "next launch starts with a single empty tab."))
        configureNumberField(
            recentFilesMaxField,
            stepper: recentFilesMaxStepper,
            range: Preferences.recentFilesMaxRange,
            action: #selector(recentFilesMaxChanged)
        )
        let recentRow = NSStackView(views: [recentFilesMaxField, recentFilesMaxStepper])
        recentRow.orientation = .horizontal
        recentRow.spacing = 4
        pane.addArrangedSubview(row("Recent files:", recentRow))
        pane.addArrangedSubview(hintLabel("Maximum entries in File > Open Recent; 0 disables the "
            + "list. New entries trim it immediately."))
    }

    func configureBackupSection(in pane: NSStackView) {
        pane.addArrangedSubview(sectionLabel("Backups"))
        backupOnSaveCheckbox.target = self
        backupOnSaveCheckbox.action = #selector(backupCheckboxChanged)
        pane.addArrangedSubview(backupOnSaveCheckbox)
        periodicBackupCheckbox.target = self
        periodicBackupCheckbox.action = #selector(backupCheckboxChanged)
        pane.addArrangedSubview(periodicBackupCheckbox)
        configureNumberField(
            periodicBackupIntervalField,
            stepper: periodicBackupIntervalStepper,
            range: Preferences.periodicBackupIntervalRange,
            action: #selector(periodicBackupIntervalChanged)
        )
        let backupIntervalRow = NSStackView(views: [periodicBackupIntervalField, periodicBackupIntervalStepper])
        backupIntervalRow.orientation = .horizontal
        backupIntervalRow.spacing = 4
        pane.addArrangedSubview(row("Interval (minutes):", backupIntervalRow))
    }

    func configureDateFormatSection(in pane: NSStackView) {
        pane.addArrangedSubview(sectionLabel("Date & Time"))
        dateFormatField.target = self
        dateFormatField.action = #selector(dateFormatChanged)
        dateFormatField.placeholderString = DateTimeInsert.defaultCustomPattern
        dateFormatField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        dateFormatField.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
        pane.addArrangedSubview(row("Custom format:", dateFormatField))
        pane.addArrangedSubview(hintLabel("Used by Edit > Insert > Date Time (customized). Unicode "
            + "date patterns: yyyy year, MM month, dd day, HH hour, mm minute, ss second. "
            + "An empty value falls back to \(DateTimeInsert.defaultCustomPattern)."))
    }

    func configureAdvancedFooter(in pane: NSStackView) {
        pane.addArrangedSubview(sectionLabel("Advanced"))
        let threshold = NumberFormatter.localizedString(
            from: NSNumber(value: TokenStore.largeFileThreshold),
            number: .decimal
        )
        let thresholdLabel = NSTextField(labelWithString: "Large-file threshold: \(threshold) characters")
        pane.addArrangedSubview(thresholdLabel)
        pane.addArrangedSubview(hintLabel("Files larger than this are highlighted viewport-only. "
            + "This limit is fixed in the current release; it is shown here for reference."))
        preferencesPathLabel.stringValue = PreferencesStore.preferencesFileURL.path
        preferencesPathLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        preferencesPathLabel.textColor = .secondaryLabelColor
        preferencesPathLabel.lineBreakMode = .byTruncatingMiddle
        preferencesPathLabel.maximumNumberOfLines = 1
        preferencesPathLabel.isSelectable = true
        preferencesPathLabel.toolTip = PreferencesStore.preferencesFileURL.path
        pane.addArrangedSubview(preferencesPathLabel)
        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetToDefaults)
        pane.addArrangedSubview(resetButton)
        pane.addArrangedSubview(hintLabel("Preferences are stored as JSON in Application Support."))
    }

}
