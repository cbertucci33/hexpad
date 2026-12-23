import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    /// Collects the internal diagnostics for one document.
    ///
    /// Delimited text is checked by the CSV validator (with the matching
    /// delimiter), TOML by its validator, and everything else reports nothing.
    /// Gutter marks and the external linter hook consume this list later.
    func computeDiagnostics(for document: DocumentModel?) -> [Diagnostic] {
        guard let document else { return [] }
        let pathExtension = document.filePath?.pathExtension.lowercased() ?? ""
        if pathExtension == "csv" || pathExtension == "tsv" {
            return CSVValidator.validate(document.text,
                                         delimiter: pathExtension == "tsv" ? "\t" : ",")
        }
        if document.language == Language.toml.rawValue {
            return TOMLValidator.validate(document.text)
        }
        return []
    }

    /// Recomputes and publishes the selected document's diagnostics.
    func refreshDiagnostics() {
        documentDiagnostics = DiagnosticsModel.normalize(computeDiagnostics(for: tabStore.selectedDocument))
        statusBar?.diagnosticsCount = documentDiagnostics.count
    }

    /// Coalesces a typing burst into one diagnostics pass, like the other
    /// debounced panels. The work item is cancelled and recreated so the
    /// latest edit restarts the 300 ms window.
    func scheduleDiagnosticsUpdate() {
        diagnosticsRefreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.refreshDiagnostics()
        }
        diagnosticsRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }
}
