import AppKit
import HexpadKit

extension EditorContainer {

    // MARK: - Hidden lines

    /// Hides the selected line range, or the caret's line when the selection is
    /// collapsed.
    ///
    /// Hiding is presentation-only: the text stays in the buffer, so search,
    /// line operations and saving still see it. Whole lines are hidden,
    /// including their trailing newline, which is what makes the following
    /// visible line move up into the hidden row's place.
    ///
    /// - Returns: `true` when the state changed. Hiding every remaining line is
    ///   refused: a fully hidden document has no visible line to click and no
    ///   layout, so the margin/selection unhide affordances would vanish.
    @discardableResult
    func hideSelectedLines() -> Bool {
        guard let document = boundDocument else { return false }
        let length = document.textStorage.length
        guard length > 0 else { return false }

        let index = LineIndex(document.text)
        let lineCount = index.count
        guard lineCount > 0 else { return false }

        let selection = textView.selectedRange
        let start = min(max(0, selection.location), length)
        // The last character the selection touches, so a selection ending at a
        // line start does not pull the next line into the hide range.
        let end = selection.length > 0
            ? min(length, NSMaxRange(selection)) - 1
            : start
        let firstLine = index.line(of: min(start, end))
        let lastLine = index.line(of: max(start, end))
        guard lastLine >= firstLine else { return false }

        var state = hiddenLinesState
        guard state.hide(firstLine...lastLine) else { return false }
        guard state.visibleLineCount(lineCount: lineCount) > 0 else { return false }

        adopt(hideState: state, for: document)
        return true
    }

    /// Unhides the hidden range(s) touching the caret's line.
    ///
    /// This is the "Unhide Lines" menu action: it removes the block that
    /// contains or immediately adjoins the selection, so a user who placed the
    /// caret next to a hidden block can reveal it without hunting for the
    /// margin symbol. With no hidden block at the caret it unhides the nearest
    /// hidden block in document order (the first one), keeping the command
    /// useful after a navigation that could not land inside hidden text.
    ///
    /// - Returns: `true` when a range was unhidden.
    @discardableResult
    func unhideSelectedLines() -> Bool {
        guard let document = boundDocument else { return false }
        var state = hiddenLinesState
        guard !state.isEmpty else { return false }

        let index = LineIndex(document.text)
        let selection = textView.selectedRange
        let length = document.textStorage.length
        let end = selection.length > 0
            ? min(length, NSMaxRange(selection)) - 1
            : min(max(0, selection.location), length)
        let firstLine = index.line(of: min(max(0, selection.location), end))
        let lastLine = index.line(of: max(0, end))

        let target = state.lineRanges.first {
            $0.lowerBound - 1 <= lastLine && $0.upperBound + 1 >= firstLine
        } ?? state.lineRanges.first
        guard let target else { return false }
        guard state.unhide(target) else { return false }
        adopt(hideState: state, for: document)
        return true
    }

    /// Unhides `range` (a margin-symbol click).
    @discardableResult
    func unhideLines(_ range: ClosedRange<Int>) -> Bool {
        guard let document = boundDocument else { return false }
        var state = hiddenLinesState
        guard state.unhide(range) else { return false }
        adopt(hideState: state, for: document)
        return true
    }

    /// Unhides every hidden range (View > Unhide Lines and the fallback that
    /// keeps a fully hidden document recoverable).
    ///
    /// - Returns: The number of ranges removed.
    @discardableResult
    func unhideAllLines() -> Int {
        guard let document = boundDocument else { return 0 }
        var state = hiddenLinesState
        let removed = state.unhideAll()
        guard removed > 0 else { return 0 }
        adopt(hideState: state, for: document)
        return removed
    }

    /// Writes `state` through to the per-document store, the persisted editor
    /// state, the cached character spans and the glyph hider.
    func adopt(hideState state: HideLinesState, for document: DocumentModel) {
        hideStates[document.id] = state
        document.editorState.hiddenLinesState = state
        recomputeHiddenLineSpans(for: document)
        applyHiddenLineVisibility()
        ruler.needsDisplay = true
    }

    /// Adopts a document's persisted hidden lines when it is first bound.
    func bindHiddenLines(for document: DocumentModel?) {
        guard let document else {
            hiddenLineCharacterRanges = []
            hiddenLineTextLineCount = 0
            applyHiddenLineVisibility()
            ruler.needsDisplay = true
            return
        }
        if hideStates[document.id] == nil {
            hideStates[document.id] = document.editorState.hiddenLinesState
        }
        // Nothing is hidden: there are no ranges to resolve, so skip the
        // document-wide LineIndex scan. The gutter falls back to plain line
        // numbers whenever the hidden state is empty, so the cached count is
        // not needed here.
        guard hasHiddenLines else {
            hiddenLineCharacterRanges = []
            hiddenLineTextLineCount = 0
            applyHiddenLineVisibility()
            ruler.needsDisplay = true
            return
        }
        recomputeHiddenLineSpans(for: document)
        applyHiddenLineVisibility()
        ruler.needsDisplay = true
    }

