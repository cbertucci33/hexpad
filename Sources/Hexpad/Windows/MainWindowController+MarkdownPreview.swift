import AppKit
import HexpadKit

extension MainWindowController {
    /// Whether the Markdown preview panel is on screen.
    var isMarkdownPreviewVisible: Bool {
        markdownPreviewController?.window?.isVisible ?? false
    }

    /// The preview only has content for a Markdown document.
    func canPreviewMarkdown() -> Bool {
        guard let document = tabStore.selectedDocument else { return false }
        return Language(rawValue: document.language) == .markdown
    }

    /// View > Preview Markdown. Nil-targeted, so this is both the action and
    /// the checked state (through `validateMenuItem`).
    @objc func toggleMarkdownPreview(_ sender: Any?) {
        if isMarkdownPreviewVisible {
            markdownPreviewRefreshWorkItem?.cancel()
            markdownPreviewRefreshWorkItem = nil
            markdownPreviewController?.closePanel()
            return
        }

        let controller = markdownPreviewController ?? MarkdownPreviewWindowController()
        markdownPreviewController = controller
        controller.update(document: tabStore.selectedDocument)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    /// Coalesces preview rebuilds during a typing burst, like the Function
    /// List. Does nothing while the panel is hidden.
    func scheduleMarkdownPreviewUpdate() {
        guard isMarkdownPreviewVisible else { return }
        markdownPreviewRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isMarkdownPreviewVisible else { return }
            self.refreshMarkdownPreview()
        }
        markdownPreviewRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    /// Re-renders the selected document in the open preview right away.
    func refreshMarkdownPreview() {
        markdownPreviewRefreshWorkItem?.cancel()
        markdownPreviewRefreshWorkItem = nil
        guard isMarkdownPreviewVisible else { return }
        markdownPreviewController?.update(document: tabStore.selectedDocument)
    }
}
