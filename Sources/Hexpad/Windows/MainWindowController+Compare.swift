import AppKit
import Foundation

extension MainWindowController {
    var isCompareVisible: Bool {
        compareWindowController?.window?.isVisible ?? false
    }

    func canCompareDocument() -> Bool {
        tabStore.selectedDocument != nil
    }

    @objc func compareWithFile(_ sender: Any?) {
        guard canCompareDocument() else { return }

        let panel = NSOpenPanel()
        panel.title = "Compare Files"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let fileText: String
        do {
            fileText = try String(contentsOf: url, encoding: .utf8)
        } catch {
            showError("Could not read file as UTF-8.")
            return
        }

        let controller = compareWindowController ?? CompareWindowController()
        compareWindowController = controller
        let currentText = tabStore.selectedDocument?.text ?? ""
        controller.compare(old: fileText, new: currentText)
        controller.showWindow(nil)
    }
}
