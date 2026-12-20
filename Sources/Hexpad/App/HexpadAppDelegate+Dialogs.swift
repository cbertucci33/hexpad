import AppKit
import HexpadKit

extension HexpadAppDelegate {
    // MARK: - Find in Files
    /// Resolves the range dialog's target when Apply runs, not when the dialog
    /// was opened: the key window first, then the most recent editor window,
    /// then the documented primary/active fallback.
    private func rangeDialogTargetController() -> MainWindowController? {
        if let controller = NSApp.keyWindow?.contentViewController as? MainWindowController {
            return controller
        }
        return lastRangeDialogController ?? activeController
    }

    /// Search > Find Characters in Range… (N++ parity). Selects every char
    /// whose code point falls in the typed range, via the editor's standard
    /// multi-caret state.
    @objc func findCharactersInRange(_ sender: Any?) {
        guard let controller = activeController,
              controller.tabStore.selectedDocument != nil,
              controller.editorTextView != nil else { return }

        if rangeDialogKeyObserver == nil {
            rangeDialogKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
            ) { [weak self] notification in
                guard let window = notification.object as? NSWindow,
                      let controller = window.contentViewController as? MainWindowController
                else { return }
                self?.lastRangeDialogController = controller
            }
        }
        // Seed with the window the dialog is opening over; later key-window
        // changes update it, so Apply follows the user's current window.
        lastRangeDialogController = controller

        let dialog = findCharactersInRangeController ?? {
            let made = FindCharactersInRangeWindowController()
            // The dialog is reused across windows. Resolve both the buffer and
            // the receiving editor at Apply time, so a dialog opened from one
            // window never applies to that window after another gains focus.
            made.textProvider = { [weak self] in
                self?.rangeDialogTargetController()?.editorTextView?.string ?? ""
            }
            made.onApply = { [weak self] ranges in
                guard let self, let controller = self.rangeDialogTargetController(),
                      !ranges.isEmpty else { return }
                controller.editorContainer?.setMultiCaretState(MultiCaretState(carets: ranges),
                                                                scrollPrimary: true)
            }
            findCharactersInRangeController = made
            return made
        }()
        dialog.showWindow(nil)
        dialog.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func findInFiles() {
        if findInFilesController == nil {
            let controller = FindInFilesWindowController()
            controller.onOpenMatch = { [weak self] url, range in
                self?.activeController?.openFileAt(url: url, revealing: range)
            }
            findInFilesController = controller
        }
        findInFilesController?.showWindow(nil)
        findInFilesController?.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Go to Line

    /// Search > Go to.... Opens (or reuses) the small line-number dialog for
    /// the focused document, seeded with the caret's current line and column.
    /// The dialog only collects the number; `revealLine` performs the jump.
    @objc func goToLine(_ sender: Any?) {
        guard let controller = activeController,
              let document = controller.tabStore.selectedDocument,
              let editor = controller.editorTextView else { return }

        let dialog = goToLineController ?? {
            let made = GoToLineWindowController()
            made.onGoToLine = { [weak self] line in self?.revealLine(line) }
            goToLineController = made
            return made
        }()
        dialog.show(for: document, at: editor.selectedRange.location)
    }

    /// Moves the focused editor's caret to the start of 1-based `line` and
    /// scrolls it into view. Shared by the Go to Line dialog's OK path and
    /// exposed for app tests. Mirrors `openFileAt(url:revealing:)`'s selection
    /// seam so the caret/status-bar sync chain sees the same change.
    func revealLine(_ line: Int) {
        guard let controller = activeController,
              let document = controller.tabStore.selectedDocument,
              let editor = controller.editorTextView else { return }
        let range = GoToLineWindowController.lineStartRange(forLine: line, in: document.text)
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        controller.view.window?.makeFirstResponder(editor)
    }

    @objc func setLanguage(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String {
            activeController?.setLanguage(named: name)
            return
        }
        let langs = Language.allCases
        guard sender.tag >= 0, sender.tag < langs.count else { return }
        activeController?.setLanguage(langs[sender.tag])
    }

    // MARK: - Open Recent

    @objc func openRecentFile(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        activeController?.openFile(atPath: path)
    }

    /// Reopen the newest recent entry that is not currently open.
    @objc func restoreRecentClosedFile() {
        guard let controller = activeController else { return }
        let openPaths = Set(controller.tabStore.documents.compactMap { $0.filePath?.path })
        guard let url = recentFilesManager.mostRecentClosedFile(openPaths: openPaths) else { return }
        controller.openFile(atPath: url.path)
    }

    /// Reopen every recent file. The controller's dedupe-on-reopen behavior
    /// focuses an already-open tab instead of opening a second one.
    @objc func openAllRecentFiles() {
        guard let controller = activeController else { return }
        for path in recentFilesManager.recents {
            controller.openFile(atPath: path)
        }
    }

    /// Clear the list and rebuild the submenu in place. The submenu is on
    /// screen while this runs, so menuNeedsUpdate will not fire again for it.
    @objc func emptyRecentFilesList() {
        recentFilesManager.removeAll()
        if let openRecentMenu {
            menuNeedsUpdate(openRecentMenu)
        }
    }
}