    /// Re-resolves line ranges into UTF-16 spans for the document's live text.
    /// A range that no longer names a line in this buffer (a stale session, or
    /// text removed under a hidden block) simply stops hiding anything.
    ///
    /// One `LineIndex` serves both the spans and the cached logical line count
    /// the gutter's renumbering and marker anchors need, so a draw pass never
    /// rescans the document.
    func recomputeHiddenLineSpans(for document: DocumentModel) {
        let state = hideStates[document.id] ?? document.editorState.hiddenLinesState
        let index = LineIndex(document.text)
        hiddenLineTextLineCount = index.count
        hiddenLineCharacterRanges = state.lineRanges.compactMap {
            HideLinesVisibility.characterRange(for: $0, in: index)
        }
    }

    /// Hands the hide-lines mask to the glyph hider and relayouts when the
    /// effective hidden set changed. Folds keep their own mask in parallel.
    func applyHiddenLineVisibility(deferringLayout: Bool = false) {
        guard foldHider.setLineHiddenRanges(hiddenLineCharacterRanges) else { return }
        if deferringLayout {
            scheduleFoldLayoutInvalidation()
        } else {
            invalidateFoldLayout()
        }
    }

    /// Selection-time visibility rules for hidden lines:
    ///
    /// - A bare caret never rests inside hidden text. Arrow keys, gutter clicks
    ///   and programmatic navigation clamp it to the nearest visible character.
    /// - A selection that fully covers a hidden range unhides it, so selecting
    ///   "across" a hidden block is the second way to reveal it (beside the
    ///   margin symbol).
    func reconcileSelectionWithHiddenLines(_ selection: NSRange) {
        guard !hiddenLineCharacterRanges.isEmpty, let document = boundDocument else { return }

        if selection.length == 0 {
            let location = selection.location
            guard let hidden = hiddenLineCharacterRanges.first(where: {
                $0.location <= location && location < NSMaxRange($0)
            }) else { return }
            let target = hidden.location > 0 ? hidden.location - 1 : NSMaxRange(hidden)
            setMultiCaretState(MultiCaretState(caretAt: target))
            return
        }

        // Unhide every block the selection covers entirely. Line ranges are
        // re-derived against the live text so a stale range cannot match an
        // arbitrary offset.
        let selected = NSRange(location: selection.location, length: selection.length)
        var state = hiddenLinesState
        let index = LineIndex(document.text)
        var changed = false
        for range in state.lineRanges {
            guard let span = HideLinesVisibility.characterRange(for: range, in: index) else { continue }
            if selected.location <= span.location, NSMaxRange(selected) >= NSMaxRange(span) {
                changed = state.unhide(range) || changed
            }
        }
        guard changed else { return }
        adopt(hideState: state, for: document)
    }

    /// Remaps bookmarks across a text edit so their circles follow the lines.
    ///
    /// A whole-buffer replacement (reload, encoding change, command-driven
    /// replace) cannot be line-mapped meaningfully, so it revalidates the
    /// existing bookmarks against the new text instead of dropping them all.
    func remapBookmarks(for edit: FoldTextEdit, oldLength: Int) {
        guard var model = bookmarkModel else { return }
        bookmarkRemapCount += 1
        if edit.location == 0, edit.replacedLength > 0, edit.replacedLength >= oldLength {
            model.updateText(boundDocument?.text ?? model.text)
        } else {
            model.remap(for: edit, in: boundDocument?.text ?? model.text)
        }
        adoptBookmarkModel(model)
    }

