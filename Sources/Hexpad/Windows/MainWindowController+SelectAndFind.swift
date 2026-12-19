import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func selectionSearchAnchor() -> NSRange? {
        guard let textView = editorTextView else { return nil }
        return SearchEngine.selectionSearchRange(text: textView.string,
                                                  selection: textView.selectedRange)
    }
    func selectionSearchTerm(_ anchor: NSRange, in textView: NSTextView) -> String {
        (textView.string as NSString).substring(with: anchor)
    }
    func performSelectAndFind(forward: Bool) {
        guard let find = findBar, let textView = editorTextView,
              let anchor = selectionSearchAnchor() else { return }
        find.selectAndFind(selectionSearchTerm(anchor, in: textView),
                           direction: forward ? .next : .previous,
                           anchor: anchor)
    }
    func performVolatileFind(forward: Bool) {
        guard let find = findBar, let textView = editorTextView,
              let anchor = selectionSearchAnchor() else { return }
        find.findVolatile(selectionSearchTerm(anchor, in: textView),
                          direction: forward ? .next : .previous,
                          anchor: anchor)
    }
}
