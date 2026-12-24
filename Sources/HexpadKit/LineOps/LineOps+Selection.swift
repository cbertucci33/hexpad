import Foundation

// swiftlint:disable file_length
// Selection-aware line operations stay together in this file.

extension LineOps {

    // MARK: - Selection-aware operations

    // These operations are pure functions over a document and a UTF-16
    // selection. They return the mutated document together with the selection
    // that should be restored after the caller applies the text as a single
    // undoable replacement.

    /// Duplicate the lines touched by `selection`.
    ///
    /// The duplicate is inserted directly below the selected block and the
    /// returned selection covers the duplicate, so repeating the command keeps
    /// duplicating the same block.
    public static func duplicateLine(_ text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        let span = selectedLineSpan(sel, in: nsText)
        let block = nsText.substring(with: span.full)
        let endsWithTerminator = hasLineTerminator(atEndOf: span.full, in: nsText)
        let separator = endsWithTerminator ? "" : preferredLineEnding(in: nsText)
        let insertion = separator + block
        let insertionLocation = span.full.upperBound
        let newText = nsText.replacingCharacters(in: NSRange(location: insertionLocation, length: 0), with: insertion)
        let selectionLocation = insertionLocation
            + (separator as NSString).length
            + (sel.location - span.full.location)
        return (newText, NSRange(location: selectionLocation, length: sel.length))
    }

    /// Delete the lines touched by `selection`.
    ///
    /// When the final line has no terminator, the preceding line ending is
    /// removed as well so no dangling blank line is left behind. The returned
    /// selection is a caret at the deletion point.
    public static func deleteLine(_ text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        let span = selectedLineSpan(sel, in: nsText)

        var deletion = span.full
        if !hasLineTerminator(atEndOf: span.full, in: nsText) && span.full.location > 0 {
            let preceding = lineEndingLength(before: span.full.location, in: nsText)
            deletion = NSRange(location: span.full.location - preceding,
                               length: span.full.length + preceding)
        }
        let newText = nsText.replacingCharacters(in: deletion, with: "")
        return (newText, NSRange(location: deletion.location, length: 0))
    }

    /// Move the lines touched by `selection` one line up.
    ///
    /// The selection follows the moved block. Moving the first line is a no-op.
    public static func moveLineUp(_ text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        let span = selectedLineSpan(sel, in: nsText)
        guard span.full.location > 0 else { return (text, sel) }

        let previous = lineSpan(at: span.full.location - 1, in: nsText)
        let previousContent = nsText.substring(with: NSRange(location: previous.content.location,
                                                         length: previous.content.length))
        let previousTerminator = nsText.substring(with: NSRange(location: previous.content.upperBound,
                                                            length: span.full.location - previous.content.upperBound))
        let blockContent = nsText.substring(with: span.content)
        let blockTerminator = nsText.substring(with: NSRange(location: span.content.upperBound,
                                                         length: span.full.upperBound - span.content.upperBound))

        let replacement = blockContent + previousTerminator + previousContent + blockTerminator
        let replacedRange = NSRange(location: previous.full.location,
                                    length: span.full.upperBound - previous.full.location)
        let newText = nsText.replacingCharacters(in: replacedRange, with: replacement)
        let selectionLocation = previous.full.location + (sel.location - span.full.location)
        return (newText, NSRange(location: selectionLocation, length: sel.length))
    }

    /// Move the lines touched by `selection` one line down.
    ///
    /// The selection follows the moved block. Moving the last line (a block
    /// that reaches the end of the document) is a no-op.
    public static func moveLineDown(_ text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        let span = selectedLineSpan(sel, in: nsText)
        guard span.full.upperBound < nsText.length else { return (text, sel) }

        let next = lineSpan(at: span.full.upperBound, in: nsText)
        let blockContent = nsText.substring(with: span.content)
        let blockTerminator = nsText.substring(with: NSRange(location: span.content.upperBound,
                                                         length: span.full.upperBound - span.content.upperBound))
        let nextContent = nsText.substring(with: next.content)
        let nextTerminator = nsText.substring(with: NSRange(location: next.content.upperBound,
                                                        length: next.full.upperBound - next.content.upperBound))

        let replacement = nextContent + blockTerminator + blockContent + nextTerminator
        let replacedRange = NSRange(location: span.full.location,
                                    length: next.full.upperBound - span.full.location)
        let newText = nsText.replacingCharacters(in: replacedRange, with: replacement)
        let selectionLocation = span.full.location
            + (nextContent as NSString).length
            + (blockTerminator as NSString).length
            + (sel.location - span.full.location)
        return (newText, NSRange(location: selectionLocation, length: sel.length))
    }

