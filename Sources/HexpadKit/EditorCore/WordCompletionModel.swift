import Foundation

/// Pure word-completion suggestions drawn from the current document.
///
/// Scans `text` for maximal runs of word characters (ASCII letters, digits
/// and underscore), keeps every distinct word meeting the minimum length,
/// and returns those starting with the typed prefix. Purely functional: no
/// AppKit, no state.
public enum WordCompletionModel {

    public static let defaultMinimumLength = 2
    public static let defaultLimit = 20

    /// Suggestions for `prefix` taken from `text`.
    ///
    /// Returns `[]` for an empty prefix, a prefix shorter than
    /// `minimumLength`, or a non-positive `limit`. Words equal to `prefix`
    /// (case-insensitively) are excluded, since completing to the word
    /// already typed gains nothing. Results are sorted alphabetically
    /// case-insensitively and capped at `limit`.
    public static func suggestions(prefix: String,
                                   in text: String,
                                   minimumLength: Int,
                                   limit: Int = defaultLimit) -> [String] {
        guard !prefix.isEmpty,
              prefix.count >= minimumLength,
              limit > 0 else {
            return []
        }

        let lowerPrefix = prefix.lowercased()
        var seen = Set<String>()
        var matches: [String] = []
        var current = ""

        func flush() {
            guard !current.isEmpty else { return }
            let word = current
            current = ""
            guard word.count >= minimumLength, !seen.contains(word) else { return }
            seen.insert(word)
            let lowerWord = word.lowercased()
            guard lowerWord.hasPrefix(lowerPrefix), lowerWord != lowerPrefix else { return }
            matches.append(word)
        }

        for scalar in text.unicodeScalars {
            if isWordScalar(scalar) {
                current.unicodeScalars.append(scalar)
            } else {
                flush()
            }
        }
        flush()

        matches.sort { lhs, rhs in
            let lowerLHS = lhs.lowercased()
            let lowerRHS = rhs.lowercased()
            if lowerLHS != lowerRHS { return lowerLHS < lowerRHS }
            return lhs < rhs
        }
        return Array(matches.prefix(limit))
    }

    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (value >= 65 && value <= 90)      // A-Z
            || (value >= 97 && value <= 122)     // a-z
            || (value >= 48 && value <= 57)      // 0-9
            || value == 95                       // _
    }
}
