import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func addNewTab() {
        let doc = DocumentModel(text: "",
                                encoding: preferences.defaultEncoding,
                                eolType: preferences.defaultEOL)
        // The preference is the default for a document that has no persisted
        // editor state of its own. Restored tabs keep the state the session
        // stored; this only seeds newly created buffers. The same applies to
        // the encoding and line endings chosen in Settings > Editor.
        doc.wordWrapEnabled = preferences.wordWrap
        tabStore.addDocument(doc)
        refreshTabBar()
        noteTabActivated()
        updateEditor()
        updateStatusBar()
        postTabSelectionDidChange()
    }
    func openFile() {
        let panel = NSOpenPanel()
        panel.title = "Open File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // Accept any file type so users can open documents of arbitrary kind.

        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFile(atURL: url)
    }
    func openFile(atPath path: String) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        let url = URL(fileURLWithPath: path)
        openFile(atURL: url)
    }
    func openFileAt(url: URL, revealing range: NSRange) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        openFile(atURL: url)
        guard let editor = editorContainer else { return }
        let length = (editor.textView.string as NSString).length
        guard range.location <= length else { return }
        let clamped = NSRange(location: range.location, length: min(range.length, length - range.location))
        editor.textView.setSelectedRange(clamped)
        editor.textView.scrollRangeToVisible(clamped)
        view.window?.makeFirstResponder(editor.textView)
    }
    func openFile(atURL url: URL) {
        // Dedupe: if a tab already shows this file, switch to that tab instead of
        // opening a second one. A dirty buffer keeps the user's unsaved edits;
        // a clean one may have changed on disk since it was opened, so reload it.
        if let existing = existingOpenDocument(forPath: url.path) {
            focusExistingOpenDocument(existing, at: url)
            return
        }

        do {
            let doc = try makeOpenedDocument(from: url)
            tabStore.addDocument(doc)
            refreshTabBar()
            updateEditor()
            updateStatusBar()
            recentFilesManager?.addRecent(url.path)
        } catch let error as OpenFileError {
            showError(error.message)
        } catch {
            showError("Failed to open file: \(error.localizedDescription)")
        }
    }

    private func focusExistingOpenDocument(_ existing: OpenDocumentLocation, at url: URL) {
        let existingDoc = existing.document
        var didReload = false
        if !existingDoc.unsavedChanges {
            switch reloadDocument(existingDoc, from: url) {
            case .reloaded:
                didReload = true
            case .unchanged:
                break
            case .failed(let reason):
                showError("Failed to reload \(existingDoc.name): \(reason)")
            }
        }
        focusGroup(existing.pane.group)
        selectTab(at: existing.index)
        if didReload {
            refreshTabBar()
            updateEditor(forceRebind: true)
            updateStatusBar()
        }
        recentFilesManager?.addRecent(url.path)
    }

    private enum OpenFileError: Error {
        case invalidEncoding(String)
        var message: String {
            switch self {
            case .invalidEncoding(let message): return message
            }
        }
    }

    private func makeOpenedDocument(from url: URL) throws -> DocumentModel {
        let data = try Data(contentsOf: url)
        let encoding = EncodingDetective.detect(data)
        guard let text = EncodingDetective.decodeForEditing(data, as: encoding) else {
            throw OpenFileError.invalidEncoding(
                "Failed to open file \(url.lastPathComponent): its bytes are not valid \(encoding).")
        }
        let finalLang = ContentSniffer.resolveLanguage(fileName: url.lastPathComponent, data: data)
        var resolvedName = finalLang.rawValue
        if finalLang == .plain,
           let udlName = UserDefineLangStore.languageName(forFileName: url.lastPathComponent) {
            resolvedName = udlName
        }

        let doc = DocumentModel(text: text, filePath: url, encoding: encoding)
        doc.keepsBOM = EncodingDetective.detectBOM(of: data) != nil
        doc.setLanguage(resolvedName)
        doc.wordWrapEnabled = preferences.wordWrap
        return doc
    }
    struct OpenDocumentLocation {
        let pane: TabGroupPane
        let index: Int
        let document: DocumentModel
    }

    func existingOpenDocument(forPath path: String) -> OpenDocumentLocation? {
        let panes = [activePane] + allPanes.filter { $0 !== activePane }
        for pane in panes {
            if let index = pane.tabStore.documents.firstIndex(where: { $0.filePath?.path == path }) {
                return OpenDocumentLocation(pane: pane, index: index, document: pane.tabStore.documents[index])
            }
        }
        return nil
    }
}
