import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func isFileMonitoring(_ doc: DocumentModel) -> Bool {
        fileMonitoringIDs.contains(doc.id)
    }
    func setFileMonitoring(_ monitoring: Bool, for doc: DocumentModel) {
        if monitoring {
            fileMonitoringIDs.insert(doc.id)
            if let path = doc.filePath?.path,
               let attrs = try? FileManager.default.attributesOfItem(atPath: path),
               let modDate = attrs[.modificationDate] as? Date {
                seenModDates[doc.id] = modDate
            }
        } else {
            fileMonitoringIDs.remove(doc.id)
        }
        if watchTimer != nil {
            startFileWatching()
        }
    }
    func currentWatchInterval() -> TimeInterval {
        fileMonitoringIDs.isEmpty ? 2.0 : 0.5
    }
    func startFileWatching() {
        stopFileWatching()
        let interval = currentWatchInterval()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.checkExternalChanges()
        }
        timer.tolerance = interval / 4
        watchTimer = timer
    }
    func stopFileWatching() {
        watchTimer?.invalidate()
        watchTimer = nil
    }
    func reloadDocument(
        _ doc: DocumentModel,
        from url: URL,
        registersUndo: Bool = true
    ) -> DiskReloadResult {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .failed("could not read the file: \(error.localizedDescription)")
        }
        // Same decode as openFile: the document's own encoding, with a leading
        // BOM stripped, so UTF-16/CP1252 files reload correctly.
        guard let text = EncodingDetective.decodeForEditing(data, as: doc.encoding) else {
            return .failed("its bytes are not valid \(doc.encoding).")
        }
        guard text != doc.text else { return .unchanged }
        doc.keepsBOM = EncodingDetective.detectBOM(of: data) != nil
        // Reload through the shared buffer: the visible editor updates
        // immediately and reloadText makes the on-disk text the clean
        // baseline in the same notification. The notice is synchronous, so
        // the flag hides this non-user edit from the change-history seam;
        // clearing the since-save log keeps the history's dirty view
        // consistent with the now-clean document.
        isReloadingDocument = true
        doc.reloadText(text, registersUndo: registersUndo)
        isReloadingDocument = false
        if !registersUndo {
            // A watcher-driven reload replaces the whole buffer, so undo
            // closures registered before it capture ranges (and text) from a
            // buffer that no longer exists. Applying one after the reload would
            // silently edit the new text at those stale offsets. The reload is
            // a new baseline: drop the old stack instead of leaving it live.
            doc.undoManager.removeAllActions()
        }
        changeHistories[doc.id]?.markSaved()
        return .reloaded
    }
    @discardableResult
    func reloadDocumentFromDisk(_ doc: DocumentModel) -> Bool {
        guard let url = doc.filePath else { return false }
        guard FileManager.default.fileExists(atPath: url.path) else {
            showError("The file no longer exists on disk.")
            return false
        }

        switch reloadDocument(doc, from: url) {
        case .reloaded:
            break
        case .unchanged:
            // The on-disk text already matches the buffer. After a confirmed
            // discard that still means dropping the dirty baseline.
            doc.setModified(false)
        case .failed(let reason):
            // The buffer was NOT replaced. Keep it dirty: clearing dirty here
            // would pretend the edits reached disk and a later save would
            // silently destroy them.
            showError("Failed to reload \(doc.name): \(reason)")
            return false
        }

        // The explicit reload supersedes this tick's external-change signal.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let modDate = attrs[.modificationDate] as? Date {
            seenModDates[doc.id] = modDate
        }

        refreshTabBar()
        updateEditor(forceRebind: true)
        updateStatusBar()
        return true
    }
    func checkExternalChanges() {
        for doc in allPanes.flatMap({ $0.tabStore.documents }) {
            guard let path = doc.filePath?.path else { continue }
            // One monitoring surface: the watcher follows every open file.
            // Tools > Monitor File only adds tail-follow semantics below; there
            // is no per-document opt-out that could strand a checkmarked toggle
            // between a watcher that refuses to reload and a save path that
            // silently overwrites an unseen disk edit.
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            guard let modDate = attrs?[.modificationDate] as? Date else { continue }

            // First sighting normally records the baseline, no reload. A
            // restored document is the exception: it carries the modification
            // date it was saved at, so comparing against that detects an edit
            // another program made while the app was closed. Without this the
            // current date became the baseline and the next save silently
            // overwrote that edit. New documents and old sessions without the
            // saved date keep the plain baseline behaviour.
            let previous = seenModDates[doc.id] ?? doc.savedModificationDate
            guard let previous else {
                seenModDates[doc.id] = modDate
                continue
            }
            guard modDate > previous else {
                // At (or behind) the baseline. Recording the current date
                // gives a restored document a baseline after this first look;
                // for an existing baseline it is the same date.
                seenModDates[doc.id] = modDate
                continue
            }

            if isFileMonitoring(doc) {
                // Tools > Monitor File: tail -f semantics. Suppress the
                // dirty-buffer conflict prompt and take the on-disk text
                // instead. Reloading a dirty buffer is deliberate here; the
                // reload is not an undo step (P-10) because appends repeat.
                let followsEnd = isViewportAtDocumentEnd(doc)
                let previousLength = (doc.text as NSString).length
                let previousSelection = tailSelection(of: doc)
                guard FileManager.default.fileExists(atPath: path) else { continue }
                switch reloadDocument(doc, from: URL(fileURLWithPath: path),
                                      registersUndo: false) {
                case .reloaded:
                    seenModDates[doc.id] = modDate
                    // P-09: an append must NOT force a rebind. The document
                    // owns the storage the bound editor is already showing, so
                    // the text is live; a forced bind rebuilt folds, bookmarks
                    // and hidden lines and recaptured/reapplied editor state on
                    // every 0.5 s tick. The model's change notice already
                    // re-highlights the active buffer, updates the function
                    // list, tab dots and window title, so only the parked
                    // caret/scroll needs correction here.
                    //
                    // `previousSelection` is nil when no pane has this document
                    // selected: nothing is on screen, so no editor is bound to
                    // it and there is nothing to rebind. The shared storage is
                    // current and the next bind adopts it.
                    if let previousSelection {
                        // Put the whole parked state back first (the setter
                        // clamps a shrunk buffer and keeps non-empty and
                        // multi-caret selections), then let the tail rule move
                        // a lone end-of-buffer caret forward.
                        restoreParkedCaret(doc, previousSelection: previousSelection)
                        if followsEnd {
                            followDocumentEnd(doc,
                                              previousLength: previousLength,
                                              previousSelection: previousSelection)
                        }
                    }
                case .unchanged:
                    seenModDates[doc.id] = modDate
                case .failed:
                    // As below: keep the old baseline so the next tick retries.
                    continue
                }
                continue
            }

            if doc.unsavedChanges {
                // Dirty buffer: keep the user's edits. setModified(true) used
                // to stand here, but it is a no-op once the document is
                // already dirty. Record the conflict explicitly instead and
                // refresh the chrome so the tab keeps showing its dirty state.
                // Move the baseline forward too, so the conflict is not
                // re-announced every tick.
                seenModDates[doc.id] = modDate
                doc.noteExternalChange()
                NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
                continue
            }
            guard FileManager.default.fileExists(atPath: path) else { continue }
            // Watcher-driven, not user-initiated: do not add a full-buffer
            // undo entry for a change the user did not make (P-10).
            switch reloadDocument(doc, from: URL(fileURLWithPath: path),
                                  registersUndo: false) {
            case .reloaded:
                seenModDates[doc.id] = modDate
                if allPanes.contains(where: { $0.tabStore.selectedDocument === doc }) {
                    updateEditor(forceRebind: true)
                }
            case .unchanged:
                seenModDates[doc.id] = modDate
            case .failed:
                // Leave the baseline at the previous date so a transient read
                // or decode failure is retried on the next tick. Never alert
                // from the watcher.
                continue
            }
        }
    }
    func isViewportAtDocumentEnd(_ doc: DocumentModel) -> Bool {
        guard let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc })
        else { return false }
        let textView = pane.editor.textView
        let scrollView = pane.editor.scrollView
        let clip = scrollView.contentView
        let contentBottom = documentContentBottom(of: textView,
                                                  viewportHeight: clip.bounds.height)
        guard contentBottom > clip.bounds.height else { return true }
        return scrollView.documentVisibleRect.maxY >= contentBottom - 4
    }
    func documentContentBottom(
        of textView: NSTextView,
        viewportHeight: CGFloat
    ) -> CGFloat {
        var bottom = textView.frame.maxY
        guard bottom <= viewportHeight + 4,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return bottom }
        let used = layoutManager.usedRect(for: container)
        bottom = max(bottom,
                     textView.textContainerOrigin.y
                        + used.maxY
                        + textView.textContainerInset.height)
        return bottom
    }
    func tailSelection(of doc: DocumentModel) -> MultiCaretState? {
        guard let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc }),
              pane.boundDocument === doc
        else { return nil }
        let state = pane.editor.multiCaretState
        guard state.count > 1 else {
            return MultiCaretState(caret: pane.editor.textView.selectedRange)
        }
        return state
    }
    func followDocumentEnd(
        _ doc: DocumentModel,
        previousLength: Int,
        previousSelection: MultiCaretState?
    ) {
        guard let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc }),
              pane.boundDocument === doc
        else { return }
        let textView = pane.editor.textView
        let length = (doc.text as NSString).length
        if let previousSelection,
           previousSelection.count == 1,
           let caret = previousSelection.primaryCaret,
           caret.length == 0,
           caret.location >= previousLength {
            textView.setSelectedRange(NSRange(location: length, length: 0))
        }
        textView.scrollRangeToVisible(NSRange(location: length, length: 0))
    }
    func restoreParkedCaret(_ doc: DocumentModel, previousSelection: MultiCaretState?) {
        guard let previousSelection,
              let pane = allPanes.first(where: { $0.tabStore.selectedDocument === doc }),
              pane.boundDocument === doc
        else { return }
        pane.editor.setMultiCaretState(previousSelection)
    }
}
