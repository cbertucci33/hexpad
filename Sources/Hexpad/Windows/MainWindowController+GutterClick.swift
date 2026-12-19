import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func selectCharacter(_ charIndex: Int, anchorCharIndex: Int? = nil) {
        guard let editor = editorContainer else { return }
        // The container caches one LineIndex per document revision, so a drag
        // event converts offsets to lines in O(log lines) instead of scanning
        // the whole buffer for the anchor, the target, and both line starts.
        let index = editor.lineIndex
        let textLength = index?.textLength ?? (editor.textView.string as NSString).length
        let clamped = min(max(0, charIndex), textLength)

        // A press on line L selects line L; dragging to line M widens the
        // selection to cover every full line from the earlier to the later one.
        let anchor = anchorCharIndex.map { min(max(0, $0), textLength) }
        // Only the fallback (no storage) path reads the buffer.
        let fallbackText = index == nil ? editor.textView.string : ""
        func line(of offset: Int) -> Int {
            if let index { return index.line(of: offset) }
            return GutterGeometry.logicalLine(of: offset, in: fallbackText)
        }
        func firstCharIndex(of line: Int) -> Int {
            if let index { return index.firstCharIndex(of: line) }
            return GutterGeometry.firstCharIndex(of: line, in: fallbackText)
        }
        let anchorLine = anchor.map { line(of: $0) }
        let targetLine = line(of: clamped)
        let firstLine: Int
        let lastLine: Int
        if let anchorLine, anchorLine != targetLine {
            firstLine = min(anchorLine, targetLine)
            lastLine = max(anchorLine, targetLine)
        } else {
            firstLine = targetLine
            lastLine = targetLine
        }

        // Full logical lines: start of the first line through the start of the
        // line after the last one, which lands just past the final newline.
        let selectionStart = firstCharIndex(of: firstLine)
        let nextLineStart = firstCharIndex(of: lastLine + 1)
        let selectionEnd = min(nextLineStart, textLength)
        let selRange = NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart))

        editor.textView.setSelectedRange(selRange)
        editor.textView.scrollRangeToVisible(selRange)
    }
}
