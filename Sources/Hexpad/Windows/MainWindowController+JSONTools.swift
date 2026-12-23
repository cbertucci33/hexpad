import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    @objc func validateJSONDocument(_ sender: Any?) {
        guard let editor = editorContainer,
              let doc = tabStore.selectedDocument else {
            return
        }
        let source = jsonValidationSource(text: doc.text, selection: editor.textView.selectedRange)
        if let error = JSONTools.validate(source) {
            showError(jsonValidationMessage(for: error))
            return
        }
        let alert = NSAlert()
        alert.messageText = "Valid JSON"
        alert.informativeText = "The document contains valid JSON."
        alert.alertStyle = .informational
        alert.runModal()
    }

    private func jsonValidationSource(text: String, selection: NSRange) -> String {
        let sourceText = text as NSString
        let length = sourceText.length
        guard selection.location != NSNotFound,
              selection.location >= 0,
              selection.length > 0,
              selection.location <= length,
              selection.length <= length - selection.location else {
            return text
        }
        return sourceText.substring(with: selection)
    }

    private func jsonValidationMessage(for error: JSONTools.JSONValidationError) -> String {
        if let line = error.line, let column = error.column {
            return "Invalid JSON at line \(line), column \(column): \(error.message)"
        }
        return "Invalid JSON: \(error.message)"
    }
}
