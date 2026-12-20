import AppKit
import HexpadKit

extension EditorContainer {

    // MARK: - Folding

    /// Toggles the fold that starts on `line` for the selected document.
    ///
    /// - Returns: `true` when a foldable range started on that line.
    @discardableResult
    func toggleFold(atLine line: Int) -> Bool {
        refreshFoldModelIfStale()
        guard var model = foldModel, model.toggleFold(atLine: line) else { return false }
        adoptFoldStateAndRedraw(model)
        return true
    }

    /// Expands the fold that starts on `line` together with every fold nested
    /// inside it (Shift+click on the fold margin).
    @discardableResult
    func expandFoldSubtree(atLine line: Int) -> Bool {
        refreshFoldModelIfStale()
        guard var model = foldModel else { return false }
        let changed = model.expandSubtree(atLine: line)
        guard changed > 0 else { return false }
        adoptFoldStateAndRedraw(model)
        return true
    }

    /// Collapses the fold that starts on `line` together with every fold nested
    /// inside it (Option+click on the fold margin).
    @discardableResult
    func collapseFoldSubtree(atLine line: Int) -> Bool {
        refreshFoldModelIfStale()
        guard var model = foldModel else { return false }
        let changed = model.collapseSubtree(atLine: line)
        guard changed > 0 else { return false }
        adoptFoldStateAndRedraw(model)
        return true
    }

    /// Whether the bound document has any foldable range at all.
    ///
    /// Menu validation reads this so Fold All / Unfold All disable for plain
    /// text (or a language with no fold metadata) instead of silently doing
    /// nothing. Like every other fold read it refreshes a stale model first.
    var hasFoldableRanges: Bool {
        refreshFoldModelIfStale()
        guard let model = foldModel else { return false }
        return !model.foldableRanges.isEmpty
    }

    /// Collapses every foldable range in the bound document.
    ///
    /// Routes through ``FoldModel/foldAll()`` and writes the resulting state
    /// back through ``DocumentModel/foldState`` exactly like a single fold
    /// toggle, so a session save sees the same collapsed set.
    ///
    /// - Returns: The number of ranges newly collapsed.
    @discardableResult
    func foldAll() -> Int {
        refreshFoldModelIfStale()
        guard var model = foldModel else { return 0 }
        let changed = model.foldAll()
        guard changed > 0 else { return 0 }
        adoptFoldStateAndRedraw(model)
        return changed
    }

    /// Expands every collapsed range in the bound document.
    ///
    /// - Returns: The number of ranges newly expanded.
    @discardableResult
    func unfoldAll() -> Int {
        refreshFoldModelIfStale()
        guard var model = foldModel else { return 0 }
        let changed = model.unfoldAll()
        guard changed > 0 else { return 0 }
        adoptFoldStateAndRedraw(model)
        return changed
    }

    /// Collapses the innermost fold containing the caret line of the selected
    /// document.
    ///
    /// - Returns: `true` when an expanded range was collapsed.
    @discardableResult
    func foldCurrentLevel() -> Bool {
        refreshFoldModelIfStale()
        guard var model = foldModel,
              model.foldCurrentLevel(selection: textView.selectedRange) else { return false }
        adoptFoldStateAndRedraw(model)
        return true
    }

    /// Expands the innermost fold containing the caret line of the selected
    /// document.
    ///
    /// - Returns: `true` when a collapsed range was expanded.
    @discardableResult
    func unfoldCurrentLevel() -> Bool {
        refreshFoldModelIfStale()
        guard var model = foldModel,
              model.unfoldCurrentLevel(selection: textView.selectedRange) else { return false }
        adoptFoldStateAndRedraw(model)
        return true
    }

    /// Collapses every fold at `depth` (1-based) in the bound document.
    ///
    /// - Returns: The number of ranges newly collapsed.
    @discardableResult
    func foldLevel(_ depth: Int) -> Int {
        refreshFoldModelIfStale()
        guard var model = foldModel else { return 0 }
        let changed = model.foldLevel(depth)
        guard changed > 0 else { return 0 }
        adoptFoldStateAndRedraw(model)
        return changed
    }

    /// Expands every fold at `depth` (1-based) in the bound document.
    ///
    /// - Returns: The number of ranges newly expanded.
    @discardableResult
    func unfoldLevel(_ depth: Int) -> Int {
        refreshFoldModelIfStale()
        guard var model = foldModel else { return 0 }
        let changed = model.unfoldLevel(depth)
        guard changed > 0 else { return 0 }
        adoptFoldStateAndRedraw(model)
        return changed
    }

