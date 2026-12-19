import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    // MARK: - Call tips

    func callTipPopup() -> CallTipPopupController {
        if let existing = callTipPopupController { return existing }
        let popup = CallTipPopupController()
        callTipPopupController = popup
        return popup
    }

    /// Hides the call tip and clears its transient state.
    func dismissCallTip() {
        callTipSignatures = []
        callTipSelectedIndex = 0
        callTipAnchorRange = NSRange(location: NSNotFound, length: 0)
        callTipPopupController?.dismiss()
    }

    func enclosingOpenParenIndex(before caret: Int, in text: NSString) -> Int? {
        var depth = 0
        var index = caret - 1
        while index >= 0 {
            let characterCode = text.character(at: index)
            if characterCode == 10 || characterCode == 13 { return nil }
            if characterCode == 41 {
                depth += 1
            } else if characterCode == 40 {
                if depth == 0 { return index }
                depth -= 1
            }
            index -= 1
        }
        return nil
    }

    /// Shows the signature for the call whose argument list encloses the
    /// collapsed caret, updates it while the anchor is unchanged, and
    /// dismisses it when the caret leaves that call.
    func refreshCallTip() {
        guard let doc = tabStore.selectedDocument,
              let editor = editorContainer,
              editor.multiCaretState.count == 1,
              !doc.isReadOnly else {
            dismissCallTip()
            return
        }

        let textView = editor.textView
        guard textView.selectedRange.length == 0,
              !textView.hasMarkedText() else {
            dismissCallTip()
            return
        }

        let caret = textView.selectedRange.location
        let nsText = textView.string as NSString
        guard caret >= 0, caret <= nsText.length else {
            dismissCallTip()
            return
        }

        guard let openParenIndex = enclosingOpenParenIndex(before: caret, in: nsText) else {
            dismissCallTip()
            return
        }

        // Allow a Rust macro's trailing `!` before the opening paren.
        var nameEnd = openParenIndex
        if nameEnd > 0, nsText.character(at: nameEnd - 1) == 33 /* "!" */ {
            nameEnd -= 1
        }
        var start = nameEnd
        while start > 0 {
            guard Self.isWordCompletionCharacter(nsText.character(at: start - 1)) else { break }
            start -= 1
        }
        guard start < nameEnd else {
            dismissCallTip()
            return
        }

        let identifier = nsText.substring(with: NSRange(location: start,
                                                        length: nameEnd - start))
        let name = nameEnd < openParenIndex ? identifier + "!" : identifier
        let language = Language(rawValue: doc.language) ?? .plain
        let signatures = CompletionDefinitions.overloads(for: name, language: language)
        guard !signatures.isEmpty else {
            dismissCallTip()
            return
        }

        let anchor = NSRange(location: start, length: openParenIndex + 1 - start)
        if callTipAnchorRange == anchor, callTipSignatures == signatures {
            callTipSelectedIndex = min(max(callTipSelectedIndex, 0), signatures.count - 1)
        } else {
            callTipSelectedIndex = 0
        }
        callTipSignatures = signatures
        callTipAnchorRange = anchor

        let popup = callTipPopup()
        popup.showsOverloadHint = signatures.count > 1
        let text = signatures[callTipSelectedIndex].displayText
        guard let screenPoint = Self.wordCompletionScreenPoint(belowCaretIn: textView,
                                                               caret: caret),
              let parent = textView.window else {
            dismissCallTip()
            return
        }
        popup.show(text, at: screenPoint, in: parent)
    }

    func cycleCallTip(by delta: Int) {
        guard !callTipSignatures.isEmpty else {
            dismissCallTip()
            return
        }
        let count = callTipSignatures.count
        callTipSelectedIndex = ((callTipSelectedIndex + delta) % count + count) % count
        refreshCallTip()
    }

    /// Screen point just below the caret, via the layout manager's glyph
    /// rect for the insertion point, converted text view -> window -> screen.
    static func wordCompletionScreenPoint(belowCaretIn textView: NSTextView,
                                                  caret: Int) -> NSPoint? {
        guard let window = textView.window,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return nil }

        layoutManager.ensureLayout(for: textContainer)
        let clampedCaret = min(max(caret, 0), (textView.string as NSString).length)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: clampedCaret, length: 0),
            actualCharacterRange: nil)
        var caretRect = layoutManager.boundingRect(forGlyphRange: glyphRange,
                                                   in: textContainer)

        if caretRect.height == 0, clampedCaret > 0 {
            // Insertion-point glyph ranges can report an empty rect at the
            // end of the buffer; fall back to the last real glyph.
            let previousGlyphRange = layoutManager.glyphRange(
                forCharacterRange: NSRange(location: clampedCaret - 1, length: 1),
                actualCharacterRange: nil)
            let previousRect = layoutManager.boundingRect(forGlyphRange: previousGlyphRange,
                                                          in: textContainer)
            caretRect = NSRect(x: previousRect.maxX, y: previousRect.minY,
                               width: 0, height: previousRect.height)
        }

        let rectInWindow = textView.convert(caretRect, to: nil)
        let rectInScreen = window.convertToScreen(rectInWindow)
        return NSPoint(x: rectInScreen.minX, y: rectInScreen.minY - 2)
    }

    /// Word characters for completion prefixes: ASCII letters, digits, `_`.
    static func isWordCompletionCharacter(_ character: unichar) -> Bool {
        (character >= 65 && character <= 90)
            || (character >= 97 && character <= 122)
            || (character >= 48 && character <= 57)
            || character == 95
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if let popup = callTipPopupController, popup.isVisible {
            if selector == #selector(cancelOperation(_:)) {
                dismissCallTip()
                return true
            }
            if selector == #selector(moveUp(_:)) || selector == #selector(moveDown(_:)) {
                if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
                    cycleCallTip(by: selector == #selector(moveUp(_:)) ? -1 : 1)
                    return true
                }
            }
            // Other keys fall through; selection changes refresh or dismiss
            // the tip and typing updates/hides it.
        }

        if let popup = wordCompletionPopupController, popup.isVisible {
            if selector == #selector(insertTab(_:))
                || selector == #selector(insertNewline(_:))
                || selector == #selector(insertNewlineIgnoringFieldEditor(_:)) {
                let index = popup.selectedIndex
                if wordCompletionCandidates.indices.contains(index) {
                    acceptWordCompletion(wordCompletionCandidates[index], in: textView)
                    return true
                }
                dismissWordCompletion()
            } else if selector == #selector(moveDown(_:)) {
                popup.moveSelection(by: 1)
                wordCompletionSelectedIndex = popup.selectedIndex
                return true
            } else if selector == #selector(moveUp(_:)) {
                popup.moveSelection(by: -1)
                wordCompletionSelectedIndex = popup.selectedIndex
                return true
            } else if selector == #selector(cancelOperation(_:)) {
                dismissWordCompletion()
                return true
            }
            // Any other command falls through: typing continues in the
            // editor and the next textDidChange refreshes or hides the list.
        }

        if selector == #selector(insertNewline(_:))
            || selector == #selector(insertNewlineIgnoringFieldEditor(_:)) {
            // A marked (IME) composition owns its own range. Some input-manager
            // paths still deliver Return here mid-composition; reading that
            // range as the insertion point would commit the composition and
            // replace it with a newline plus indentation. Let AppKit finish
            // the composition instead, matching the Auto-close guard above.
            guard !textView.hasMarkedText(),
                  preferences.autoIndent,
                  let editor = pane(containing: textView)?.editor,
                  editor.multiCaretState.count == 1 else { return false }
            // insertText vetoes itself on a read-only buffer and reports no
            // status, so check the same bound document shouldChangeTextIn
            // uses and fall through to AppKit rather than swallowing Return.
            let boundDoc = pane(containing: textView)?.boundDocument ?? tabStore.selectedDocument
            guard boundDoc?.isReadOnly != true else { return false }
            let settings = IndentSettings(tabSize: preferences.tabSize,
                                          useTabs: preferences.useTabs)
            let text: NSString = textView.textStorage?.mutableString
                ?? (textView.string as NSString)
            let insertion = Self.autoIndentInsertion(
                text: text,
                selection: textView.selectedRange,
                settings: settings)
            textView.insertText(insertion, replacementRange: textView.selectedRange)
            return true
        }

        let indentUnit = IndentSettings(tabSize: preferences.tabSize,
                                        useTabs: preferences.useTabs).unit
        if selector == #selector(insertTab(_:)) {
            textView.insertText(indentUnit, replacementRange: textView.selectedRange)
            return true
        }
        if selector == #selector(insertBacktab(_:)) {
            let range = textView.selectedRange
            if range.length == 0 {
                let text = textView.string as NSString
                let width = indentUnit.utf16.count
                let checkRange = Self.backtabCheckRange(location: range.location,
                                                         textLength: text.length,
                                                         width: width)
                if text.substring(with: checkRange) == indentUnit {
                    for _ in 0..<width {
                        textView.deleteBackward(nil)
                    }
                }
            }
            return true
        }
        return false
    }

    /// The `width`-character window immediately before `location`, clamped so
    /// it never runs past the buffer on documents shorter than one indent unit.
    /// The unclamped `NSMakeRange(max(0, location - 4), 4)` raised
    /// NSRangeException in `substring(with:)` on short documents. Pure so the
    /// clamp is unit-testable without a window.
    static func backtabCheckRange(location: Int, textLength: Int, width: Int) -> NSRange {
        let start = max(0, location - width)
        let length = max(0, min(width, textLength - start))
        return NSRange(location: start, length: length)
    }

    /// The predefined opener/closer pairs Auto-close understands.
    static let autoClosePairs: [(opener: String, closer: String)] = [
        ("(", ")"), ("[", "]"), ("{", "}"), ("\"", "\""), ("'", "'")
    ]

    /// The closer Auto-close inserts for a typed predefined opener, or `nil`
    /// for every character that should be typed literally.
    static func autoCloseCloser(for replacement: String) -> String? {
        autoClosePairs.first(where: { $0.opener == replacement })?.closer
    }

    /// Resolves a typed character to its opener/closer pair, checking the five
    /// predefined pairs first and then each custom pair. A custom value is used
    /// only when it is exactly two characters and the typed character is its
    /// opening character.
    static func autoClosePair(for replacement: String,
                              customPairs: [String] = []) -> (opener: String, closer: String)? {
        if let closer = autoCloseCloser(for: replacement) {
            return (replacement, closer)
        }
        for raw in customPairs {
            let characters = Array(raw)
            guard characters.count == 2 else { continue }
            let opener = String(characters[0])
            guard opener == replacement else { continue }
            return (opener, String(characters[1]))
        }
        return nil
    }

    /// Whether `replacement` is the closing character of any built-in or
    /// configured auto-close pair (used for skip-over when the closer is
    /// already present at the caret).
    static func isAutoCloseCloser(_ replacement: String,
                                  customPairs: [String] = []) -> Bool {
        if autoClosePairs.contains(where: { $0.closer == replacement }) { return true }
        for raw in customPairs {
            let characters = Array(raw)
            guard characters.count == 2 else { continue }
            if String(characters[1]) == replacement { return true }
        }
        return false
    }

    /// N++ context rules: insert a closer only when the caret sits inside an
    /// empty pair, has whitespace/newline (or document edge) on both sides, or
    /// has whitespace/newline before and a closing bracket after. Everything
    /// else (notably apostrophes inside words) falls through to literal typing.
    static func shouldAutoClose(opener: String,
                                closer: String,
                                previous: String?,
                                next: String?) -> Bool {
        if previous == opener && next == closer { return true }
        let previousBoundary = isBoundaryOrWhitespace(previous)
        if previousBoundary && isBoundaryOrWhitespace(next) { return true }
        if previousBoundary, let next, [")", "]", "}"].contains(next) { return true }
        return false
    }

    static func isBoundaryOrWhitespace(_ character: String?) -> Bool {
        guard let character, !character.isEmpty else { return true }
        return character.rangeOfCharacter(from: .whitespacesAndNewlines) != nil
    }

    /// Inspects the text from the current line start to the caret. When typing
    /// `>` would finish a plain opening tag, returns the `</name>` suffix to
    /// insert after it; closing tags, declarations, and self-closing tags
    /// return `nil`.
    static func autoCloseTagSuffix(beforeCaret: String) -> String? {
        guard let lessThan = beforeCaret.lastIndex(of: "<") else { return nil }
        let body = beforeCaret[beforeCaret.index(after: lessThan)...]
        guard let first = body.first,
              first != "/", first != "!", first != "?",
              first.isASCII, first.isLetter else { return nil }

        var name = String(first)
        var index = body.index(after: body.startIndex)
        while index < body.endIndex {
            let character = body[index]
            if character.isASCII && (character.isLetter || character.isNumber || character == "-") {
                name.append(character)
                index = body.index(after: index)
            } else {
                break
            }
        }
        if index < body.endIndex {
            guard body[index].isWhitespace else { return nil }
        }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasSuffix("/") else { return nil }
        return "</\(name)>"
    }

    /// The text Return inserts when Auto-indent is on: a newline plus the
    /// current line's leading whitespace, with one extra indent level when the
    /// text before the caret ends in an opening bracket.
    static func autoIndentInsertion(text: NSString,
                                    selection: NSRange,
                                    settings: IndentSettings) -> String {
        let location = max(0, min(selection.location, text.length))
        var lineStart = 0
        var contentsEnd = 0
        text.getLineStart(&lineStart, end: nil, contentsEnd: &contentsEnd,
                          for: NSRange(location: location, length: 0))

        var indentEnd = lineStart
        while indentEnd < contentsEnd {
            let character = text.character(at: indentEnd)
            guard character == 0x0020 || character == 0x0009 else { break }
            indentEnd += 1
        }
        let indent = text.substring(with: NSRange(location: lineStart,
                                                  length: indentEnd - lineStart))

        let beforeCaret = text.substring(with: NSRange(location: lineStart,
                                                       length: max(0, location - lineStart)))
        let opensBlock = beforeCaret.trimmingCharacters(in: .whitespaces).last
            .map { "{[(".contains($0) } ?? false
        return "\n" + indent + (opensBlock ? settings.unit : "")
    }
}
