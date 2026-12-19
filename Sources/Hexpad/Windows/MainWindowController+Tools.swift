import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canInsertToolOutput() -> Bool {
        tabStore.selectedDocument != nil
    }
}
