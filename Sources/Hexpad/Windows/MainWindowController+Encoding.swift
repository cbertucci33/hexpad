import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canEncodeIn(_ encoding: String) -> Bool {
        guard let doc = tabStore.selectedDocument, !doc.isReadOnly,
              let path = doc.filePath else { return false }
        return FileManager.default.fileExists(atPath: path.path)
    }
    func canConvertTo(_ encoding: String) -> Bool {
        guard let doc = tabStore.selectedDocument, !doc.isReadOnly else { return false }
        return doc.canEncode(as: encoding)
    }
    func setEOL(_ eol: String) {
        guard let doc = tabStore.selectedDocument else { return }
        // "Convert to" line endings only retargets the next save: the LF-only
        // buffer is untouched, so there is no text notification to observe.
        // Refresh the dirty chrome explicitly, exactly like Convert to
        // encoding, or the tab dot, window edited flag and scheduled session
        // write would all miss the new pending conversion.
        doc.convertEOL(to: eol)
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"), object: nil)
        updateStatusBar()
    }
}
