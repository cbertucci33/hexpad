import AppKit
import HexpadKit

// MARK: - NSWindowDelegate

extension HexpadAppDelegate: NSWindowDelegate {
    /// Identifies the controller that owns `window`, if any.
    private func controller(for window: NSWindow) -> MainWindowController? {
        if window === mainWindow { return windowController }
        return extraWindowControllers.first { $0.mainWindow === window }
               ?? extraWindowControllers.first { $0.view.window === window }
    }

    /// Per-document Save / Don't Save / Cancel flow, matching the tab-close
    /// alert. Returns false when the user cancels or a write fails, aborting
    /// the close. Shared by an extra window's close and the primary's close
    /// while other windows remain: both strand their buffers if the close goes
    /// through unguarded.
    private func confirmClose(of controller: MainWindowController) -> Bool {
        let dirtyDocs = controller.allPanes.flatMap { $0.tabStore.documents }
            .filter { $0.unsavedChanges }
        for doc in dirtyDocs {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(doc.name)?"
            alert.informativeText = "You have unsaved changes to this document."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")

            let response = alert.runModal()
            guard Self.windowShouldCloseResolution(dirtyCount: 1,
                                                   response: response,
                                                   saveSucceeded: true) else {
                return false
            }
            switch response {
            case .alertFirstButtonReturn: // Save
                if doc.isUntitled {
                    let panel = NSSavePanel()
                    panel.title = "Save As"
                    panel.nameFieldStringValue = doc.name
                    guard panel.runModal() == .OK, let url = panel.url else { return false }
                    guard controller.saveDocument(doc, to: url) else { return false }
                } else {
                    guard controller.saveDocument(doc) else { return false }
                }
            case .alertSecondButtonReturn: // Don't Save
                break
            case .alertThirdButtonReturn: // Cancel
                return false
            default:
                return false
            }
        }
        return true
    }

    /// Closing a window with dirty documents prompts per document
    /// (Save / Don't Save / Cancel), matching the tab-close alert. Cancel
    /// aborts the close; Don't Save proceeds without writing to disk (the
    /// session still preserves the buffer). Save writes through before the
    /// close. windowWillClose then snapshots the merged session.
    ///
    /// The primary window runs the same flow whenever extra windows remain:
    /// the app keeps running, so nothing else would prompt or persist its
    /// buffers. When it is the last window, the termination path already
    /// prompts across every window; return true there to avoid a double prompt.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isClosingAdditionalWindowsForTest { return true }
        guard let controller = controller(for: sender) else { return true }
        if sender === mainWindow && extraWindowControllers.isEmpty { return true }
        return confirmClose(of: controller)
    }

    /// Closing any window persists the whole app's tabs before the window leaves
    /// the controller registry, so a second window's buffers are restored on the
    /// next launch instead of being dropped. Releases the controller's strong
    /// window reference so a closed additional window can deallocate (the window
    /// retains its content view controller, which would otherwise be a cycle).
    ///
    /// The primary is dropped the same way when extra windows remain, so menu
    /// validation cannot target its closed documents. As the last window it
    /// keeps its registry entry: applicationShouldTerminate still needs the
    /// controller to prompt before the app exits.
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let isPrimary = window === mainWindow
        let extraIndex = extraWindowControllers.firstIndex { $0.view.window === window }
        guard isPrimary || extraIndex != nil else { return }

        saveMergedSession()

        if let extraIndex {
            let closing = extraWindowControllers.remove(at: extraIndex)
            closing.releaseWindowReference()
        } else if !extraWindowControllers.isEmpty {
            let closing = windowController
            windowController = nil
            mainWindow = nil
            closing?.releaseWindowReference()
        }
    }
}
