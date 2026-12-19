import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func columnEditorDialog() -> ColumnEditorDialog {
        if let columnEditorPanelController { return columnEditorPanelController }
        let dialog = ColumnEditorDialog()
        dialog.onApply = { [weak self] parameters in
            self?.focusedEditor?.applyColumnEditor(text: parameters.textValue,
                                                   numbers: parameters.numbers)
        }
        columnEditorPanelController = dialog
        return dialog
    }
    func canShowColumnEditor() -> Bool {
        guard let doc = tabStore.selectedDocument, !doc.isReadOnly else { return false }
        return focusedEditor?.hasColumnSelection ?? false
    }
}
