import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    /// Whether the Line Filter panel is on screen.
    var isLineFilterVisible: Bool {
        lineFilterController?.window?.isVisible ?? false
    }

    /// The filter has something to search only when a document is selected.
    func canShowLineFilter() -> Bool {
        tabStore.selectedDocument != nil
    }

    /// Search > Multi-Term Search… / Line Filter…. Both items open the same
    /// panel, which is reused while its controller stays alive.
    @objc func showLineFilter(_ sender: Any?) {
        guard canShowLineFilter() else { return }
        let controller = lineFilterController ?? makeLineFilterController()
        controller.update(document: tabStore.selectedDocument)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    /// Coalesces document updates during a typing burst, like the other
    /// panels. Does nothing while the panel is hidden.
    func scheduleLineFilterUpdate() {
        guard isLineFilterVisible else { return }
        lineFilterRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isLineFilterVisible else { return }
            self.refreshLineFilter()
        }
        lineFilterRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    /// Re-runs the open panel against the selected document right away.
    func refreshLineFilter() {
        guard isLineFilterVisible else { return }
        lineFilterController?.update(document: tabStore.selectedDocument)
    }

    func makeLineFilterController() -> LineFilterWindowController {
        let controller = LineFilterWindowController()
        controller.onSelectLine = { [weak self] line in
            self?.revealLineFilterLine(line)
        }
        lineFilterController = controller
        return controller
    }

    /// Moves the caret to `line` (1-based) and scrolls it into view. Clamped
    /// like the other line jumps, so a stale row cannot index past the buffer.
    private func revealLineFilterLine(_ line: Int) {
        guard let editor = editorContainer else { return }
        let index = editor.lineIndex ?? LineIndex(editor.textView.string)
        let clampedLine = min(max(line, 1), max(index.count, 1))
        let location = index.firstCharIndex(of: clampedLine)
        let range = NSRange(location: location, length: 0)
        // Open any collapsed ancestor fold first: otherwise the target line
        // would stay hidden after Fold All even though we scroll to it.
        editor.reveal(location: location)
        editor.textView.setSelectedRange(range)
        editor.textView.scrollRangeToVisible(range)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }
}