    /// Expands every foldable range that contains `location`.
    ///
    /// Navigation uses this to make a target line visible under N++ fold
    /// semantics: expanding the ancestors of a position, rather than merely
    /// moving the caret, is what guarantees the destination is not left inside
    /// hidden text after Fold All. Ranges are removed outermost first (the
    /// model's order), so an outer fold is opened before any nested fold that
    /// also contains the target.
    ///
    /// The resulting state is written through `DocumentModel.foldState` by
    /// ``adoptFoldStateAndRedraw(_:)`` exactly like a gutter toggle or Fold All,
    /// and visibility is reapplied before the caller scrolls.
    ///
    /// - Returns: `true` when at least one collapsed range was expanded.
    @discardableResult
    func reveal(location: Int) -> Bool {
        refreshFoldModelIfStale()
        guard let document = boundDocument, var model = foldModel else { return false }

        // A target outside the buffer cannot be inside a fold. Clamping also
        // keeps a stale symbol offset from indexing past the current text.
        let length = (document.text as NSString).length
        let target = min(max(0, location), length)
        let containing = model.foldableRanges.filter {
            $0.location <= target && target < $0.upperBound
        }

        var expanded = false
        for fold in containing where model.unfold(fold) {
            expanded = true
        }
        guard expanded else { return false }

        adoptFoldStateAndRedraw(model)
        return true
    }

    /// Adopts a folded model, persists its state on the document, and repaints
    /// the fold margin and hidden content. Shared by every fold mutation so
    /// they cannot drift in what they write through or invalidate.
    func adoptFoldStateAndRedraw(_ model: FoldModel) {
        foldModel = model
        if let document = boundDocument {
            adoptFoldState(model.foldState, for: document)
        }
        applyFoldVisibility()
        ruler.needsDisplay = true
    }

    /// Records `state` as the live collapsed set for `document` and writes it
    /// through to `DocumentModel.foldState`, which is what the session save
    /// path stores. Keeping both in step here means tab switches and app
    /// restarts see the same folds.
    func adoptFoldState(_ state: FoldState, for document: DocumentModel) {
        foldStates[document.id] = state
        document.foldState = state
    }

    /// Rebuilds the fold model for the bound document's current text and
    /// grammar, preserving that document's collapsed ranges.
    func bindFolds(for document: DocumentModel?) {
        guard let document else {
            foldModel = nil
            foldModelBuiltRevision = nil
            applyFoldVisibility()
            return
        }
        // The first bind for this tab adopts the persisted projection. Later
        // binds keep the in-memory state: it is the newer of the two, because
        // toggles and edits write through to it immediately.
        if foldStates[document.id] == nil {
            foldStates[document.id] = document.foldState
        }
        rebuildFoldModel(for: document)
    }

    func rebuildFoldModel(for document: DocumentModel) {
        foldModelRebuildCount += 1
        foldModelBuiltRevision = document.textRevision
        guard let language = Language(rawValue: document.language),
              let definition = LexerDefinitions.definition(for: language) else {
            // Plain text (and any language without a definition) has nothing
            // structural to fold.
            foldModel = nil
            applyFoldVisibility()
            return
        }

        let state = foldStates[document.id] ?? document.foldState
        foldModel = FoldModel(text: document.text,
                              definition: definition,
                              foldState: state)
        applyFoldVisibility()
    }

    /// Recomputes foldable ranges after an edit, but only when the document's
    /// text actually changed since the last build and the gutter or a fold
    /// gesture actually needs them. Edits made while a fold is collapsed
    /// rebuild eagerly so the hidden ranges stay valid.
    func refreshFoldModelIfStale() {
        guard let document = boundDocument else { return }
        // The model is current when it was built for the document's present
        // text revision. A nil `foldModelBuiltRevision` means nothing has been
        // built for this binding, so the first access rebuilds even when the
        // revision is unchanged (e.g. plain text at revision 0, which
        // legitimately builds to nil). This is also the single guard that keeps
        // the nil path from recursing through applyFoldVisibility -> cached
        // model: once built, the recorded revision equals the document's, so
        // the getter returns the cached model without rebuilding.
        if let builtRevision = foldModelBuiltRevision,
           builtRevision == document.textRevision {
            return
        }
        rebuildFoldModel(for: document)
    }

    /// Coalesces the gutter's stale-model rebuild to the next run-loop turn.
    ///
    /// The gutter redraws (and therefore pulls markers) for every keystroke.
    /// Rebuilding the whole O(document) fold discovery inside that draw would
    /// run once per keystroke; deferring it means a burst of draws in one turn
    /// shares one rebuild, and the frame that triggered it keeps painting the
    /// previous markers instead of blocking on discovery. Fold gestures call
    /// ``refreshFoldModelIfStale()`` directly, so they stay immediate.
    func scheduleFoldModelRefreshIfNeeded() {
        guard let document = boundDocument,
              foldModelBuiltRevision != document.textRevision,
              !foldRebuildScheduled else { return }
        foldRebuildScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.foldRebuildScheduled = false
            guard let document = self.boundDocument,
                  self.foldModelBuiltRevision != document.textRevision else { return }
            self.refreshFoldModelIfStale()
            // The marker cache changed; repaint the margin that asked for it.
            self.ruler.needsDisplay = true
        }
    }

    /// Markers shared with the gutter. The draw path schedules a stale-model
    /// rebuild for the next run-loop turn and returns the current cache, so
    /// keystrokes never pay for fold discovery synchronously.
    func markersForGutter() -> [Int: FoldMarkerState] {
        scheduleFoldModelRefreshIfNeeded()
        return cachedFoldMarkers
    }

}
