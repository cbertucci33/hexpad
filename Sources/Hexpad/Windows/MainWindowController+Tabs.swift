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
        // a clean one may have changed on disk since it was opened, so reload it
        // through the same path the external-change watcher uses before focusing.
        // Both split groups are searched: two DocumentModels for one path would
        // be two independent buffers and undo stacks for the same file.
        if let existing = existingOpenDocument(forPath: url.path) {
            let existingDoc = existing.document
            var didReload = false
            if !existingDoc.unsavedChanges {
                switch reloadDocument(existingDoc, from: url) {
                case .reloaded:
                    didReload = true
                case .unchanged:
                    break
                case .failed(let reason):
                    // The buffer was not replaced. Keep it as-is (and keep its
                    // clean baseline honest) instead of pretending the disk
                    // text was loaded.
                    showError("Failed to reload \(existingDoc.name): \(reason)")
                }
            }
            // Focus the owning group before selecting: all tab commands act on
            // the focused store, and the match may live in the other group.
            focusGroup(existing.pane.group)
            selectTab(at: existing.index)
            if didReload {
                // The reload swapped the buffer, so force the chrome to re-read
                // the new text even when the tab was already selected (selectTab
                // early-returns in that case and would skip the refresh).
                refreshTabBar()
                updateEditor(forceRebind: true)
                updateStatusBar()
            }
            recentFilesManager?.addRecent(url.path)
            return
        }

        do {
            let data = try Data(contentsOf: url)
            let encoding = EncodingDetective.detect(data)
            // Strip a leading BOM before decoding: String(data:encoding:) with
            // an explicit UTF-16LE decoder keeps U+FEFF in the buffer, which
            // showed up as a stray character at position 0.
            guard let text = EncodingDetective.decodeForEditing(data, as: encoding) else {
                // Opening a blank buffer backed by the real path would destroy
                // the file on the next save: refuse the open instead.
                showError("Failed to open file \(url.lastPathComponent): its bytes are not valid \(encoding).")
                return
            }
            // A recognized extension always wins; only unknown/plain-text
            // files are sniffed, so opening modern-language sources never
            // triggers a spurious Language Mismatch prompt.
            let finalLang = ContentSniffer.resolveLanguage(
                fileName: url.lastPathComponent,
                data: data
            )
            var resolvedName = finalLang.rawValue
            if finalLang == .plain,
               let udlName = UserDefineLangStore.languageName(forFileName: url.lastPathComponent) {
                resolvedName = udlName
            }

            let doc = DocumentModel(text: text, filePath: url, encoding: encoding)
            doc.keepsBOM = EncodingDetective.detectBOM(of: data) != nil
            doc.setLanguage(resolvedName)
            // A file opened now is a new tab: the word-wrap preference is its
            // default. A restored session keeps the per-document value.
            doc.wordWrapEnabled = preferences.wordWrap
            tabStore.addDocument(doc)
            refreshTabBar()
            updateEditor()
            updateStatusBar()
            recentFilesManager?.addRecent(url.path)
        } catch {
            showError("Failed to open file: \(error.localizedDescription)")
        }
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
