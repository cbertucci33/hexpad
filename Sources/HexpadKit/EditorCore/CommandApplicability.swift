import Foundation

/// Cheap "would this command change something" checks for menu validation.
///
/// Menu validation used to execute every command over the whole document and
/// compare the result with the current state. For a large buffer that meant
/// dozens of full-document scans, sorts and hash passes for a single menu open.
/// These checks answer the same applicability question by scanning without
/// building the transformed text, so validation stays linear and allocation-free
/// on the hot path.
enum CommandApplicability {

    // MARK: - Line-operation source

    /// The text a line-operation command transforms: the clamped selection when
    /// non-empty, otherwise the whole document (``LineCommandOps/applying``).
    static func lineOpSource(_ state: DocumentState) -> String {
        let nsText = state.text as NSString
        let clamped = HashCommandOps.clampedSelection(state.selection, in: nsText.length)
        guard clamped.length > 0 else { return state.text }
        return nsText.substring(with: clamped)
    }

    // MARK: - Line-op wrappers

    static func lineOpHasDuplicateLines(_ state: DocumentState) -> Bool {
        hasDuplicateLines(lineOpSource(state))
    }

    static func lineOpHasConsecutiveDuplicates(_ state: DocumentState) -> Bool {
        hasConsecutiveDuplicateLines(lineOpSource(state))
    }

    static func lineOpReverseChanges(_ state: DocumentState) -> Bool {
        reverseChangesOrder(lineOpSource(state))
    }

    static func lineOpHasBlankLine(_ state: DocumentState) -> Bool {
        hasBlankLine(lineOpSource(state))
    }

    static func lineOpHasLeadingSpaceOrTab(_ state: DocumentState) -> Bool {
        hasLeadingSpaceOrTab(lineOpSource(state))
    }

    static func lineOpHasTrailingSpaceOrTab(_ state: DocumentState) -> Bool {
        hasTrailingSpaceOrTab(lineOpSource(state))
    }

    static func lineOpTrimBothAndEOLChanges(_ state: DocumentState) -> Bool {
        let source = lineOpSource(state)
        return withUnits(source) { buffer in
            guard let base = buffer.baseAddress else { return false }
            var hasNewline = false
            var atLineStart = true
            var previous: UInt16 = 0
            var index = 0
            while index < buffer.count {
                let byte = base[index]
                if byte == 0x0A { hasNewline = true }
                if atLineStart, byte == 0x20 || byte == 0x09 { return true }
                atLineStart = byte == 0x0A
                if byte == 0x0A, previous == 0x20 || previous == 0x09 { return true }
                previous = byte
                index += 1
            }
            return hasNewline || previous == 0x20 || previous == 0x09
        }
    }

    /// Sort Lines A-Z: applies when some adjacent pair is out of ascending order
    /// under the command's case-insensitive comparator (`lowercased() <`).
    static func sortLinesAscendingChanges(_ state: DocumentState) -> Bool {
        sortOrderChanges(lineOpSource(state), ascending: true)
    }

    /// Sort Lines Z-A: applies when some adjacent pair is out of descending order.
    static func sortLinesDescendingChanges(_ state: DocumentState) -> Bool {
        sortOrderChanges(lineOpSource(state), ascending: false)
    }

    /// Sort Lines Lexicographically Ascending: applies when some adjacent pair is
    /// out of ascending order under case-sensitive UTF-16 code unit comparison.
    static func sortLinesLexicographicallyAscendingChanges(_ state: DocumentState) -> Bool {
        withUnits(lineOpSource(state)) { buffer in
            var previous: Range<Int>?
            return forEachLine(buffer) { range in
                if let previous, lexicographicUTF16Order(buffer, previous, range) > 0 {
                    return true
                }
                previous = range
                return false
            }
        }
    }

    /// Sort Lines Lexicographically Descending: applies when some adjacent pair is
    /// out of descending order under case-sensitive UTF-16 code unit comparison.
    static func sortLinesLexicographicallyDescendingChanges(_ state: DocumentState) -> Bool {
        withUnits(lineOpSource(state)) { buffer in
            var previous: Range<Int>?
            return forEachLine(buffer) { range in
                if let previous, lexicographicUTF16Order(buffer, previous, range) < 0 {
                    return true
                }
                previous = range
                return false
            }
        }
    }

    private static func sortOrderChanges(_ text: String, ascending: Bool) -> Bool {
        withUnits(text) { buffer in
            var previous: Range<Int>?
            return forEachLine(buffer) { range in
                if let previous {
                    let order = caseInsensitiveOrder(buffer, previous, range)
                    if ascending ? order > 0 : order < 0 { return true }
                }
                previous = range
                return false
            }
        }
    }

    /// Compares two lines exactly as `sorted` does with `lowercased() <` /
    /// `lowercased() >`: ASCII folds inline, non-ASCII falls back to String.
    private static func caseInsensitiveOrder(_ buffer: UnsafeBufferPointer<UInt16>,
                                             _ lhs: Range<Int>,
                                             _ rhs: Range<Int>) -> Int {
        let lhsHasHighByte = lhs.contains { buffer[$0] >= 0x80 }
        let rhsHasHighByte = rhs.contains { buffer[$0] >= 0x80 }
        if lhsHasHighByte || rhsHasHighByte {
            let left = decodeUnits(UnsafeBufferPointer(rebasing: buffer[lhs])).lowercased()
            let right = decodeUnits(UnsafeBufferPointer(rebasing: buffer[rhs])).lowercased()
            if left == right { return 0 }
            return left < right ? -1 : 1
        }
        var leftIndex = lhs.lowerBound
        var rightIndex = rhs.lowerBound
        while leftIndex < lhs.upperBound && rightIndex < rhs.upperBound {
            let leftByte = lowercasedByte(buffer[leftIndex])
            let rightByte = lowercasedByte(buffer[rightIndex])
            if leftByte != rightByte { return leftByte < rightByte ? -1 : 1 }
            leftIndex += 1
            rightIndex += 1
        }
        if leftIndex < lhs.upperBound { return 1 }
        if rightIndex < rhs.upperBound { return -1 }
        return 0
    }

