import Foundation

/// Notepad++ "Extended" search-mode escapes.
///
/// Extended mode is a literal search whose query first has a small set of
/// backslash escapes expanded. It is deliberately not a regex dialect: the
/// translated string is handed to `SearchEngine` with `.regex` off, so
/// characters such as `.` or `*` keep their literal meaning.
public enum ExtendedSearch {

    /// Expands `\n`, `\r`, `\t`, `\0`, `\xHH` and `\\` and leaves every other
    /// backslash sequence exactly as typed. Preserving unknown escapes keeps a
    /// Windows path or a regex-looking query searchable without surprises.
    public static func translate(_ pattern: String) -> String {
        guard pattern.contains("\\") else { return pattern }

        let characters = Array(pattern)
        var result = String()
        result.reserveCapacity(characters.count)

        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character == "\\" else {
                result.append(character)
                index += 1
                continue
            }

            // A trailing backslash has nothing to escape.
            guard index + 1 < characters.count else {
                result.append(character)
                index += 1
                continue
            }

            index = appendExpansion(of: characters, escapingAt: index, to: &result)
        }

        return result
    }

    /// Escapes that expand to a single character. Everything else is either
    /// `\xHH` or an unknown escape that stays verbatim.
    private static let simpleEscapes: [Character: Character] = [
        "n": "\n",
        "r": "\r",
        "t": "\t",
        "0": "\0",
        "\\": "\\"
    ]

    /// Expands the backslash escape starting at `index` (which points at the
    /// backslash) and returns the index just past the characters it consumed.
    private static func appendExpansion(of characters: [Character],
                                        escapingAt index: Int,
                                        to result: inout String) -> Int {
        let escaped = characters[index + 1]
        if let expanded = simpleEscapes[escaped] {
            result.append(expanded)
            return index + 2
        }
        if escaped == "x" {
            return appendHexEscape(of: characters, escapingAt: index, to: &result)
        }
        result.append(characters[index])
        result.append(escaped)
        return index + 2
    }

    /// Expands `\xHH` when exactly two hex digits follow; a short or malformed
    /// escape stays verbatim, matching the "unknown escape" rule.
    private static func appendHexEscape(of characters: [Character],
                                        escapingAt index: Int,
                                        to result: inout String) -> Int {
        if index + 3 < characters.count,
           let high = hexValue(characters[index + 2]),
           let low = hexValue(characters[index + 3]),
           let scalar = UnicodeScalar(high * 16 + low) {
            result.unicodeScalars.append(scalar)
            return index + 4
        }
        result.append(characters[index])
        result.append(characters[index + 1])
        return index + 2
    }

    private static func hexValue(_ character: Character) -> Int? {
        guard let ascii = character.asciiValue else { return nil }
        switch ascii {
        case 48...57: return Int(ascii - 48)       // 0-9
        case 65...70: return Int(ascii - 55)       // A-F
        case 97...102: return Int(ascii - 87)      // a-f
        default: return nil
        }
    }
}
