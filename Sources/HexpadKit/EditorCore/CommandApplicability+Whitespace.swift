import Foundation

extension CommandApplicability {
    // MARK: - Whitespace conversions

    /// Whether TAB to Space would convert anything.
    static func tabToSpaceChanges(_ text: String, leadingOnly: Bool) -> Bool {
        withUnits(text) { buffer in
            if !leadingOnly {
                return containsUnit(buffer, 0x09)
            }
            guard let base = buffer.baseAddress else { return false }
            var atLineStart = true
            var index = 0
            while index < buffer.count {
                let byte = base[index]
                index += 1
                if byte == 0x0A {
                    atLineStart = true
                    continue
                }
                guard atLineStart else { continue }
                if byte == 0x09 { return true }
                if byte != 0x20 { atLineStart = false }
            }
            return false
        }
    }

    /// Whether Space to TAB would consolidate any run of spaces onto a tab stop.
    static func spaceToTabChanges(_ text: String, leadingOnly: Bool) -> Bool {
        withUnits(text) { buffer in
            if hasNonASCIIUnit(buffer) {
                return text.split(separator: "\n", omittingEmptySubsequences: false).contains {
                    characterSpaceToTabChanges($0, leadingOnly: leadingOnly)
                }
            }
            return asciiSpaceToTabChanges(buffer, leadingOnly: leadingOnly)
        }
    }

    static func hasNonASCIIUnit(_ buffer: UnsafeBufferPointer<UInt16>) -> Bool {
        guard let base = buffer.baseAddress else { return false }
        var index = 0
        while index < buffer.count {
            if base[index] >= 0x80 { return true }
            index += 1
        }
        return false
    }

    /// Byte fast path for ASCII text: one byte is one column, like one
    /// `Character` in the transform.
    private static func asciiSpaceToTabChanges(_ buffer: UnsafeBufferPointer<UInt16>,
                                               leadingOnly: Bool) -> Bool {
        guard let base = buffer.baseAddress else { return false }
        let width = 4
        var column = 0
        var inLeading = true
        var run = 0
        var index = 0
        while index < buffer.count {
            let byte = base[index]
            index += 1
            if byte == 0x0A {
                if run >= width - (column % width) { return true }
                run = 0
                column = 0
                inLeading = true
                continue
            }
            if byte == 0x20, !leadingOnly || inLeading {
                run += 1
                continue
            }
            if run > 0 {
                if run >= width - (column % width) { return true }
                column += run
                run = 0
            }
            column += 1
            if byte != 0x20 && byte != 0x09 { inLeading = false }
        }
        if run >= width - (column % width) { return true }
        return false
    }

    private static func characterSpaceToTabChanges(_ line: Substring,
                                                   leadingOnly: Bool) -> Bool {
        let width = 4
        var column = 0
        var inLeading = true
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == " ", !leadingOnly || inLeading {
                var runEnd = line.index(after: index)
                while runEnd < line.endIndex, line[runEnd] == " " {
                    runEnd = line.index(after: runEnd)
                }
                let runLength = line.distance(from: index, to: runEnd)
                if runLength >= width - (column % width) { return true }
                column += runLength
                index = runEnd
            } else {
                column += 1
                if character != " " && character != "\t" { inLeading = false }
                index = line.index(after: index)
            }
        }
        return false
    }
}
