import AppKit
import HexpadKit

extension EditorContainer {

    // MARK: - Search > Multi-select commands
    //
    // Match collection lives here, not in the Kit: the query is FindBar-owned
    // and is passed in by the controller, while the resulting carets and their
    // add order are editor-owned. SearchEngine does the matching; the Kit's
    // `MultiSelectState` turns ranges into a normalized caret set.

    /// Runs one Search > Multi-select command using `query` as the find pattern.
    ///
    /// Returns whether the caret set changed. Undo Latest needs no query and no
    /// fresh match list — it only pops the app-side add-order stack.
    @discardableResult
    func performMultiSelect(_ operation: MultiSelectOperation, query: String) -> Bool {
        if operation == .undoLatest {
            guard multiSelectState.undoLatest() else { return false }
            commitMultiSelectState()
            return true
        }
        guard let document = boundDocument, !query.isEmpty else { return false }

        let options = Self.multiSelectOptions(for: operation, query: query)
        let matches = SearchEngine.search(document.text, pattern: query, options: options)
            .map(\.range)
        multiSelectState.updateMatches(matches)

        let changed: Bool
        switch operation {
        case .selectAllOccurrences:
            changed = multiSelectState.selectAllOccurrences()
        case .nextIgnoreCase, .nextMatchCase, .nextWholeWord:
            changed = multiSelectState.selectNext()
        case .skipCurrentAndGoToNext:
            changed = multiSelectState.skipCurrentAndGoToNext()
        case .undoLatest:
            return false
        }
        guard changed else { return false }
        commitMultiSelectState()
        return true
    }

    /// The pinned ``SearchOptions`` for each command.
    ///
    /// The three "Multi-select Next" modes map exactly to case-insensitive,
    /// case-sensitive and case-insensitive + whole word. Select All and Skip
    /// follow the S18a token-style precedent: enforce whole-word for a query
    /// that is a single word token so `foo` never selects inside `foobar`.
    static func multiSelectOptions(for operation: MultiSelectOperation,
                                   query: String) -> SearchOptions {
        switch operation {
        case .nextIgnoreCase: return []
        case .nextMatchCase: return [.caseSensitive]
        case .nextWholeWord: return [.wholeWord]
        case .selectAllOccurrences, .skipCurrentAndGoToNext:
            return SearchEngine.isWordToken(query) ? [.wholeWord] : []
        case .undoLatest: return []
        }
    }

    func commitMultiSelectState() {
        setMultiCaretState(multiSelectState.carets)
    }

    /// Types `insertion` at every caret as one undoable edit.
    func applyMultiCaretInsertion(_ insertion: String) {
        applyMultiCaretTransform(MultiCaretEditing.insertionTransform(insertion))
    }

    /// Types the Column Editor's chosen values at the current column selection.
    ///
    /// The editor already holds one caret per column row (the representation
    /// ``ColumnEditing/carets(in:rectangle:)`` produces), so each caret gets one
    /// value: the same text in Text mode, or `numberSequence`'s per-row strings
    /// in Number mode. Application still goes through the shared multi-caret
    /// path, which inserts bottom-most first and coalesces every per-row edit
    /// into one undo group.
    ///
    /// Returns `false` without touching the buffer when there are no carets or
    /// neither mode supplied a value (an empty Text string is a no-op).
    @discardableResult
    func applyColumnEditor(text: String?, numbers: ColumnNumberParams?) -> Bool {
        let carets = multiCaretState.carets
        guard !carets.isEmpty else { return false }

        let insertions: [String]
        if let numbers {
            insertions = ColumnEditing.numberSequence(initial: numbers.initial,
                                                      step: numbers.step,
                                                      repeat: numbers.repeatCount,
                                                      rows: carets.count)
        } else if let text, !text.isEmpty {
            insertions = Array(repeating: text, count: carets.count)
        } else {
            return false
        }

        // The applier passes each original caret to its transform; keying by
        // location lets every row carry its own insertion through one apply.
        var insertionByLocation: [Int: String] = [:]
        for (caret, insertion) in zip(carets, insertions) {
            insertionByLocation[caret.location] = insertion
        }
        return applyMultiCaretTransform { current, selection in
            let insertion = insertionByLocation[selection.location] ?? ""
            return MultiCaretEditing.insertionTransform(insertion)(current, selection)
        }
    }

    /// Types `insertion` in overwrite mode at every caret as one undoable edit.
    ///
    /// A zero-length caret replaces the composed character it sits on, except
    /// at a line ending or the end of the buffer, where typing appends. A caret
    /// with a selection replaces it exactly like normal typing.
    func applyMultiCaretOverwrite(_ insertion: String) {
        applyMultiCaretTransform(Self.overwriteTransform(insertion))
    }

    static func overwriteTransform(_ insertion: String)
        -> MultiCaretApplier.TextTransform {
        let insertedLength = (insertion as NSString).length
        return { text, selection in
            let document = NSMutableString(string: text)
            let location = max(0, min(selection.location, document.length))
            let selectedLength = max(0, min(selection.length, document.length - location))
            var range = NSRange(location: location, length: selectedLength)
            if selectedLength == 0, location < document.length {
                let unit = document.character(at: location)
                if unit != 10, unit != 13 {
                    range = document.rangeOfComposedCharacterSequence(at: location)
                }
            }
            document.replaceCharacters(in: range, with: insertion)
            return (document as String,
                    NSRange(location: range.location + insertedLength, length: 0))
        }
    }

