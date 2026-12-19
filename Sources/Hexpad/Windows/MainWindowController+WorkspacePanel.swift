import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func isWorkspacePanelVisible() -> Bool {
        workspacePanelController?.window?.isVisible == true
    }
    func setWorkspacePanelControllerForTest(_ panel: WorkspacePanelController) {
        workspacePanelController = panel
    }
}
