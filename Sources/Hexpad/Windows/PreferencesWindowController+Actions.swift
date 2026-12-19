import AppKit
import HexpadKit

extension PreferencesWindowController {
    // MARK: - Control state

    func refreshControls() {
        refreshFontControls()
        refreshEditorControls()
        refreshTabAndGeneralControls()
        refreshAdvancedControls()
    }

    func refreshFontControls() {
        let families = Self.monospacedFamilies()
        if !families.contains(preferences.fontFamily) {
            preferences.fontFamily = families.first ?? Preferences.defaults.fontFamily
        }
        fontFamilyPopup.selectItem(withTitle: preferences.fontFamily)
        fontSizeField.doubleValue = Double(preferences.fontSize)
        fontSizeStepper.doubleValue = Double(preferences.fontSize)
        updateFontPreview()
    }

    func refreshEditorControls() {
        wordWrapCheckbox.state = preferences.wordWrap ? .on : .off
        autoIndentCheckbox.state = preferences.autoIndent ? .on : .off
        autoCloseCheckbox.state = preferences.autoCloseBrackets ? .on : .off
        autoCloseTagsCheckbox.state = preferences.autoCloseTags ? .on : .off
        customAutoClosePair1Field.stringValue = preferences.customAutoClosePair1
        customAutoClosePair2Field.stringValue = preferences.customAutoClosePair2
        customAutoClosePair3Field.stringValue = preferences.customAutoClosePair3
        whitespaceCheckbox.state = preferences.showWhitespace ? .on : .off
        eolCheckbox.state = preferences.showEOL ? .on : .off
        indentGuideCheckbox.state = preferences.showIndentGuide ? .on : .off
        minimapCheckbox.state = preferences.minimapVisible ? .on : .off
        smartHighlightCheckbox.state = preferences.smartHighlightEnabled ? .on : .off
        matchTagCheckbox.state = preferences.matchTagHighlightEnabled ? .on : .off
        wordCompletionCheckbox.state = preferences.wordCompletionEnabled ? .on : .off
        wordCompletionMinLengthField.integerValue = preferences.wordCompletionMinLength
        wordCompletionMinLengthStepper.integerValue = preferences.wordCompletionMinLength
        let indicatorTitle = CurrentLineIndicator(rawValue: preferences.currentLineIndicator)?.rawValue
            ?? Preferences.defaults.currentLineIndicator
        currentLineIndicatorPopup.selectItem(withTitle: indicatorTitle)
        currentLineFrameWidthField.integerValue = preferences.currentLineFrameWidth
        currentLineFrameWidthStepper.integerValue = preferences.currentLineFrameWidth
        let caretStyleTitle = CaretStyle(rawValue: preferences.caretStyle)?.rawValue
            ?? Preferences.defaults.caretStyle
        caretStylePopup.selectItem(withTitle: caretStyleTitle)
        caretWidthField.integerValue = preferences.caretWidth
        caretWidthStepper.integerValue = preferences.caretWidth
        tabSizeField.integerValue = preferences.tabSize
        tabSizeStepper.integerValue = preferences.tabSize
        useTabsPopup.selectItem(at: preferences.useTabs ? 1 : 0)
    }

    func refreshTabAndGeneralControls() {
        showTabBarCheckbox.state = preferences.showTabBar ? .on : .off
        lockTabBarCheckbox.state = preferences.lockTabBar ? .on : .off
        doubleClickTabClosesCheckbox.state = preferences.doubleClickTabCloses ? .on : .off
        mruTabSwitchingCheckbox.state = preferences.mruTabSwitching ? .on : .off
        closeButtonVisibilityCheckbox.state = preferences.closeButtonVisibility == .activeAndHover ? .on : .off
        maxTabLabelLengthField.integerValue = preferences.maxTabLabelLength
        maxTabLabelLengthStepper.integerValue = preferences.maxTabLabelLength
        if let encodingTitle = MainWindowController.encodingOptions
            .first(where: { $0.name == preferences.defaultEncoding })?.title {
            defaultEncodingPopup.selectItem(withTitle: encodingTitle)
        } else {
            defaultEncodingPopup.selectItem(withTitle: MainWindowController.encodingOptions[0].title)
        }
        defaultEOLPopup.selectItem(withTitle: preferences.defaultEOL)
        reloadThemePopup()
        let themeTitle = themePopup.item(withTitle: preferences.theme) != nil
            ? preferences.theme
            : preferences.themePreference.rawValue
        themePopup.selectItem(withTitle: themeTitle)
    }