    /// Toggle a line-comment prefix on the lines touched by `selection`.
    ///
    /// If every non-blank line is already commented the prefix is removed;
    /// otherwise the prefix is added after each line's indentation. Blank lines
    /// are left untouched.
    public static func toggleLineComment(_ text: String,
                                         selection: NSRange,
                                         prefix: String = "//") -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        guard !prefix.isEmpty else { return (text, sel) }

        let span = selectedLineSpan(sel, in: nsText)
        let lines = lineSpans(in: span, of: nsText)
        let prefixLength = (prefix as NSString).length

        struct LineInfo {
            let span: LineSpan
            let indentation: Int
            let isBlank: Bool
            let isCommented: Bool
        }

        let infos: [LineInfo] = lines.map { line in
            let content = nsText.substring(with: line.content)
            let indentation = leadingWhitespaceLength(in: content)
            let rest = (content as NSString).substring(from: indentation)
            let isBlank = content.trimmingCharacters(in: .whitespaces).isEmpty
            return LineInfo(span: line,
                            indentation: indentation,
                            isBlank: isBlank,
                            isCommented: rest.hasPrefix(prefix))
        }

        let nonBlank = infos.filter { !$0.isBlank }
        guard !nonBlank.isEmpty else { return (text, sel) }

        let shouldRemove = nonBlank.allSatisfy { $0.isCommented }
        let edits: [TextEdit] = nonBlank.map { info in
            let location = info.span.content.location + info.indentation
            if shouldRemove {
                return TextEdit(location: location, deletedLength: prefixLength, insertedText: "")
            } else {
                return TextEdit(location: location, deletedLength: 0, insertedText: prefix)
            }
        }

