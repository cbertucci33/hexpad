import Foundation

/// Model for comment-only spell checking.
///
/// All ranges are UTF-16 `NSRange` values, matching `NSTextStorage`/AppKit
/// conventions and the `Token` ranges produced by `SyntaxTokenizer`.
public enum SpellCheckModel {

    /// Maximum UTF-8 byte count of text that will be spell-checked.
    public static let maxCheckedBytes = 1_000_000

    /// Maximum number of misspellings to collect.
    public static let maxMisspellings = 5_000

    /// Returns the ranges of comment tokens, sorted by location.
    public static func commentRanges(in tokens: [Token]) -> [NSRange] {
        tokens
            .filter { $0.type == .comment }
            .map(\.range)
            .sorted { lhs, rhs in
                if lhs.location != rhs.location {
                    return lhs.location < rhs.location
                }
                return lhs.length < rhs.length
            }
    }

    /// Finds misspellings within the given ranges of `text`.
    ///
    /// - Parameters:
    ///   - text: The full document text.
    ///   - ranges: UTF-16 ranges to check (typically comment ranges).
    ///   - checker: Returns misspelling ranges relative to the provided substring.
    /// - Returns: Absolute UTF-16 misspelling ranges, sorted by location.
    public static func misspellings(
        in text: String,
        ranges: [NSRange],
        checker: (String) -> [NSRange]
    ) -> [NSRange] {
        let utf8Count = text.utf8.count
        if utf8Count > maxCheckedBytes {
            return []
        }

        let nsText = text as NSString
        let utf16Count = nsText.length

        var result: [NSRange] = []
        result.reserveCapacity(min(ranges.count, maxMisspellings))

        for range in ranges {
            if result.count >= maxMisspellings {
                break
            }

            let lower = max(0, range.location)
            let upper = min(utf16Count, range.location + range.length)
            if lower >= upper {
                continue
            }

            let clampedLength = upper - lower
            let clamped = NSRange(location: lower, length: clampedLength)
            let substring = nsText.substring(with: clamped)
            let relativeMisses = checker(substring)

            for relative in relativeMisses {
                if result.count >= maxMisspellings {
                    break
                }
                guard isValidRelativeRange(relative, withinUTF16Length: clampedLength) else {
                    continue
                }
                result.append(
                    NSRange(location: clamped.location + relative.location, length: relative.length)
                )
            }
        }

        return result.sorted { lhs, rhs in
            if lhs.location != rhs.location {
                return lhs.location < rhs.location
            }
            return lhs.length < rhs.length
        }
    }

    /// Returns the first misspelling at or after `location`, or `nil`.
    public static func nextMisspelling(after location: Int, in misses: [NSRange]) -> NSRange? {
        misses.first { $0.location >= location }
    }

    /// Returns the last misspelling before `location`, or `nil`.
    public static func previousMisspelling(before location: Int, in misses: [NSRange]) -> NSRange? {
        misses.last { $0.location < location }
    }

    // MARK: - Private

    private static func isValidRelativeRange(_ range: NSRange, withinUTF16Length length: Int) -> Bool {
        guard range.location >= 0, range.length >= 0 else {
            return false
        }
        let upperBound = range.location + range.length
        guard upperBound >= range.location else {
            return false
        }
        return upperBound <= length
    }
}