    /// Backspaces (or forward-deletes) at every caret as one undoable edit.
    func applyMultiCaretDeletion(forward: Bool) {
        applyMultiCaretTransform(MultiCaretEditing.deletionTransform(forward: forward))
    }

    /// Resolves a character index to a `ColumnEditing` line/column point.
    func columnPoint(at index: Int, in text: String) -> TextPoint {
        let document = text as NSString
        let clamped = min(max(0, index), document.length)
        let lines = ColumnEditing.lines(in: text)
        guard !lines.isEmpty else { return TextPoint(line: 0, column: 0) }

        var lineIndex = lines.count - 1
        for (candidate, line) in lines.enumerated()
            where clamped < line.fullRange.upperBound {
            lineIndex = candidate
            break
        }

        let line = lines[lineIndex]
        let column = min(max(0, clamped - line.contentRange.location), line.columnCount)
        return TextPoint(line: lineIndex, column: column)
    }

    /// Runs one transform through ``MultiCaretApplier`` and commits the result
    /// to the document as one undoable action.
    ///
    /// A single caret commits the smallest contiguous replacement, exactly like
    /// a plain text view. Multiple carets commit one replacement per caret
    /// instead of one span covering every edit: the storage observer then
    /// remaps bookmarks and folds across each small, disjoint edit, so content
    /// between two distant carets is never treated as replaced. Every per-caret
    /// replacement shares one undo group, so Cmd+Z still reverts the whole
    /// action in a single step.
    @discardableResult
    func applyMultiCaretTransform(_ transform: MultiCaretApplier.TextTransform) -> Bool {
        guard let document = boundDocument else { return false }

        let oldText = document.text
        let oldState = multiCaretState
        let result = MultiCaretApplier.apply(transform, to: oldText, state: oldState)

        guard result.text != oldText else {
            if result.state != oldState {
                setMultiCaretState(result.state)
            }
            return false
        }

        isSyncingSelection = true
        defer { isSyncingSelection = false }

        // The per-caret replay must reproduce the applier's document exactly.
        // If it ever does not, fall back to the historical single replacement,
        // which is still correct, just coarser for bookmark/fold remapping.
        let perCaret = oldState.count > 1
            ? perCaretEdits(transform, in: oldText, carets: oldState.carets)
            : nil

        if let perCaret, perCaret.text == result.text, !perCaret.edits.isEmpty {
            commitPerCaretEdits(perCaret.edits, expected: result.text, in: document)
        } else if let change = MultiCaretEditing.change(from: oldText, to: result.text) {
            commitSingleEdit(change, expected: result.text, in: document)
        }

        multiCaretState = normalizedForCurrentText(result.state)
        if let primary = multiCaretState.primaryCaret {
            textView.setSelectedRange(primary)
            textView.scrollRangeToVisible(primary)
        }
        textView.needsDisplay = true
        return true
    }

    /// Commits one replacement per caret inside a single undo group.
    func commitPerCaretEdits(_ edits: [MultiCaretEditing.TextChange],
                             expected: String,
                             in document: DocumentModel) {
        let undoManager = document.undoManager
        let grouped = edits.count > 1
        if grouped { undoManager.beginUndoGrouping() }
        for edit in edits {
            document.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        // Defensive fallback: the per-caret edits must reproduce the
        // applier's document.
        if document.text != expected {
            document.replaceAllText(with: expected)
        }
        if grouped { undoManager.endUndoGrouping() }
    }

    /// Commits the smallest contiguous replacement, with the same defensive
    /// fallback as the per-caret path.
    func commitSingleEdit(_ change: MultiCaretEditing.TextChange,
                          expected: String,
                          in document: DocumentModel) {
        document.replaceCharacters(in: change.range, with: change.replacement)
        // Defensive fallback: the diff must reproduce the applier's document.
        if document.text != expected {
            document.replaceAllText(with: expected)
        }
    }

    /// The disjoint replacements that produce each caret's edit.
    ///
    /// ``MultiCaretApplier`` applies transforms bottom-most first and reports
    /// only the final document. Replaying that same order yields the individual
    /// replacements, which keeps the storage observer's bookmark and fold
    /// remapping scoped to the text each caret actually touched.
    ///
    /// An edit below a caret cannot move it, so every caret offset is still
    /// valid in the evolving document. Callers compare the returned text with
    /// the applier's result and fall back to a single replacement if they ever
    /// differ.
    func perCaretEdits(_ transform: MultiCaretApplier.TextTransform,
                       in text: String,
                       carets: [NSRange])
        -> (edits: [MultiCaretEditing.TextChange], text: String) {
        var document = text
        var edits: [MultiCaretEditing.TextChange] = []
        for caret in carets.reversed() {
            let result = transform(document, caret)
            if let change = MultiCaretEditing.change(from: document, to: result.text) {
                edits.append(change)
                document = result.text
            }
        }
        return (edits, document)
    }
}
