import Foundation

extension CommandApplicability {
    // MARK: - Line scans

    /// Move Line Up: no-op on the first line or when the block swaps with an
    /// identical previous line (text unchanged).
    static func moveLineUpChanges(_ state: DocumentState) -> Bool {
        let nsText = state.text as NSString
        let sel = LineOps.clamped(state.selection, in: nsText)
        let span = LineOps.selectedLineSpan(sel, in: nsText)
        guard span.full.location > 0 else { return false }
        let previous = LineOps.lineSpan(at: span.full.location - 1, in: nsText)
        let blockContent = nsText.substring(with: span.content)
        let previousContent = nsText.substring(with: previous.content)
        let blockTerminator = nsText.substring(
            with: NSRange(location: span.content.upperBound,
                          length: span.full.upperBound - span.content.upperBound))
        let previousTerminator = nsText.substring(
            with: NSRange(location: previous.content.upperBound,
                          length: span.full.location - previous.content.upperBound))
        let original = previousContent + previousTerminator + blockContent + blockTerminator
        let swapped = blockContent + previousTerminator + previousContent + blockTerminator
        return original != swapped
    }

    /// Move Line Down: no-op at the end or when the block swaps to the same text.
    static func moveLineDownChanges(_ state: DocumentState) -> Bool {
        let nsText = state.text as NSString
        let sel = LineOps.clamped(state.selection, in: nsText)
        let span = LineOps.selectedLineSpan(sel, in: nsText)
        guard span.full.upperBound < nsText.length else { return false }
        let next = LineOps.lineSpan(at: span.full.upperBound, in: nsText)
        let blockContent = nsText.substring(with: span.content)
        let nextContent = nsText.substring(with: next.content)
        let blockTerminator = nsText.substring(
            with: NSRange(location: span.content.upperBound,
                          length: span.full.upperBound - span.content.upperBound))
        let nextTerminator = nsText.substring(
            with: NSRange(location: next.content.upperBound,
                          length: next.full.upperBound - next.content.upperBound))
        let original = blockContent + blockTerminator + nextContent + nextTerminator
        let swapped = nextContent + blockTerminator + blockContent + nextTerminator
        return original != swapped
    }

    static func containsNewline(_ state: DocumentState) -> Bool {
        withUnits(lineOpSource(state)) { buffer in
            containsUnit(buffer, 0x0A)
        }
    }

    /// Whether any line contains only whitespace (and the text is non-empty,
    /// since an empty document is one blank line whose removal changes nothing).
    static func hasBlankLine(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return withUnits(text) { buffer in
            forEachLine(buffer) { range in isBlankLine(buffer, range) }
        }
    }

    private static func isBlankLine(_ buffer: UnsafeBufferPointer<UInt16>,
                                    _ range: Range<Int>) -> Bool {
        var index = range.lowerBound
        while index < range.upperBound {
            let byte = buffer[index]
            if byte == 0x20 || byte == 0x09 {
                index += 1
                continue
            }
            if byte < 0x80 { return false }
            return decodeUnits(UnsafeBufferPointer(rebasing: buffer[range]))
                .trimmingCharacters(in: .whitespaces).isEmpty
        }
        return true
    }

    /// Whether Remove Unnecessary Blank Lines would drop or collapse anything:
    /// a leading blank line, consecutive blank lines, or a trailing blank line.
    static func removeUnnecessaryBlankLinesChanges(_ state: DocumentState) -> Bool {
        let text = lineOpSource(state)
        guard !text.isEmpty else { return false }
        return withUnits(text) { buffer in
            var keptAny = false
            var lastKeptBlank = false
            var found = false
            _ = forEachLine(buffer) { range in
                if isBlankLine(buffer, range) {
                    if !keptAny || lastKeptBlank { found = true; return true }
                    lastKeptBlank = true
                } else {
                    keptAny = true
                    lastKeptBlank = false
                }
                return false
            }
            return found || (keptAny && lastKeptBlank)
        }
    }

    static func hasTrailingSpaceOrTab(_ text: String) -> Bool {
        withUnits(text) { buffer in
            guard let base = buffer.baseAddress else { return false }
            var previous: UInt16 = 0
            var index = 0
            while index < buffer.count {
                let byte = base[index]
                if byte == 0x0A, previous == 0x20 || previous == 0x09 { return true }
                previous = byte
                index += 1
            }
            return previous == 0x20 || previous == 0x09
        }
    }

    static func hasLeadingSpaceOrTab(_ text: String) -> Bool {
        withUnits(text) { buffer in
            guard let base = buffer.baseAddress else { return false }
            var atLineStart = true
            var index = 0
            while index < buffer.count {
                let byte = base[index]
                if atLineStart, byte == 0x20 || byte == 0x09 { return true }
                atLineStart = byte == 0x0A
                index += 1
            }
            return false
        }
    }

    static func hasDuplicateLines(_ text: String) -> Bool {
        withUnits(text) { buffer in
            var seen = Set<String>()
            return forEachLine(buffer) { range in
                let line = decodeUnits(UnsafeBufferPointer(rebasing: buffer[range]))
                return !seen.insert(line).inserted
            }
        }
    }

    static func hasConsecutiveDuplicateLines(_ text: String) -> Bool {
        withUnits(text) { buffer in
            var previous: Range<Int>?
            return forEachLine(buffer) { range in
                if let previous, lineUnitsEqual(buffer, previous, range) { return true }
                previous = range
                return false
            }
        }
    }

    static func reverseChangesOrder(_ text: String) -> Bool {
        withUnits(text) { buffer in
            var lines: [Range<Int>] = []
            _ = forEachLine(buffer) { lines.append($0); return false }
            var low = 0
            var high = lines.count - 1
            while low < high {
                if !lineUnitsEqual(buffer, lines[low], lines[high]) { return true }
                low += 1
                high -= 1
            }
            return false
        }
    }
}
