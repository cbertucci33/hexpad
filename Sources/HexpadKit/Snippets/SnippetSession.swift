import Foundation

/// A snippet body expanded into plain text plus the positions of its
/// placeholders.
///
/// `$1`...`$9` are placeholders, `$0` marks the final caret, and `\$` escapes a
/// literal dollar sign. Parsing never fails: anything that is not a recognized
/// marker stays as literal text.
public struct SnippetSession: Equatable {

    /// The body with placeholders removed and `\$` unescaped to `$`.
    public let insertedText: String

    /// Empty-length UTF-16 ranges in `insertedText`, one per `$1`...`$9`
    /// occurrence, sorted by location.
    public let placeholderRanges: [NSRange]

    /// UTF-16 offset of the `$0` marker in `insertedText`, or nil when absent.
    public let finalCaret: Int?

    /// Parses `body`, collecting placeholder and final-caret positions.
    public init(body: String) {
        let units = Array(body.utf16)
        var output: [UInt16] = []
        output.reserveCapacity(units.count)
        var ranges: [NSRange] = []
        var caret: Int?

        var index = 0
        while index < units.count {
            let unit = units[index]
            let nextIndex = index + 1
            let next = nextIndex < units.count ? units[nextIndex] : nil

            if unit == Marker.backslash {
                if next == Marker.dollar {
                    output.append(Marker.dollar)
                    index += 2
                } else {
                    output.append(Marker.backslash)
                    index += 1
                }
            } else if unit == Marker.dollar {
                if let next, next >= Marker.digitOne, next <= Marker.digitNine {
                    ranges.append(NSRange(location: output.count, length: 0))
                    index += 2
                } else if next == Marker.digitZero {
                    caret = output.count
                    index += 2
                } else {
                    output.append(Marker.dollar)
                    index += 1
                }
            } else {
                output.append(unit)
                index += 1
            }
        }

        insertedText = String(decoding: output, as: UTF16.self)
        placeholderRanges = ranges
        finalCaret = caret
    }

    /// The first placeholder range at or after `location`, without wrapping.
    public func nextPlaceholder(after location: Int) -> NSRange? {
        placeholderRanges.first { $0.location >= location }
    }

    /// The last placeholder range before `location`, without wrapping.
    public func previousPlaceholder(before location: Int) -> NSRange? {
        placeholderRanges.last { $0.location < location }
    }

    /// UTF-16 code units that carry special meaning in a snippet body.
    private enum Marker {
        static let backslash: UInt16 = 0x5C
        static let dollar: UInt16 = 0x24
        static let digitZero: UInt16 = 0x30
        static let digitOne: UInt16 = 0x31
        static let digitNine: UInt16 = 0x39
    }
}
