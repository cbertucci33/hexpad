import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canApplyTabColor() -> Bool {
        tabStore.selectedDocument != nil
    }
    func canRemoveTabColor() -> Bool {
        tabStore.selectedDocument?.tabColorIndex != nil
    }
    func toggleWordWrap() {
        performCommand(identifier: "toggle-word-wrap")
    }
}
