import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func releaseWindowReference() {
        mainWindow = nil
    }
    func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.runModal()
    }
}
