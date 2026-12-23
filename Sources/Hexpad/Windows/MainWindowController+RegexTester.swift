import AppKit
import Foundation

extension MainWindowController {

    /// The Regex Tester is always available; it operates on its own sample text.
    func canShowRegexTester() -> Bool { true }

    @objc func showRegexTester(_ sender: Any?) {
        let controller = regexTesterController ?? makeRegexTesterController()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private func makeRegexTesterController() -> RegexTesterWindowController {
        let controller = RegexTesterWindowController()
        regexTesterController = controller
        return controller
    }
}
