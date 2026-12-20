import AppKit
import HexpadKit

/// Notepad++'s Edit > Copy to Clipboard variants. The raw value doubles as the
/// menu item tag, so one delegate action serves all five entries.
enum CopyPathVariant: Int, CaseIterable {
    case currentFullPath
    case currentFilename
    case currentDirectory
    case allFilenames
    case allPaths

    /// Current variants read the focused tab and are no-ops on an untitled
    /// buffer; All variants span every file-backed tab in the window.
    var isCurrent: Bool {
        switch self {
        case .currentFullPath, .currentFilename, .currentDirectory: return true
        case .allFilenames, .allPaths: return false
        }
    }
}

/// Builds the clipboard text for the Copy to Clipboard entries. Untitled
/// documents have no path, so they contribute nothing to the All variants and
/// make the Current variants return nil (the action then leaves the pasteboard
/// untouched).
enum CopyPathCollector {
    static func text(for variant: CopyPathVariant,
                     selected: DocumentModel?,
                     documents: [DocumentModel]) -> String? {
        switch variant {
        case .currentFullPath, .currentFilename, .currentDirectory:
            guard let url = selected?.filePath else { return nil }
            switch variant {
            case .currentFullPath: return url.path
            case .currentFilename: return url.lastPathComponent
            default: return url.deletingLastPathComponent().path
            }
        case .allFilenames, .allPaths:
            let urls = documents.compactMap(\.filePath)
            guard !urls.isEmpty else { return nil }
            return urls
                .map { variant == .allFilenames ? $0.lastPathComponent : $0.path }
                .joined(separator: "\n")
        }
    }
}
