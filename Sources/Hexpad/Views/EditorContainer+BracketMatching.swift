import AppKit
import HexpadKit

extension EditorContainer {

    // MARK: - Bracket matching

    /// Bracket pairs for the bound document's language, or `nil` for plain
    /// text and a language without bracket metadata.
    var activeBracketPairs: [LexerDefinition.BracketPair]? {
        guard let languageName = boundDocument?.language,
              let language = Language(rawValue: languageName),
              let brackets = LexerDefinitions.definition(for: language)?.brackets,
              !brackets.isEmpty else { return nil }
        return brackets
    }

    /// Resolves the focused document's bracket pairs and asks `BraceMatcher`
    /// for the pair adjacent to the primary caret. Returns `nil` for plain
    /// text, a language without bracket metadata, or a caret with no match.
    func activeBracketMatch() -> BraceMatcher.Match? {
        guard let brackets = activeBracketPairs else { return nil }
        return BraceMatcher.matchDetail(text: textView.string,
                                        caret: textView.selectedRange.location,
                                        brackets: brackets)
    }

    /// Recomputes the live brace highlight for the current selection.
    ///
    /// A single-character selection (the bracket itself) counts as adjacent;
    /// any other non-empty selection clears the overlay. The adjacency check
    /// is O(number of declared pairs) and runs before `matchDetail`, so the
    /// common case — a caret nowhere near a bracket — never scans the document.
    func updateBraceHighlight() {
        updateSmartHighlight()
        guard let brackets = activeBracketPairs else {
            braceHighlight.clear()
            return
        }

        let text = textView.string
        let selection = textView.selectedRange

        let caret: Int
        let adjacent: NSRange
        switch selection.length {
        case 0:
            caret = selection.location
            guard let touching = BraceMatcher.adjacentBracketRange(text: text,
                                                                   caret: caret,
                                                                   brackets: brackets) else {
                braceHighlight.clear()
                return
            }
            adjacent = touching
        case 1:
            // N++ also highlights a bracket the user selected: treat a
            // one-character selection as a caret just after it, but only when
            // that character itself is the bracket (not a neighbour).
            caret = selection.location + 1
            guard let touching = BraceMatcher.adjacentBracketRange(text: text,
                                                                   caret: caret,
                                                                   brackets: brackets),
                  touching.location == selection.location,
                  touching.length == selection.length else {
                braceHighlight.clear()
                return
            }
            adjacent = touching
        default:
            braceHighlight.clear()
            return
        }

        if let match = BraceMatcher.matchDetail(text: text,
                                                caret: caret,
                                                brackets: brackets) {
            braceHighlight.show(BraceHighlight.Highlight(
                ranges: [match.caretBracket, match.matchedBracket],
                style: .match
            ))
        } else {
            // Adjacent to a declared bracket that has no partner: N++'s
            // "bad brace" tone, drawn on the bracket that failed to match.
            braceHighlight.show(BraceHighlight.Highlight(ranges: [adjacent],
                                                         style: .unmatched))
        }
    }

    /// Recomputes the smart word/tag highlight for the current caret.
    ///
    /// Runs only for a collapsed selection in a non-plain document while the
    /// text view has focus. Tag matching is considered only for HTML/XML when
    /// enabled; otherwise (or when no tag pair is found) word-occurrence
    /// highlighting is used when enabled.
    func updateSmartHighlight() {
        guard smartHighlightEnabled || matchTagHighlightEnabled else {
            smartHighlightOverlay.clear()
            return
        }

        let selection = textView.selectedRange
        guard selection.length == 0 else {
            smartHighlightOverlay.clear()
            return
        }

        guard let languageName = boundDocument?.language,
              languageName != Language.plain.rawValue else {
            smartHighlightOverlay.clear()
            return
        }

        // Focus: the text view (or its field editor) must be the window's
        // first responder.
        guard textViewHasFocus() else {
            smartHighlightOverlay.clear()
            return
        }

        let text = textView.string
        let caret = selection.location
        let isHTMLLike = (languageName == Language.html.rawValue || languageName == Language.xml.rawValue)

        if matchTagHighlightEnabled, isHTMLLike,
           let tagRanges = TagMatcher.matchingTagRanges(in: text, caret: caret),
           !tagRanges.isEmpty {
            smartHighlightOverlay.show(ranges: tagRanges, isTag: true)
            return
        }

        guard smartHighlightEnabled else {
            smartHighlightOverlay.clear()
            return
        }

        guard let wordRange = SmartHighlight.wordRange(in: text, caret: caret) else {
            smartHighlightOverlay.clear()
            return
        }

        let word = (text as NSString).substring(with: wordRange)
        let ranges = SmartHighlight.ranges(ofWord: word, in: text,
                                           caseSensitive: false,
                                           wholeWord: true)
        guard !ranges.isEmpty else {
            smartHighlightOverlay.clear()
            return
        }

        smartHighlightOverlay.show(ranges: ranges, isTag: false)
    }

    /// Whether the text view (or its field editor) is the window's first
    /// responder, i.e. the caret the highlight describes is focused.
    func textViewHasFocus() -> Bool {
        guard let window = textView.window else { return false }
        let firstResponder = window.firstResponder
        return (firstResponder === textView)
            || ((firstResponder as? NSTextView) === textView)
    }

    /// Search > Go to Matching Brace. Selects the bracket paired with the one
    /// next to the caret and scrolls it visible. A zero-length match leaves the
    /// selection untouched.
    @discardableResult
    func goToMatchingBrace() -> Bool {
        guard let match = activeBracketMatch() else { return false }
        setMultiCaretState(MultiCaretState(caret: match.matchedBracket), scrollPrimary: true)
        return true
    }

    /// Search > Select All In-between. Selects the text strictly between the
    /// two brackets of the pair around the caret, exclusive of both brackets,
    /// and scrolls it visible.
    @discardableResult
    func selectAllInBetweenBraces() -> Bool {
        guard let match = activeBracketMatch() else { return false }
        setMultiCaretState(MultiCaretState(caret: match.innerRange), scrollPrimary: true)
        return true
    }
}
