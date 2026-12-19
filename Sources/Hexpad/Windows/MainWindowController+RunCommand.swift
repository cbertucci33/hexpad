import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func runCommandPanel() -> RunCommandWindowController {
        if let runCommandController { return runCommandController }

        let controller = RunCommandWindowController()
        // Resolved on every Run press against the tab that is selected then.
        controller.contextProvider = { [weak self] in
            self?.currentCommandContext() ?? ExternalCommandContext()
        }
        runCommandController = controller
        return controller
    }
    func currentCommandContext() -> ExternalCommandContext {
        guard let doc = tabStore.selectedDocument else { return ExternalCommandContext() }
        let caret = editorContainer?.textView.selectedRange.location ?? 0
        return RunCommandWindowController.context(for: doc, caretLocation: caret)
    }
    func canRunCommand() -> Bool {
        tabStore.selectedDocument != nil
    }
}