    func refreshAdvancedControls() {
        sessionSnapshotCheckbox.state = preferences.sessionSnapshotEnabled ? .on : .off
        recentFilesMaxField.integerValue = preferences.recentFilesMax
        recentFilesMaxStepper.integerValue = preferences.recentFilesMax
        backupOnSaveCheckbox.state = preferences.backupOnSaveEnabled ? .on : .off
        periodicBackupCheckbox.state = preferences.periodicBackupEnabled ? .on : .off
        periodicBackupIntervalField.integerValue = preferences.periodicBackupIntervalMinutes
        periodicBackupIntervalStepper.integerValue = preferences.periodicBackupIntervalMinutes
        dateFormatField.stringValue = preferences.dateFormatString
        preferencesPathLabel.stringValue = PreferencesStore.preferencesFileURL.path
    }

    func updateFontPreview() {
        fontPreview.font = PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                           size: preferences.fontSize)
    }

    @objc func paneChanged() {
        for (index, pane) in panes.enumerated() {
            pane.isHidden = index != paneSelector.selectedSegment
        }
    }

    // MARK: - Actions

    @objc func fontFamilyChanged() {
        guard let family = fontFamilyPopup.titleOfSelectedItem else { return }
        persist { $0.fontFamily = family }
    }

    @objc func fontSizeChanged(_ sender: NSControl) {
        let value = sender === fontSizeStepper ? fontSizeStepper.doubleValue
                                               : fontSizeField.doubleValue
        persist { $0.fontSize = CGFloat(value) }
    }

    @objc func editorCheckboxChanged() {
        persist {
            $0.wordWrap = wordWrapCheckbox.state == .on
            $0.autoIndent = autoIndentCheckbox.state == .on
            $0.autoCloseBrackets = autoCloseCheckbox.state == .on
            $0.autoCloseTags = autoCloseTagsCheckbox.state == .on
            $0.showWhitespace = whitespaceCheckbox.state == .on
            $0.showEOL = eolCheckbox.state == .on
            $0.showIndentGuide = indentGuideCheckbox.state == .on
            $0.minimapVisible = minimapCheckbox.state == .on
            $0.smartHighlightEnabled = smartHighlightCheckbox.state == .on
            $0.matchTagHighlightEnabled = matchTagCheckbox.state == .on
            $0.wordCompletionEnabled = wordCompletionCheckbox.state == .on
        }
    }

    @objc func customAutoClosePairChanged() {
        persist {
            $0.customAutoClosePair1 = customAutoClosePair1Field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
            $0.customAutoClosePair2 = customAutoClosePair2Field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
            $0.customAutoClosePair3 = customAutoClosePair3Field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @objc func wordCompletionMinLengthChanged(_ sender: NSControl) {
        let value = sender === wordCompletionMinLengthStepper ? wordCompletionMinLengthStepper.integerValue
                                                               : wordCompletionMinLengthField.integerValue
        persist { $0.wordCompletionMinLength = value }
    }

    @objc func tabSizeChanged(_ sender: NSControl) {
        let value = sender === tabSizeStepper ? tabSizeStepper.integerValue
                                              : tabSizeField.integerValue
        persist { $0.tabSize = value }
    }

    @objc func useTabsChanged() {
        persist { $0.useTabs = useTabsPopup.indexOfSelectedItem == 1 }
    }

    @objc func currentLineIndicatorChanged() {
        guard let title = currentLineIndicatorPopup.titleOfSelectedItem else { return }
        persist { $0.currentLineIndicator = title }
    }

    @objc func currentLineFrameWidthChanged(_ sender: NSControl) {
        let value = sender === currentLineFrameWidthStepper
            ? currentLineFrameWidthStepper.integerValue
            : currentLineFrameWidthField.integerValue
        persist { $0.currentLineFrameWidth = value }
    }

    @objc func caretStyleChanged() {
        guard let title = caretStylePopup.titleOfSelectedItem else { return }
        persist { $0.caretStyle = title }
    }

    @objc func caretWidthChanged(_ sender: NSControl) {
        let value = sender === caretWidthStepper ? caretWidthStepper.integerValue
                                                 : caretWidthField.integerValue
        persist { $0.caretWidth = value }
    }

    @objc func tabBarCheckboxChanged() {
        persist {
            $0.showTabBar = showTabBarCheckbox.state == .on
            $0.lockTabBar = lockTabBarCheckbox.state == .on
            $0.doubleClickTabCloses = doubleClickTabClosesCheckbox.state == .on
            $0.mruTabSwitching = mruTabSwitchingCheckbox.state == .on
            $0.closeButtonVisibility = closeButtonVisibilityCheckbox.state == .on
                ? .activeAndHover : .always
        }
    }

    @objc func maxTabLabelLengthChanged(_ sender: NSControl) {
        let value = sender === maxTabLabelLengthStepper ? maxTabLabelLengthStepper.integerValue
                                                        : maxTabLabelLengthField.integerValue
        persist { $0.maxTabLabelLength = value }
    }

    @objc func defaultEncodingChanged() {
        let index = defaultEncodingPopup.indexOfSelectedItem
        guard index >= 0, index < MainWindowController.encodingOptions.count else { return }
        persist { $0.defaultEncoding = MainWindowController.encodingOptions[index].name }
    }

    @objc func defaultEOLChanged() {
        guard let title = defaultEOLPopup.titleOfSelectedItem else { return }
        persist { $0.defaultEOL = title }
    }

    @objc func advancedCheckboxChanged() {
        persist {
            $0.sessionSnapshotEnabled = sessionSnapshotCheckbox.state == .on
            $0.backupOnSaveEnabled = backupOnSaveCheckbox.state == .on
            $0.periodicBackupEnabled = periodicBackupCheckbox.state == .on
        }
    }

    @objc func backupCheckboxChanged() {
        persist {
            $0.backupOnSaveEnabled = backupOnSaveCheckbox.state == .on
            $0.periodicBackupEnabled = periodicBackupCheckbox.state == .on
        }
    }

    @objc func periodicBackupIntervalChanged(_ sender: NSControl) {
        let value = sender === periodicBackupIntervalStepper ? periodicBackupIntervalStepper.integerValue
                                                             : periodicBackupIntervalField.integerValue
        persist { $0.periodicBackupIntervalMinutes = value }
    }

    @objc func recentFilesMaxChanged(_ sender: NSControl) {
        let value = sender === recentFilesMaxStepper ? recentFilesMaxStepper.integerValue
                                                     : recentFilesMaxField.integerValue
        persist { $0.recentFilesMax = value }
    }

    @objc func dateFormatChanged() {
        persist { $0.dateFormatString = dateFormatField.stringValue }
    }

    /// Built-in preferences first, then every user theme on disk. Names that
    /// collide with a built-in are skipped so the popup never shows two
    /// identical titles.
    static func themeTitles() -> [String] {
        let builtIns = ThemePreference.allCases.map(\.rawValue)
        var titles = builtIns
        var seen = Set(builtIns)
        for file in ThemeStore.loadUserThemes() where !seen.contains(file.name) {
            titles.append(file.name)
            seen.insert(file.name)
        }
        return titles
    }

    /// Rebuilds the theme popup from the current user theme directory, keeping
    /// the selection when it still exists.
    func reloadThemePopup() {
        let current = themePopup.titleOfSelectedItem
        let titles = Self.themeTitles()
        themePopup.removeAllItems()
        themePopup.addItems(withTitles: titles)
        if let current, titles.contains(current) {
            themePopup.selectItem(withTitle: current)
        }
    }

    @objc func themeChanged() {
        guard let raw = themePopup.titleOfSelectedItem else { return }
        persist { $0.theme = raw }
    }

    @objc func resetToDefaults() {
        do {
            try PreferencesStore.resetToDefaults()
            preferences = .defaults
            refreshControls()
        } catch {
            showError(error)
        }
    }

    // MARK: - Persistence

    /// Persists one control's change. The store posts `.preferencesDidChange`
    /// with the normalized value; every `MainWindowController` observer applies
    /// it to its editor. This method intentionally applies nothing itself: the
    /// notification is the single live-apply path.
    func persist(_ mutate: (inout Preferences) -> Void) {
        do {
            preferences = try PreferencesStore.update(mutate)
            refreshControls()
        } catch {
            showError(error)
        }
    }

    func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could Not Save Preferences"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: - Font families

    /// Installed fixed-pitch families, with the defaults guaranteed present.
    /// `NSFontManager` knows which installed faces are monospaced, so the list
    /// stays useful on machines with extra coding fonts installed.
    static func monospacedFamilies() -> [String] {
        let manager = NSFontManager.shared
        var families = manager.availableFontFamilies.filter { family in
            guard let font = manager.font(withFamily: family, traits: [], weight: 5, size: 12) else {
                return false
            }
            return manager.traits(of: font).contains(.fixedPitchFontMask)
        }

        for required in ["Menlo", "Monaco", "Courier New"] where !families.contains(required) {
            if manager.availableFontFamilies.contains(required) {
                families.append(required)
            }
        }
        if families.isEmpty {
            families = [Preferences.defaults.fontFamily]
        }
        return families.sorted()
    }
}
