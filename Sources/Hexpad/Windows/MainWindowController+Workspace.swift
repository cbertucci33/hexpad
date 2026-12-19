import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func openFolderAsWorkspace() {
        let panel = NSOpenPanel()
        panel.title = "Open Folder as Workspace"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let workspace: WorkspacePanelController
        if let existing = workspacePanelController {
            existing.update(rootURL: url)
            workspace = existing
        } else {
            let created = WorkspacePanelController(rootURL: url)
            created.onOpenFile = { [weak self] path in
                guard let self else { return }
                self.openFile(atPath: path)
                self.view.window?.makeKeyAndOrderFront(nil)
            }
            workspacePanelController = created
            workspace = created
        }
        workspace.showWindow(nil)
        workspace.window?.makeKeyAndOrderFront(nil)
    }
    func ensureWorkspacePanel() -> WorkspacePanelController {
        if let existing = workspacePanelController {
            return existing
        }
        let created = WorkspacePanelController(
            rootURL: URL(fileURLWithPath: NSHomeDirectory()),
            performInitialScan: false
        )
        created.onOpenFile = { [weak self] path in
            guard let self else { return }
            self.openFile(atPath: path)
            self.view.window?.makeKeyAndOrderFront(nil)
        }
        workspacePanelController = created
        return created
    }
}
