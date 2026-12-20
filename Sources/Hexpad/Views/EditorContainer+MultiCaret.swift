import AppKit
import HexpadKit

extension EditorContainer {

    // MARK: - Multi-caret state

    /// Mirrors ordinary text-view selection changes into the caret state.
    ///
    /// This is the single place where an external selection (click, arrow key,
    /// find navigation, tab switch) collapses the extra carets. The observer is
    /// synchronous (`queue: nil`) so state and rendering agree before the next
    /// run-loop turn, and it flips `isSyncingSelection` off while this container
    /// drives the primary selection itself.
    func startSelectionObservation() {
        selectionObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("NSTextViewDidChangeSelectionNotification"),
            object: textView,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            // Brace highlighting follows every selection move, including the
            // container's own programmatic mirrors, so it updates before the
            // multi-caret guard below can return.
            self.updateBraceHighlight()
            guard !self.isSyncingSelection else { return }
            let selection = self.textView.selectedRange
            // A notification that merely echoes the primary caret must not
            // erase the extra carets it belongs to. NSTextView can post such a
            // notification after a storage edit or a programmatic selection.
            if self.multiCaretState.count > 1,
               self.multiCaretState.primaryCaret == selection {
                self.textView.needsDisplay = true
                return
            }
            // Notepad++ parity: any selection change not caused by a
            // Begin/End Select command cancels a pending anchor (mouse click,
            // arrow-key navigation, find navigation, tab switch). The command's
            // own completion sets `isApplyingBeginEndSelect`, so mirroring its
            // new selection cannot cancel the anchor it just consumed.
            if !self.isApplyingBeginEndSelect {
                self.beginEndSelectState.cancel()
            }
            self.columnAnchor = nil
            self.multiCaretState = MultiCaretState(caret: selection)
            // A plain selection change ends the multi-select session: its add
            // order and skip set referred to carets the user just replaced.
            self.multiSelectState = MultiSelectState(carets: self.multiCaretState)
            self.textView.needsDisplay = true
            // Clamp a caret that landed inside hidden text, and unhide a block
            // the user just selected across (N++'s second unhide gesture).
            self.reconcileSelectionWithHiddenLines(selection)
        }
    }

    /// Replaces the caret state and makes the primary caret the text view's
    /// single selection. Extra carets are drawn by the text view.
    func setMultiCaretState(_ state: MultiCaretState, scrollPrimary: Bool = false) {
        let normalized = normalizedForCurrentText(state)
        multiCaretState = normalized.carets.isEmpty
            ? MultiCaretState(caretAt: 0)
            : normalized

        guard let primary = multiCaretState.primaryCaret else { return }
        isSyncingSelection = true
        textView.setSelectedRange(primary)
        isSyncingSelection = false
        if scrollPrimary {
            textView.scrollRangeToVisible(primary)
        }
        textView.needsDisplay = true
    }

    /// Drops carets that no longer fit the current buffer after a reload or
    /// programmatic whole-document replacement.
    func normalizedForCurrentText(_ state: MultiCaretState) -> MultiCaretState {
        let length = textView.textStorage?.length ?? 0
        let carets = state.carets.map { caret -> NSRange in
            let location = min(max(0, caret.location), length)
            return NSRange(location: location,
                           length: min(max(0, caret.length), length - location))
        }
        return MultiCaretState(carets: carets)
    }

    /// Adds (or toggles off) an extra caret. Re-clicking the primary position
    /// collapses back to that single caret.
    func placeAdditionalCaret(atCharacterIndex index: Int) {
        let length = textView.textStorage?.length ?? 0
        let target = min(max(0, index), length)

        if let primary = multiCaretState.primaryCaret, target == primary.location {
            collapseMultiCaret()
            return
        }

        var state = multiCaretState
        if let existing = state.carets.firstIndex(where: { $0.location == target }) {
            var carets = state.carets
            carets.remove(at: existing)
            state = MultiCaretState(carets: carets)
        } else {
            state.addCaret(at: target)
        }
        setMultiCaretState(state)
    }

    /// Starts an Option-drag column selection at the given character index.
    func beginColumnSelection(atCharacterIndex index: Int) {
        let text = textView.string
        columnAnchor = columnPoint(at: index, in: text)
        updateColumnSelection(toCharacterIndex: index)
    }

    /// Extends the in-progress column selection to another character index and
    /// maps the rectangle through ``ColumnEditing`` into carets.
    func updateColumnSelection(toCharacterIndex index: Int) {
        guard let anchor = columnAnchor else { return }
        let text = textView.string
        let current = columnPoint(at: index, in: text)
        let rectangle = ColumnRectangle(start: anchor, end: current)
        let state = ColumnEditing.carets(in: text, rectangle: rectangle)
        guard !state.isEmpty else { return }
        setMultiCaretState(state)
    }

    func endColumnSelection() {
        columnAnchor = nil
    }

    // MARK: - Search > Begin/End Select
    //
    // The toggle itself is a pure Kit model (BeginEndSelectState). This layer
    // supplies the live selection/caret, resolves line/column points against
    // the bound text, and applies the completion: a normal range selection, or
    // the same `MultiCaretState` representation every column operation uses.

    /// One Begin/End Select press. A `nil` completion means the press anchored
    /// the current selection; a completion applies the joined range or column
    /// selection and consumes the anchor.
    @discardableResult
    func performBeginEndSelect(_ operation: BeginEndSelectOperation) -> Bool {
        let text = textView.string
        let selection = textView.selectedRange
        let point = columnPoint(at: selection.location, in: text)

        guard let completion = beginEndSelectState.toggle(selection: selection,
                                                          point: point,
                                                          columnMode: operation == .column) else {
            // Begin half: the anchor is pending now, but no selection changed.
            return true
        }

        isApplyingBeginEndSelect = true
        defer { isApplyingBeginEndSelect = false }

        switch completion {
        case .range(let range):
            setMultiCaretState(MultiCaretState(caret: range))
            return true
        case .column(let start, let end):
            let rectangle = ColumnRectangle(start: start, end: end)
            let state = ColumnEditing.carets(in: text, rectangle: rectangle)
            guard !state.isEmpty else { return false }
            setMultiCaretState(state)
            return true
        }
    }

    /// Collapses every extra caret, keeping the primary selection.
    func collapseMultiCaret() {
        guard let primary = multiCaretState.primaryCaret else { return }
        setMultiCaretState(MultiCaretState(caret: primary))
    }
}