        let mutable = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.location > $1.location }) {
            mutable.replaceCharacters(in: NSRange(location: edit.location, length: edit.deletedLength),
                                      with: edit.insertedText)
        }

        // A caret is an insertion point, so an insertion exactly at it moves
        // it along with the inserted prefix. A non-empty selection keeps
        // covering the same characters, so its boundaries stay put.
        let isCaret = sel.length == 0
        let start = mapOffset(sel.location, through: edits, shiftInsertionsAtOffset: isCaret)
        let end = mapOffset(sel.location + sel.length, through: edits, shiftInsertionsAtOffset: false)
        return (mutable as String, NSRange(location: start, length: max(0, end - start)))
    }

    /// Add a line-comment prefix to the lines touched by `selection`.
    ///
    /// Matches Notepad++ "Single Line Comment": every non-blank line that is
    /// not already commented receives the prefix after its indentation. Lines
    /// already starting with `prefix` and blank lines are left untouched.
    public static func setLineComment(_ text: String,
                                      selection: NSRange,
                                      prefix: String) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        guard !prefix.isEmpty else { return (text, sel) }

        let span = selectedLineSpan(sel, in: nsText)
        let lines = lineSpans(in: span, of: nsText)

        struct LineInfo {
            let span: LineSpan
            let indentation: Int
            let isBlank: Bool
            let isCommented: Bool
        }

        let infos: [LineInfo] = lines.map { line in
            let content = nsText.substring(with: line.content)
            let indentation = leadingWhitespaceLength(in: content)
            let rest = (content as NSString).substring(from: indentation)
            let isBlank = content.trimmingCharacters(in: .whitespaces).isEmpty
            return LineInfo(span: line,
                            indentation: indentation,
                            isBlank: isBlank,
                            isCommented: rest.hasPrefix(prefix))
        }

        let edits: [TextEdit] = infos.compactMap { info in
            guard !info.isBlank, !info.isCommented else { return nil }
            let location = info.span.content.location + info.indentation
            return TextEdit(location: location, deletedLength: 0, insertedText: prefix)
        }
        guard !edits.isEmpty else { return (text, sel) }

        let mutable = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.location > $1.location }) {
            mutable.replaceCharacters(in: NSRange(location: edit.location, length: edit.deletedLength),
                                      with: edit.insertedText)
        }

        // A caret is an insertion point, so an insertion exactly at it moves
        // it along with the inserted prefix. A non-empty selection keeps
        // covering the same characters, so its boundaries stay put.
        let isCaret = sel.length == 0
        let start = mapOffset(sel.location, through: edits, shiftInsertionsAtOffset: isCaret)
        let end = mapOffset(sel.location + sel.length, through: edits, shiftInsertionsAtOffset: false)
        return (mutable as String, NSRange(location: start, length: max(0, end - start)))
    }

    /// Remove a line-comment prefix from the lines touched by `selection`.
    ///
    /// Matches Notepad++ "Single Line Uncomment": every non-blank line whose
    /// content after its indentation starts with `prefix` (case-insensitive)
    /// has the prefix removed. Lines without the prefix and blank lines are
    /// left untouched.
    public static func uncommentLine(_ text: String,
                                     selection: NSRange,
                                     prefix: String) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        guard !prefix.isEmpty else { return (text, sel) }

        let span = selectedLineSpan(sel, in: nsText)
        let lines = lineSpans(in: span, of: nsText)
        let prefixLength = (prefix as NSString).length

        struct LineInfo {
            let span: LineSpan
            let indentation: Int
            let isBlank: Bool
            let isCommented: Bool
        }

        let infos: [LineInfo] = lines.map { line in
            let content = nsText.substring(with: line.content)
            let indentation = leadingWhitespaceLength(in: content)
            let rest = (content as NSString).substring(from: indentation)
            let isBlank = content.trimmingCharacters(in: .whitespaces).isEmpty
            let hasPrefix = rest.range(of: prefix,
                                       options: [.anchored, .caseInsensitive]) != nil
            return LineInfo(span: line,
                            indentation: indentation,
                            isBlank: isBlank,
                            isCommented: hasPrefix)
        }

        let edits: [TextEdit] = infos.compactMap { info in
            guard !info.isBlank, info.isCommented else { return nil }
            let location = info.span.content.location + info.indentation
            return TextEdit(location: location, deletedLength: prefixLength, insertedText: "")
        }
        guard !edits.isEmpty else { return (text, sel) }

        let mutable = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.location > $1.location }) {
            mutable.replaceCharacters(in: NSRange(location: edit.location, length: edit.deletedLength),
                                      with: edit.insertedText)
        }

        // A non-empty selection keeps covering the surviving characters; a
        // caret inside a removed prefix collapses to the prefix's start.
        let isCaret = sel.length == 0
        let start = mapOffset(sel.location, through: edits, shiftInsertionsAtOffset: isCaret)
        let end = mapOffset(sel.location + sel.length, through: edits, shiftInsertionsAtOffset: false)
        return (mutable as String, NSRange(location: start, length: max(0, end - start)))
    }

    private struct BlockCommentTarget {
        let selection: NSRange
        let openLocation: Int
        let closeLocation: Int
        let openLength: Int
        let closeLength: Int
        let isCommented: Bool
    }

    private static func blockCommentTarget(_ text: String,
                                           selection: NSRange,
                                           open: String,
                                           close: String) -> BlockCommentTarget? {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        guard !open.isEmpty, !close.isEmpty else { return nil }

        let span = selectedLineSpan(sel, in: nsText)
        let lines = lineSpans(in: span, of: nsText)
        let openLength = (open as NSString).length
        let closeLength = (close as NSString).length

        struct LineInfo {
            let span: LineSpan
            let indentation: Int
            let isBlank: Bool
        }
        let infos: [LineInfo] = lines.map { line in
            let content = nsText.substring(with: line.content)
            return LineInfo(span: line,
                            indentation: leadingWhitespaceLength(in: content),
                            isBlank: content.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        guard let first = infos.first(where: { !$0.isBlank }),
              let last = infos.last(where: { !$0.isBlank }) else { return nil }

        let firstContent = nsText.substring(with: first.span.content)
        let lastContent = nsText.substring(with: last.span.content)
        let openLocation = first.span.content.location + first.indentation
        let closeLocation = last.span.content.upperBound
        let firstRest = (firstContent as NSString).substring(from: first.indentation)

        // Only a complete outer pair counts. The overlap guard keeps short
        // custom delimiters from producing invalid removal ranges.
        let isCommented = firstRest.hasPrefix(open)
            && (lastContent as NSString).hasSuffix(close)
            && closeLocation - closeLength >= openLocation + openLength
        return BlockCommentTarget(selection: sel,
                                  openLocation: openLocation,
                                  closeLocation: closeLocation,
                                  openLength: openLength,
                                  closeLength: closeLength,
                                  isCommented: isCommented)
    }

    private static func applyingBlockCommentEdits(_ edits: [TextEdit],
                                                  to text: String,
                                                  selection sel: NSRange) -> (text: String, selection: NSRange) {
        let mutable = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.location > $1.location }) {
            mutable.replaceCharacters(in: NSRange(location: edit.location, length: edit.deletedLength),
                                      with: edit.insertedText)
        }

        let isCaret = sel.length == 0
        let start = mapOffset(sel.location, through: edits, shiftInsertionsAtOffset: isCaret)
        let end = mapOffset(sel.location + sel.length, through: edits, shiftInsertionsAtOffset: false)
        return (mutable as String, NSRange(location: start, length: max(0, end - start)))
    }

    /// Toggles a block comment around the lines touched by `selection`.
    ///
    /// `open` is placed after the first non-blank line's indentation and
    /// `close` at the end of the last non-blank line's content, so a multi-line
    /// block keeps its delimiters on the right lines. Toggling again removes a
    /// matching outer pair without disturbing nested comments. A blank-only
    /// selection is left alone, matching ``toggleLineComment(_:selection:prefix:)``.
    public static func toggleBlockComment(_ text: String,
                                          selection: NSRange,
                                          open: String,
                                          close: String) -> (text: String, selection: NSRange) {
        guard let target = blockCommentTarget(text, selection: selection, open: open, close: close) else {
            let nsText = text as NSString
            return (text, clamped(selection, in: nsText))
        }
        let edits = [
            TextEdit(location: target.openLocation,
                     deletedLength: target.isCommented ? target.openLength : 0,
                     insertedText: target.isCommented ? "" : open),
            TextEdit(location: target.isCommented
                        ? target.closeLocation - target.closeLength
                        : target.closeLocation,
                     deletedLength: target.isCommented ? target.closeLength : 0,
                     insertedText: target.isCommented ? "" : close)
        ]
        return applyingBlockCommentEdits(edits, to: text, selection: target.selection)
    }

    /// Removes a block comment around the lines touched by `selection`.
    ///
    /// Matches Notepad++ "Block Uncomment": when the first and last non-blank
    /// lines carry `open` and `close`, that outer pair is removed; text without
    /// a complete outer pair is left unchanged.
    public static func uncommentBlockComment(_ text: String,
                                             selection: NSRange,
                                             open: String,
                                             close: String) -> (text: String, selection: NSRange) {
        guard let target = blockCommentTarget(text, selection: selection, open: open, close: close),
              target.isCommented else {
            let nsText = text as NSString
            return (text, clamped(selection, in: nsText))
        }
        let edits = [
            TextEdit(location: target.openLocation,
                     deletedLength: target.openLength,
                     insertedText: ""),
            TextEdit(location: target.closeLocation - target.closeLength,
                     deletedLength: target.closeLength,
                     insertedText: "")
        ]
        return applyingBlockCommentEdits(edits, to: text, selection: target.selection)
    }

    /// Uppercase the selected text. An empty selection is a no-op.
    public static func uppercase(_ text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        transformCase(text, selection: selection, transform: { $0.uppercased() })
    }

    /// Lowercase the selected text. An empty selection is a no-op.
    public static func lowercase(_ text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        transformCase(text, selection: selection, transform: { $0.lowercased() })
    }

    /// Insert a blank line above the line containing the caret (start of selection).
    ///
    /// Matches Notepad++ `Insert Blank Line Above Current` (ScintillaEditView::insertNewLineAboveCurrentLine):
    /// inserts `"\n"` at the current line's start offset (offset 0 when the current line is the first line),
    /// and places the caret at the start of the new blank line.
    public static func insertBlankLineAbove(_ text: String,
                                            selection: NSRange) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        let currentLine = lineSpan(at: sel.location, in: nsText)
        let insertionOffset = currentLine.full.location
        let newText = nsText.replacingCharacters(in: NSRange(location: insertionOffset, length: 0), with: "\n")
        return (newText, NSRange(location: insertionOffset, length: 0))
    }

    /// Insert a blank line below the line containing the caret (start of selection).
    ///
    /// Matches Notepad++ `Insert Blank Line Below Current` (ScintillaEditView::insertNewLineBelowCurrentLine):
    /// inserts `"\n"` after the current line's newline (or at end of text when the line is the last line),
    /// and places the caret at the start of the new blank line.
    public static func insertBlankLineBelow(_ text: String,
                                            selection: NSRange) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let sel = clamped(selection, in: nsText)
        let currentLine = lineSpan(at: sel.location, in: nsText)
        let insertionOffset = currentLine.full.upperBound
        let newText = nsText.replacingCharacters(in: NSRange(location: insertionOffset, length: 0), with: "\n")
        let isLastLineWithoutTerminator = insertionOffset == nsText.length
            && !hasLineTerminator(atEndOf: currentLine.full, in: nsText)
        let caretOffset = isLastLineWithoutTerminator ? insertionOffset + 1 : insertionOffset
        return (newText, NSRange(location: caretOffset, length: 0))
    }
}
