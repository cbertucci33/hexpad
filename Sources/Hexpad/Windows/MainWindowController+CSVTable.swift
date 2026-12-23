import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    var isCSVTableVisible: Bool {
        csvTableController?.window?.isVisible ?? false
    }

    func canShowCSVTable() -> Bool {
        guard let document = tabStore.selectedDocument,
              let filePath = document.filePath else { return false }
        let pathExtension = filePath.pathExtension.lowercased()
        return pathExtension == "csv" || pathExtension == "tsv"
    }

    @objc func toggleCSVTable(_ sender: Any?) {
        guard canShowCSVTable() else { return }

        if isCSVTableVisible {
            csvTableController?.closePanel()
            return
        }

        let controller = csvTableController ?? makeCSVTableController()
        controller.update(document: tabStore.selectedDocument)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func scheduleCSVTableUpdate() {
        guard isCSVTableVisible else { return }
        csvTableRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isCSVTableVisible else { return }
            self.refreshCSVTable()
        }
        csvTableRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    func refreshCSVTable() {
        guard isCSVTableVisible else { return }
        csvTableController?.update(document: tabStore.selectedDocument)
    }

    func makeCSVTableController() -> CSVTableWindowController {
        let controller = CSVTableWindowController()
        controller.onSelectLine = { [weak self] line in
            self?.revealCSVLine(line)
        }
        csvTableController = controller
        return controller
    }

    private func revealCSVLine(_ line: Int) {
        guard let editor = editorContainer else { return }
        let index = editor.lineIndex ?? LineIndex(editor.textView.string)
        let clampedLine = min(max(line, 1), max(index.count, 1))
        let location = index.firstCharIndex(of: clampedLine)
        let range = NSRange(location: location, length: 0)
        // Open any collapsed ancestor fold first: otherwise the target line
        // would stay hidden after Fold All even though we scroll to it.
        editor.reveal(location: location)
        editor.textView.setSelectedRange(range)
        editor.textView.scrollRangeToVisible(range)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(editor.textView)
    }
}
