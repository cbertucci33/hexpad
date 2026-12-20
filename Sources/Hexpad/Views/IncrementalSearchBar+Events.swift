import AppKit
import HexpadKit

extension IncrementalSearchBar {

    // MARK: - Toggles

    @objc func matchCaseToggled() {
        performSearch()
    }

    @objc func highlightAllToggled() {
        guard let textView = editorRef?.textView else { return }
        if highlightAllButton.state == .on {
            // Re-run to repaint highlights for the current match list.
            applyHighlights(in: textView)
        } else {
            clearHighlights()
        }
    }

    @objc func countToggled() {
        updateCounter()
    }

    // MARK: - Focus / tab lifecycle

    /// Watches the focused editor's clip view the standard AppKit way: the clip
    /// posts bounds changes, and each one means `visibleRect` moved. Updates are
    /// coalesced to one run-loop turn so a trackpad flick does not repaint per
    /// pixel.
    func startObservingViewport() {
        stopObservingViewport()
        guard let clip = editorRef?.scrollView.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true

        let center = NotificationCenter.default
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            viewportObservers.append(center.addObserver(
                forName: name,
                object: clip,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleViewportHighlightRefresh()
            })
        }
    }

    func stopObservingViewport() {
        viewportObservers.forEach { NotificationCenter.default.removeObserver($0) }
        viewportObservers.removeAll()
        pendingHighlightRefresh = false
    }

    private func scheduleViewportHighlightRefresh() {
        guard isVisible, !pendingHighlightRefresh,
              highlightAllButton?.state == .on, !matches.isEmpty else { return }
        pendingHighlightRefresh = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingHighlightRefresh = false
            self.refreshHighlightsForVisibleBand()
        }
    }

    /// Watches the focused buffer for text changes. The bar's match list is a
    /// snapshot of ranges, so an edit can shift every entry; comparing the
    /// document's monotonic revision invalidates it without scanning the text.
    func startObservingDocumentChanges() {
        guard documentChangeObserver == nil else { return }
        documentChangeObserver = NotificationCenter.default.addObserver(
            forName: DocumentModel.textDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  self.isVisible,
                  let doc = notification.object as? DocumentModel,
                  doc.textStorage === self.editorRef?.textView.textStorage,
                  doc.textRevision != self.matchesRevision else { return }
            self.matchesRevision = doc.textRevision
            // Rebuild without moving the caret: the user is mid-edit. Large
            // buffers use the same debounce as FindBar so typing stays cheap.
            self.performSearch(select: false, debounce: true)
        }
    }

    func stopObservingDocumentChanges() {
        if let observer = documentChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        documentChangeObserver = nil
    }

    func startObservingTabSelection() {
        guard tabSelectionObserver == nil else { return }
        tabSelectionObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isVisible else { return }
            self.hide()
        }
    }

    func stopObservingTabSelection() {
        if let observer = tabSelectionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        tabSelectionObserver = nil
    }

    // MARK: - Field events

    func controlTextDidChange(_ obj: Notification) {
        performSearch(debounce: true)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard isVisible, !isHiding, !isHandlingCommand else { return }
        hide()
    }

    func control(_ control: NSControl, textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            isHandlingCommand = true
            defer { isHandlingCommand = false }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                findPrevious()
            } else {
                findNext()
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            isHandlingCommand = true
            defer { isHandlingCommand = false }
            hide()
            return true
        }
        return false
    }

    override func cancelOperation(_ sender: Any?) {
        hide()
    }

    override func keyDown(with event: NSEvent) {
        // F3 (and Shift+F3) navigate matches while the bar has focus.
        if event.keyCode == 99 { // F3
            if event.modifierFlags.contains(.shift) { findPrevious() } else { findNext() }
            return
        }
        switch event.characters ?? "" {
        case "\r":
            if event.modifierFlags.contains(.shift) { findPrevious() } else { findNext() }
        case "\u{001B}":
            hide()
        default:
            super.keyDown(with: event)
        }
    }

    @objc func findNextAction() { findNext() }
    @objc func findPreviousAction() { findPrevious() }
    @objc func closeAction() { hide() }
}
