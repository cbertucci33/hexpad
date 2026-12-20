import AppKit
import HexpadKit

extension MinimapView {

    // MARK: - Model cache

    /// Rebuilds the cached model immediately. The editor container's initial
    /// bind and tests use this; ordinary text edits go through the coalesced
    /// ``scheduleModelRebuild()`` path and update only the edited line band.
    func rebuildModelNow() {
        rebuildModelNow(full: false)
    }

    /// Builds the model if it has never been built. This is the lazy path used
    /// by diagnostics (and tests) so a hidden map can still be inspected
    /// without paying for a model at bind time.
    func ensureModelBuilt() {
        guard cachedLineModel == nil, document != nil else { return }
        rebuildModelNow(full: true)
    }

    func rebuildModelNow(full: Bool) {
        pendingRebuild?.cancel()
        pendingRebuild = nil
        modelNeedsRebuild = false

        guard let document else {
            pendingEditBand = nil
            if cachedLineModel != nil {
                cachedLineModel = nil
                overlayRectsAreCurrent = false
                needsDisplay = true
            }
            return
        }

        let language = Language(rawValue: document.language) ?? .plain
        let text = document.text
        let band = pendingEditBand
        pendingEditBand = nil

        let model: MinimapLineModel
        if !full, let band, let cached = cachedLineModel, cached.language == language {
            // Only the rows intersecting the edited band are re-tokenized; the
            // rest of the cached model is preserved (with later rows shifted
            // when the edit added or removed lines).
            model = MinimapLineModel.updated(cached,
                                             text: text,
                                             language: language,
                                             band: band)
        } else {
            model = MinimapLineModel.compute(text: text, language: language)
        }

        // Equality is the "visible change" test: if the rows are identical the
        // cached model is already correct and no repaint is needed.
        guard model != cachedLineModel else { return }
        cachedLineModel = model
        overlayRectsAreCurrent = false
        needsDisplay = true
    }

    /// Coalesces a burst of keystrokes into one model rebuild on the next
    /// run-loop turn. Attribute-only edits never reach this path.
    ///
    /// While the map is hidden this only records that the model is stale; the
    /// band merge, array copies and model comparison are deferred until the
    /// map is shown.
    func scheduleModelRebuild() {
        modelNeedsRebuild = true
        guard isDocumentMapVisible else {
            pendingRebuild?.cancel()
            pendingRebuild = nil
            return
        }
        guard pendingRebuild == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRebuild = nil
            guard self.isDocumentMapVisible else { return }
            self.rebuildModelNow()
        }
        pendingRebuild = work
        DispatchQueue.main.async(execute: work)
    }

    func storageDidEdit(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage,
              storage === document?.textStorage,
              storage.editedMask.contains(.editedCharacters) else { return }

        // A hidden map with no built model has nothing to keep in step: record
        // only staleness and defer the line-band mapping until it is shown.
        // (A model built by a diagnostic while hidden is still updated so the
        // next inspection is incremental, matching the old behaviour.)
        guard isDocumentMapVisible || cachedLineModel != nil else {
            pendingEditBand = nil
            scheduleModelRebuild()
            return
        }

        let editedRange = storage.editedRange
        let insertedLength = editedRange.length
        let replacedLength = max(0, insertedLength - storage.changeInLength)
        recordEdit(location: editedRange.location,
                   replacedLength: replacedLength,
                   insertedLength: insertedLength)
        scheduleModelRebuild()
    }

    /// Merges an edit into the pending band in post-edit coordinates.
    ///
    /// The band is kept line-aligned with one line of context on each side so
    /// a line join/split and a token on the band boundary are recomputed too.
    /// Earlier edits are shifted when a later one lands before them, which is
    /// exactly the order multi-caret replacements arrive in.
    private func recordEdit(location: Int,
                            replacedLength: Int,
                            insertedLength: Int) {
        guard let document else {
            pendingEditBand = nil
            return
        }

        let text = document.text as NSString
        let editEnd = location + insertedLength
        let oldEditEnd = location + replacedLength
        let delta = insertedLength - replacedLength

        let merged: NSRange
        if let existing = pendingEditBand {
            var start = existing.location
            var end = NSMaxRange(existing)
            if end <= location {
                // The earlier band is entirely before this edit.
            } else if start >= oldEditEnd {
                // The earlier band is entirely after this edit and shifts.
                start += delta
                end += delta
            } else {
                // Overlap: map the earlier band's endpoints across the edit.
                let mappedStart = start <= location ? start : location
                let mappedEnd = end >= oldEditEnd ? end + delta : editEnd
                start = mappedStart
                end = mappedEnd
            }
            start = min(start, location)
            end = max(end, editEnd)
            merged = NSRange(location: start, length: max(0, end - start))
        } else {
            merged = NSRange(location: location, length: insertedLength)
        }

        pendingEditBand = TokenStore.lineRange(containing: merged,
                                               in: text,
                                               margin: 1)
    }
}
