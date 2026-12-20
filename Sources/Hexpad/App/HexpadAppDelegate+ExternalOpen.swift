import AppKit
import HexpadKit

extension HexpadAppDelegate {
    // MARK: - External open (Finder, `open`, drag onto dock icon)

    /// Files handed to us by Launch Services. Without this the bundle has no
    /// open handler, so `open -a Hexpad file.txt` fails with "cannot open
    /// files in the ... format" before our code ever runs.
    func application(_ application: NSApplication, open urls: [URL]) {
        openExternalFiles(urls)
    }

    /// Legacy single-file entry point. AppKit delivers files passed on the
    /// command line (including Launch Services cold launches) through this
    /// selector, sometimes before `applicationDidFinishLaunching` has built the
    /// launch window. Keep it distinct from `application(_:open urls:)`: AppKit
    /// may call both for one open, and the controller deduplicates reopens.
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        openExternalFiles([URL(fileURLWithPath: filename)])
        return true
    }

    /// The one path for files arriving from outside the app: Launch Services
    /// (Finder double-click, Open With, `open -a`) and the Services handler
    /// below both land here, then hand every path to the controller's standard
    /// `openFile(atPath:)` (dedupe, encoding detection, recents, tab creation).
    /// Adding a second door must never mean a second document-open mechanism.
    private func openExternalFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !didFinishLaunching {
            pendingExternalURLs.append(contentsOf: urls)
            return
        }
        // Ensure at least one window exists so a cold `open -a Hexpad x.py`
        // lands the file in a real editor rather than nowhere (app can launch
        // without windows when launched directly with files and no session).
        if windowController == nil {
            if extraWindowControllers.isEmpty {
                let window = MainWindow()
                mainWindow = window
                let controller = MainWindowController(window: window)
                window.contentViewController = controller
                window.delegate = self
                controller.recentFilesManager = recentFilesManager
                controller.applyPreferences()
                window.makeKeyAndOrderFront(nil)
                windowController = controller
            } else {
                // The primary closed while extras remain. Open into a window
                // that skips its own snapshots, so a revived primary cannot
                // overwrite the merged session with only its own tabs.
                newWindow()
            }
        }
        for url in urls {
            activeController?.openFile(atPath: url.path)
        }
        // The file tabs were added to the launch window; make sure that window
        // is frontmost so the opened document is what the user sees.
        activeController?.view.window?.makeKeyAndOrderFront(nil)
    }

    /// Replays files that arrived before `applicationDidFinishLaunching`.
    func drainPendingExternalURLs() {
        let urls = pendingExternalURLs
        pendingExternalURLs.removeAll()
        openExternalFiles(urls)
    }

    /// Opens the files named on the command line in the launch window,
    /// through the standard `openFile(atPath:)` path (dedupe, encoding
    /// detection, recents). After each file opens, `-ro` is applied to its
    /// document and `-l`/`-c` move the caret, clamped to the document.
    func openCommandLineFiles() {
        let options = Self.launchOptions
        guard !options.files.isEmpty, let controller = windowController else { return }
        for path in options.files {
            controller.openFile(atPath: path)
            guard let document = Self.commandLineDocument(in: controller, forPath: path) else { continue }
            if options.readOnly {
                document.setReadOnly(true)
            }
            if let line = options.line {
                revealCommandLinePosition(line: line, column: options.column,
                                           in: controller, document: document)
            }
        }
    }

    /// The open tab for a command-line path, matched on the standardized
    /// file URL so relative spellings resolve the way `openFile(atPath:)`
    /// resolved them. Searches both split groups, like the controller's
    /// own dedupe.
    private static func commandLineDocument(in controller: MainWindowController,
                                            forPath path: String) -> DocumentModel? {
        let documents = controller.allPanes.flatMap { $0.tabStore.documents }
        let requested = URL(fileURLWithPath: path).standardizedFileURL.path
        if let match = documents.first(where: { $0.filePath?.standardizedFileURL.path == requested }) {
            return match
        }
        // A relative path the URL layer did not absolutize: retry against
        // the process working directory before giving up.
        let expanded: String
        if path.hasPrefix("/") {
            expanded = path
        } else {
            expanded = (FileManager.default.currentDirectoryPath as NSString)
                .appendingPathComponent(path)
        }
        let expandedPath = URL(fileURLWithPath: expanded).standardizedFileURL.path
        return documents.first(where: { $0.filePath?.standardizedFileURL.path == expandedPath })
    }

    /// Moves the caret to the 1-based `line`/`column` in `document` and
    /// scrolls it into view, clamped to the document. Mirrors `revealLine`:
    /// the line clamps to the last line, the column to that line's length.
    /// Only runs when `document` is the controller's selected tab, since
    /// that is the buffer the editor is bound to.
    private func revealCommandLinePosition(line: Int, column: Int?,
                                           in controller: MainWindowController,
                                           document: DocumentModel) {
        guard controller.tabStore.selectedDocument === document,
              let editor = controller.editorTextView else { return }
        let text = editor.string
        let index = LineIndex(text)
        let clampedLine = min(max(line, 1), max(index.count, 1))
        let lineStart = GoToLineWindowController.lineStartRange(forLine: clampedLine, in: text).location
        // The line's own length excludes its trailing LF: the next line
        // starts one past it, and the last line runs to the end of the text.
        let lineEnd: Int
        if clampedLine < index.lineStarts.count {
            lineEnd = max(lineStart, index.lineStarts[clampedLine] - 1)
        } else {
            lineEnd = index.textLength
        }
        let columnOffset = max((column ?? 1) - 1, 0)
        let location = min(lineStart + columnOffset, lineEnd)
        let range = NSRange(location: location, length: 0)
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        controller.view.window?.makeFirstResponder(editor)
    }

    // MARK: - Services (Finder → Services → Open in Hexpad)

    /// NSServices provider entry point. The Info.plist entry generated from
    /// project.yml names `openInHexpad` in NSMessage, so AppKit calls this
    /// selector with the selected files on the pasteboard. The files take the
    /// same `openExternalFiles` path as Launch Services opens.
    @objc func openInHexpad(_ pasteboard: NSPasteboard,
                            userData: String,
                            error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let urls = Self.fileURLs(fromServicePasteboard: pasteboard)
        guard !urls.isEmpty else {
            error?.pointee = "No files to open." as NSString
            return
        }
        // A Services request can arrive while another app is frontmost; bring
        // the window that receives the new tabs forward.
        NSApp.activate(ignoringOtherApps: true)
        openExternalFiles(urls)
    }

    /// File URLs carried by a Services request. NSSendFileTypes normally
    /// delivers file URLs, but older senders put only the legacy
    /// NSFilenamesPboardType path list on the board.
    static func fileURLs(fromServicePasteboard pasteboard: NSPasteboard) -> [URL] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [NSURL],
           !urls.isEmpty {
            return urls.map { $0 as URL }
        }
        let legacyType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths = pasteboard.propertyList(forType: legacyType) as? [String] {
            return paths.map { URL(fileURLWithPath: $0) }
        }
        return []
    }
}