    /// Observes character edits on the bound storage.
    ///
    /// Attribute-only edits are ignored: the incremental highlighting pipeline
    /// rewrites attributes on every scroll and keystroke, and reacting to those
    /// would rebuild the fold model for work that cannot change a fold span.
    func startFoldObservation() {
        foldEditObserver = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            self?.handleFoldEdit(notification)
        }
    }

    func handleFoldEdit(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage,
              storage === textView.textStorage,
              storage.editedMask.contains(.editedCharacters) else { return }

        // Record the edit for the cached line index before any early return:
        // the gutter's line math needs it even when there is no fold model.
        recordPendingLineEdit(range: storage.editedRange,
                              changeInLength: storage.changeInLength)

        guard let document = boundDocument else { return }

        // NSTextStorage reports the post-edit range plus the length delta. A
        // pure insertion has replacedLength 0; a deletion has insertedLength 0.
        let insertedLength = storage.editedRange.length
        let replacedLength = max(0, insertedLength - storage.changeInLength)
        let edit = FoldTextEdit(location: storage.editedRange.location,
                                replacedLength: replacedLength,
                                insertedLength: insertedLength)

        // Bookmarks are independent of folding: they must follow the text even
        // for plain-text documents (where there is no fold model at all).
        // With no bookmarks there is nothing to move, so skip the O(document)
        // line math entirely; the model's text is re-synced lazily if a
        // bookmark is added later.
        let oldLength = storage.length - storage.changeInLength
        if let model = bookmarkModel, !model.isEmpty {
            remapBookmarks(for: edit, oldLength: oldLength)
        } else if bookmarkModel != nil {
            bookmarkModelTextIsStale = true
        }

        // Hidden lines are line-based, so their UTF-16 spans must be
        // recomputed against the edited text. With nothing hidden there is no
        // mask to keep valid and no layout to invalidate. The spans update now;
        // the layout invalidation is deferred out of the storage notification.
        if hasHiddenLines {
            recomputeHiddenLineSpans(for: document)
            applyHiddenLineVisibility(deferringLayout: true)
        }

        guard let model = cachedFoldModel else {
            // Plain-text binding (nil model): the edit may have introduced
            // foldable structure. The revision bump alone makes
            // `refreshFoldModelIfStale` rebuild on next access; there is no
            // fold state to remap here.
            return
        }

        guard !model.foldState.isEmpty else {
            // No fold is collapsed, so visibility cannot change. Defer the
            // O(document) fold discovery until markers are next drawn.
            return
        }

        // Keep the collapsed set aligned with the edit, then hand the remapped
        // spans to the glyph hider straight away. Reading the live
        // per-document state (rather than the stale model) is what keeps
        // back-to-back edits — including multi-caret's per-caret replacements —
        // composing correctly, and recomputing hidden spans from that state is
        // O(folds). Only the O(document) fold discovery stays deferred until
        // the gutter or a marker read needs it.
        let state = foldStates[document.id] ?? document.foldState
        let remapped = state.remapped(for: edit)
        adoptFoldState(remapped, for: document)
        applyFoldVisibility(for: remapped,
                            in: document.text,
                            deferringLayout: true)
    }

    /// Hands the model's hidden ranges to the glyph hider and relayouts when
    /// visibility actually changed.
    func applyFoldVisibility() {
        let hidden = cachedFoldModel?.visibility().hiddenRanges ?? []
        guard foldHider.setHiddenRanges(hidden) else { return }
        invalidateFoldLayout()
    }

    /// Applies visibility for an already-remapped fold state.
    ///
    /// The edit path calls this because it remaps collapsed ranges into
    /// post-edit coordinates itself: deriving the hidden spans from `state`
    /// and the live text costs O(folds) and matches what a rebuilt model would
    /// report, without triggering the O(document) fold discovery that reading
    /// `foldModel` would on every keystroke.
    func applyFoldVisibility(for state: FoldState,
                             in text: String,
                             deferringLayout: Bool = false) {
        let hidden = FoldVisibility(text: text,
                                    collapsedRanges: state.collapsedRanges).hiddenRanges
        guard foldHider.setHiddenRanges(hidden) else { return }
        if deferringLayout {
            scheduleFoldLayoutInvalidation()
        } else {
            invalidateFoldLayout()
        }
    }

    /// Coalesces the edit path's layout invalidation to the next run-loop turn.
    ///
    /// `handleFoldEdit` runs from `NSTextStorage.didProcessEditing`, while the
    /// storage is still inside its own editing pass. Invalidating glyphs and
    /// layout for the whole document there re-enters TextKit at a sensitive
    /// point; deferring moves the pass outside that notification. A burst of
    /// edits in one turn shares one invalidation, and the visible fold/hidden
    /// ranges settle on the next turn, which is what the editor displayed
    /// before this change once the current frame finished.
    func scheduleFoldLayoutInvalidation() {
        guard !foldLayoutInvalidationScheduled else { return }
        foldLayoutInvalidationScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.foldLayoutInvalidationScheduled = false
            self.invalidateFoldLayout()
        }
    }

    /// Invalidates glyph generation for the whole document so hidden ranges take
    /// effect. Fold toggles are user-paced, so the full pass is preferable to
    /// tracking partial ranges through edits.
    func invalidateFoldLayout() {
        guard let storage = textView.textStorage,
              let layoutManager = textView.layoutManager else { return }
        let length = storage.length
        guard length > 0 else {
            textView.needsDisplay = true
            ruler.needsDisplay = true
            return
        }
        let range = NSRange(location: 0, length: length)
        layoutManager.invalidateGlyphs(forCharacterRange: range,
                                       changeInLength: 0,
                                       actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: range,
                                       actualCharacterRange: nil)
        textView.needsDisplay = true
        ruler.needsDisplay = true
    }
}