    private static func lowercasedByte(_ byte: UInt16) -> UInt16 {
        byte >= 0x41 && byte <= 0x5A ? byte + 32 : byte
    }

    /// Compares two lines by UTF-16 code units, case-sensitive.
    private static func lexicographicUTF16Order(_ buffer: UnsafeBufferPointer<UInt16>,
                                                _ lhs: Range<Int>,
                                                _ rhs: Range<Int>) -> Int {
        var leftIndex = lhs.lowerBound
        var rightIndex = rhs.lowerBound
        while leftIndex < lhs.upperBound && rightIndex < rhs.upperBound {
            let left = buffer[leftIndex]
            let right = buffer[rightIndex]
            if left != right { return left < right ? -1 : 1 }
            leftIndex += 1
            rightIndex += 1
        }
        if leftIndex < lhs.upperBound { return 1 }
        if rightIndex < rhs.upperBound { return -1 }
        return 0
    }

    // MARK: - Byte helpers

    /// Runs `body` over each `\n`-delimited line range of `buffer`, stopping
    /// early when `body` returns `true`.
    static func forEachLine(_ buffer: UnsafeBufferPointer<UInt16>,
                            _ body: (Range<Int>) -> Bool) -> Bool {
        guard let base = buffer.baseAddress else { return body(0..<0) }
        let count = buffer.count
        var start = 0
        var index = 0
        while index < count {
            if base[index] == 0x0A {
                if body(start..<index) { return true }
                start = index + 1
            }
            index += 1
        }
        return body(start..<count)
    }

    static func containsUnit(_ buffer: UnsafeBufferPointer<UInt16>, _ target: UInt16) -> Bool {
        guard let base = buffer.baseAddress else { return false }
        var index = 0
        while index < buffer.count {
            if base[index] == target { return true }
            index += 1
        }
        return false
    }

    static func withUnits<R>(_ text: String,
                             _ body: (UnsafeBufferPointer<UInt16>) -> R) -> R {
        if let result = text.utf16.withContiguousStorageIfAvailable(body) {
            return result
        }
        // NSString-backed strings (NSTextStorage.string) have no contiguous
        // UTF-16 view; copy once via NSString's fast getCharacters.
        let nsText = text as NSString
        let length = nsText.length
        if length == 0 { return [UInt16]().withUnsafeBufferPointer(body) }
        let units = [UInt16](unsafeUninitializedCapacity: length) { buffer, initializedCount in
            nsText.getCharacters(buffer.baseAddress!, range: NSRange(location: 0, length: length))
            initializedCount = length
        }
        return units.withUnsafeBufferPointer(body)
    }

    static func decodeUnits(_ slice: UnsafeBufferPointer<UInt16>) -> String {
        guard let base = slice.baseAddress, slice.count > 0 else { return "" }
        return String(utf16CodeUnits: base, count: slice.count)
    }

    static func lineUnitsEqual(
        _ buffer: UnsafeBufferPointer<UInt16>,
        _ lhs: Range<Int>,
        _ rhs: Range<Int>
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var offset = 0
        while offset < lhs.count {
            if buffer[lhs.lowerBound + offset] != buffer[rhs.lowerBound + offset] { return false }
            offset += 1
        }
        return true
    }

    // MARK: - Comment toggling

    /// Whether Toggle Line Comment would change at least one non-blank line.
    static func toggleLineCommentChanges(_ state: DocumentState, prefix: String) -> Bool {
        guard !prefix.isEmpty else { return false }
        let nsText = state.text as NSString
        let selection = LineOps.clamped(state.selection, in: nsText)
        let span = LineOps.selectedLineSpan(selection, in: nsText)
        var blank = CharacterSet.whitespaces
        blank.insert(charactersIn: "\r\n\u{0085}\u{2028}\u{2029}")
        return nsText.rangeOfCharacter(from: blank.inverted,
                                       options: [],
                                       range: span.content).location != NSNotFound
    }

    // MARK: - Hash commands

    /// Whether a per-line hash would insert anything.
    ///
    /// `digestPerLine` preserves terminators, so any non-empty source yields a
    /// non-empty digest string; only an empty source inserts nothing.
    static func hasHashableLine(_ state: DocumentState) -> Bool {
        let nsText = state.text as NSString
        let clamped = HashCommandOps.clampedSelection(state.selection, in: nsText.length)
        let source = clamped.length > 0 ? nsText.substring(with: clamped) : state.text
        return !source.isEmpty
    }

    // MARK: - Bookmark commands

    static func hasBookmarks(_ state: DocumentState) -> Bool {
        !state.bookmarkState.isEmpty
    }

    /// Whether Remove Non-Bookmarked Lines has a line to remove.
    static func removeNonBookmarkedChanges(_ state: DocumentState) -> Bool {
        guard !state.text.isEmpty else { return false }
        let lineCount = GutterGeometry.lineCount(in: state.text)
        let valid = state.bookmarkState.bookmarks.filter { $0.line >= 1 && $0.line <= lineCount }
        return valid.count != lineCount
    }
}
