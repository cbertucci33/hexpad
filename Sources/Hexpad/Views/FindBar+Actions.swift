import AppKit
import HexpadKit

extension FindBar {

    @objc func searchTextChanged() {
        historyIndex = nil
        // Enter fires this action too, after the delegate already advanced a
        // match. Skip the redundant re-find when the query did not change so
        // one Enter press advances exactly one match instead of two.
        if searchField.stringValue == lastQuery, !allMatches.isEmpty {
            commitSearchHistory()
            return
        }
        performFind()
    }

    @objc func replaceTextChanged() {
        // No action needed
    }

    @objc func searchModeToggled(_ sender: NSButton) {
        // A radio group: the clicked mode wins and the other two clear, so
        // Extended and Regex can never be active together.
        if sender === extendedButton {
            searchMode = .extended
        } else if sender === regexButton {
            searchMode = .regex
        } else {
            searchMode = .literal
        }
        literalButton.state = searchMode == .literal ? .on : .off
        extendedButton.state = searchMode == .extended ? .on : .off
        regexButton.state = searchMode == .regex ? .on : .off

        if searchMode == .regex {
            searchOptions.insert(.regex)
        } else {
            searchOptions.remove(.regex)
        }
        performFind()
    }

    @objc func matchCaseToggled() {
        let isOn = matchCaseButton.state == .on
        if isOn {
            searchOptions.insert(.caseSensitive)
        } else {
            searchOptions.remove(.caseSensitive)
        }
        UserDefaults.standard.set(isOn, forKey: Self.matchCaseDefaultsKey)
        performFind()
    }

    /// Restores the persisted match-case choice. Like the query history this
    /// lives in UserDefaults, so the preference belongs to the app rather than
    /// to one FindBar instance.
    func restoreMatchCasePreference() {
        guard UserDefaults.standard.bool(forKey: Self.matchCaseDefaultsKey) else { return }
        matchCaseButton.state = .on
        searchOptions.insert(.caseSensitive)
    }

    /// The pattern handed to SearchEngine. Extended mode rewrites escapes into
    /// the literal characters they denote and then searches literally; the
    /// other modes pass the field through untouched.
    var searchPattern: String {
        guard searchMode == .extended else { return searchField.stringValue }
        return ExtendedSearch.translate(searchField.stringValue)
    }

    @objc func wrapToggled() {
        if wrapButton.state == .on {
            searchOptions.insert(.wrapAround)
        } else {
            searchOptions.remove(.wrapAround)
        }
    }

    @objc func wholeWordToggled() {
        if wholeWordButton.state == .on {
            searchOptions.insert(.wholeWord)
        } else {
            searchOptions.remove(.wholeWord)
        }
        performFind()
    }

    @objc func inSelectionToggled() {
        if inSelectionButton.state == .on {
            searchOptions.insert(.inSelection)
        } else {
            searchOptions.remove(.inSelection)
        }
        // Re-capture from the current editor selection the next time find runs.
        selectionScope = nil
        lastSelectedMatchRange = nil
        performFind()
    }

    @objc func findNextAction() {
        findNext()
    }

    @objc func findPreviousAction() {
        findPrevious()
    }

    @objc func replaceAction() {
        guard let doc = tabStore?.selectedDocument, !searchField.stringValue.isEmpty else { return }
        commitSearchHistory()
        let pattern = searchPattern
        let scope = activeSearchScope()
        let matches = SearchEngine.search(doc.text, pattern: pattern,
                                          options: searchOptions, range: scope)
        guard !matches.isEmpty else { return }

        // Prefer the text the user actually has selected when it is one of the
        // matches; currentMatchIndex can lag behind a caret/selection move.
        let selection = editorContainer?.textView.selectedRange ?? NSRange(location: NSNotFound, length: 0)
        let targetIndex = matches.firstIndex { NSEqualRanges($0.range, selection) }
            ?? min(currentMatchIndex, matches.count - 1)
        let target = matches[targetIndex]
        currentMatchIndex = targetIndex

        // Expand the replacement through SearchEngine's replace path so regex
        // templates ($1, $2, …) behave exactly like Replace All, but apply
        // only the target range so undo and highlighting stay local.
        let oldText = doc.text
        let nsText = oldText as NSString
        let replaced = SearchEngine.replace(oldText, pattern: pattern,
                                            replacement: replaceField.stringValue,
                                            options: searchOptions, range: target.range)
        let suffixLength = nsText.length - NSMaxRange(target.range)
        let insertedLength = (replaced as NSString).length - target.range.location - suffixLength
        if insertedLength >= 0 {
            let inserted = (replaced as NSString).substring(
                with: NSRange(location: target.range.location, length: insertedLength))
            doc.replaceCharacters(in: target.range, with: inserted)
        } else {
            // Defensive fallback: apply the engine's full result if extracting
            // the inserted slice ever becomes ambiguous.
            doc.replaceAllText(with: replaced)
        }

        // Re-run the find against the new content. The caller does not need an
        // extra findNext(): the match list has already shifted, so the same
        // index now points at the following match.
        performFind()
    }

    @objc func replaceAllAction() {
        guard let doc = tabStore?.selectedDocument, !searchField.stringValue.isEmpty else { return }
        commitSearchHistory()
        let pattern = searchPattern
        let scope = activeSearchScope()
        let matches = SearchEngine.search(doc.text, pattern: pattern,
                                          options: searchOptions, range: scope)
        let newContent = SearchEngine.replace(doc.text, pattern: pattern,
                                              replacement: replaceField.stringValue,
                                              options: searchOptions, range: scope)
        // Replace all goes through the shared storage as one undoable edit, so
        // the editor reflects it immediately instead of silently keeping the
        // old visible text.
        doc.replaceAllText(with: newContent)
        performFind()
        matchCountLabel.stringValue = "\(matches.count) replaced"
    }

    @objc func closeAction() {
        hide()
    }

    /// True when regex mode is on and the current pattern does not compile.
    /// The engine silently degrades an invalid regex to a literal pass, so the
    /// bar flags the regex button until the pattern is fixed or regex mode is
    /// turned off.
    private var isRegexPatternInvalid: Bool {
        searchMode == .regex
            && !searchField.stringValue.isEmpty
            && !SearchEngine.isValidRegex(searchField.stringValue)
    }

    /// Pushes the regex button's visual state from the current pattern:
    /// invalid -> red tint + "matching literally" tooltip, otherwise normal.
    func updateRegexButtonValidity() {
        if isRegexPatternInvalid {
            regexButton.contentTintColor = .systemRed
            regexButton.toolTip = "Invalid regular expression — matching literally"
        } else {
            regexButton.contentTintColor = .controlColor
            regexButton.toolTip = nil
        }
    }
}
