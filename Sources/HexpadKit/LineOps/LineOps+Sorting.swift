import Foundation

extension LineOps {

    // MARK: - N++ Line Operations expansion

    /// Sort lines containing integers by numeric value, ascending.
    ///
    /// Lines are compared segment by segment: runs of digits compare by value
    /// and text runs compare lexically, so `xyz11` follows `xyz9` and an IP
    /// address is ordered octet by octet. Lines with no digits keep their
    /// relative order and are placed after every numeric line.
    public static func sortLinesIntegerAscending(_ text: String) -> String {
        sortLinesNumerically(text,
                             ascending: true,
                             key: integerKey,
                             compare: compareIntegerKeys)
    }

    /// Sort lines containing integers by numeric value, descending.
    ///
    /// Non-numeric lines still trail the numeric lines (in relative order);
    /// only the numeric portion is reversed.
    public static func sortLinesIntegerDescending(_ text: String) -> String {
        sortLinesNumerically(text,
                             ascending: false,
                             key: integerKey,
                             compare: compareIntegerKeys)
    }

    /// Sort lines containing decimal numbers by value, ascending.
    ///
    /// A decimal key is every signed integer or dot-decimal number on the line,
    /// so `10.234` sorts after `9.876` while plain integers keep working too.
    /// Lines with no numbers trail the rest in relative order.
    public static func sortLinesDecimalAscending(_ text: String) -> String {
        sortLinesNumerically(text,
                             ascending: true,
                             key: decimalKey,
                             compare: compareDecimalKeys)
    }

    /// Sort lines containing decimal numbers by value, descending.
    public static func sortLinesDecimalDescending(_ text: String) -> String {
        sortLinesNumerically(text,
                             ascending: false,
                             key: decimalKey,
                             compare: compareDecimalKeys)
    }

    /// Sorts lines by character count, shortest first (N++ `Sort Lines By
    /// Length Ascending`). Equal-length lines keep their document order.
    public static func sortLinesByLengthAscending(_ text: String) -> String {
        sortLinesByLength(text, ascending: true)
    }

    /// Sorts lines by character count, longest first (N++ `Sort Lines By
    /// Length Descending`). The N++ macro command list pins both directions.
    public static func sortLinesByLengthDescending(_ text: String) -> String {
        sortLinesByLength(text, ascending: false)
    }

    /// N++ `Sort Lines Lex. Ascending Ignoring Case`. Compares lowercased lines
    /// by character codepoint and keeps original order on ties. This is a
    /// dedicated, explicitly named counterpart to `sortAscending` so callers
    /// can ask for the N++ command by name.
    public static func sortLinesLexicographicallyIgnoringCaseAscending(_ text: String) -> String {
        sortLinesCaseInsensitive(text, ascending: true)
    }

    /// N++ `Sort Lines Lex. Descending Ignoring Case`; see the ascending form
    /// for the comparison rule.
    public static func sortLinesLexicographicallyIgnoringCaseDescending(_ text: String) -> String {
        sortLinesCaseInsensitive(text, ascending: false)
    }

    /// N++ `Sort Lines Lexicographically Ascending`. Compares lines by UTF-16
    /// code units (case-sensitive), keeping original order on ties.
    public static func sortLinesLexicographicallyAscending(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.utf16
                let right = rhs.element.utf16
                if left.elementsEqual(right) { return lhs.offset < rhs.offset }
                return left.lexicographicallyPrecedes(right)
            }
            .map(\.element)
            .joined(separator: "\n")
    }

    /// N++ `Sort Lines Lexicographically Descending`. Compares lines by UTF-16
    /// code units (case-sensitive), keeping original order on ties.
    public static func sortLinesLexicographicallyDescending(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.utf16
                let right = rhs.element.utf16
                if left.elementsEqual(right) { return lhs.offset < rhs.offset }
                return right.lexicographicallyPrecedes(left)
            }
            .map(\.element)
            .joined(separator: "\n")
    }

    /// Sorts by decimal numbers that use a comma as the decimal separator
    /// (N++ `Sort Lines As Decimals (Comma) Ascending`). Shares the value
    /// comparison of the existing dot-decimal sort; lines with no number trail
    /// the numeric ones in relative order.
    public static func sortLinesDecimalCommaAscending(_ text: String) -> String {
        sortLinesNumerically(text,
                             ascending: true,
                             key: decimalCommaKey,
                             compare: compareDecimalKeys)
    }

    /// Descending comma-decimal sort; see the ascending form for the key rule.
    public static func sortLinesDecimalCommaDescending(_ text: String) -> String {
        sortLinesNumerically(text,
                             ascending: false,
                             key: decimalCommaKey,
                             compare: compareDecimalKeys)
    }

    /// Locale-aware ascending sort (N++ `Sort Lines In Locale Order
    /// Ascending`). `localizedStandardCompare` is the Foundation equivalent of
    /// N++'s linguistic flags: it is case-insensitive and treats digit runs as
    /// numbers, and it follows the user's current locale.
    public static func sortLinesLocaleAwareAscending(_ text: String) -> String {
        sortLinesLocaleAware(text, ascending: true)
    }

    /// Locale-aware descending sort; see the ascending form for the rule.
    public static func sortLinesLocaleAwareDescending(_ text: String) -> String {
        sortLinesLocaleAware(text, ascending: false)
    }

    // MARK: - Wave 5A sort helpers

    private static func sortLinesByLength(_ text: String, ascending: Bool) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.count
                let right = rhs.element.count
                if left == right { return lhs.offset < rhs.offset }
                return ascending ? left < right : left > right
            }
            .map(\.element)
            .joined(separator: "\n")
    }

    private static func sortLinesCaseInsensitive(_ text: String, ascending: Bool) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.lowercased()
                let right = rhs.element.lowercased()
                if left == right { return lhs.offset < rhs.offset }
                return ascending ? left < right : left > right
            }
            .map(\.element)
            .joined(separator: "\n")
    }

    private static func sortLinesLocaleAware(_ text: String, ascending: Bool) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated()
            .sorted { lhs, rhs in
                let result = lhs.element.localizedStandardCompare(rhs.element)
                if result == .orderedSame { return lhs.offset < rhs.offset }
                return ascending ? result == .orderedAscending : result == .orderedDescending
            }
            .map(\.element)
            .joined(separator: "\n")
    }

    /// Comma-decimal key: reuses the dot-decimal regex by reading a comma as
    /// the decimal mark, then parses with `Decimal` exactly like the existing
    /// dot-decimal sort.
    private static func decimalCommaKey(for line: String) -> [Decimal]? {
        let pattern = "[-+]?[0-9]+(?:,[0-9]+)?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsText = line as NSString
        let values = regex.matches(in: line, range: NSRange(location: 0, length: nsText.length))
            .compactMap { Decimal(string: nsText.substring(with: $0.range).replacingOccurrences(of: ",", with: ".")) }
        return values.isEmpty ? nil : values
    }

    /// Deterministic generator used by `randomizeLines(seed:)` so tests and
    /// macro replay can pin a shuffle without depending on the system RNG.
    struct SeededRandomNumberGenerator: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        }

        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 31)
        }
    }

    // MARK: - N++ sort and trim helpers

    /// One alternating run of digits or other characters in a line.
    private struct NumericSegment {
        let text: String
        let isNumeric: Bool

        /// Digit run without leading zeroes, so `0010` compares equal to `10`.
        var normalizedDigits: String {
            let significant = text.drop(while: { $0 == "0" })
            return significant.isEmpty ? "0" : String(significant)
        }
    }

    private static func integerSegments(in line: String) -> [NumericSegment] {
        var segments: [NumericSegment] = []
        var current = ""
        var currentIsNumeric = false
        for character in line {
            let isDigit = character.isASCII && character.isNumber
            if current.isEmpty {
                current = String(character)
                currentIsNumeric = isDigit
            } else if isDigit == currentIsNumeric {
                current.append(character)
            } else {
                segments.append(NumericSegment(text: current, isNumeric: currentIsNumeric))
                current = String(character)
                currentIsNumeric = isDigit
            }
        }
        if !current.isEmpty {
            segments.append(NumericSegment(text: current, isNumeric: currentIsNumeric))
        }
        return segments
    }

    /// `nil` marks a line with no integer content; those lines sort last.
    private static func integerKey(for line: String) -> [NumericSegment]? {
        let segments = integerSegments(in: line)
        return segments.contains { $0.isNumeric } ? segments : nil
    }

    private static func compareIntegerKeys(_ lhs: [NumericSegment],
                                           _ rhs: [NumericSegment]) -> ComparisonResult {
        for (left, right) in zip(lhs, rhs) {
            let result: ComparisonResult
            if left.isNumeric && right.isNumeric {
                let leftDigits = left.normalizedDigits
                let rightDigits = right.normalizedDigits
                if leftDigits.count != rightDigits.count {
                    result = leftDigits.count < rightDigits.count ? .orderedAscending : .orderedDescending
                } else if leftDigits == rightDigits {
                    result = .orderedSame
                } else {
                    result = leftDigits < rightDigits ? .orderedAscending : .orderedDescending
                }
            } else if left.isNumeric != right.isNumeric {
                // A text prefix sorts before a numeric one, matching N++.
                result = left.isNumeric ? .orderedDescending : .orderedAscending
            } else if left.text == right.text {
                result = .orderedSame
            } else {
                result = left.text < right.text ? .orderedAscending : .orderedDescending
            }
            if result != .orderedSame { return result }
        }
        if lhs.count == rhs.count { return .orderedSame }
        return lhs.count < rhs.count ? .orderedAscending : .orderedDescending
    }

    /// Every signed integer or dot-decimal number found on a line.
    private static func decimalValues(in line: String) -> [Decimal] {
        let pattern = "[-+]?[0-9]+(?:\\.[0-9]+)?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsText = line as NSString
        return regex.matches(in: line, range: NSRange(location: 0, length: nsText.length))
            .compactMap { Decimal(string: nsText.substring(with: $0.range)) }
    }

    private static func decimalKey(for line: String) -> [Decimal]? {
        let values = decimalValues(in: line)
        return values.isEmpty ? nil : values
    }

    private static func compareDecimalKeys(_ lhs: [Decimal], _ rhs: [Decimal]) -> ComparisonResult {
        for (left, right) in zip(lhs, rhs) {
            if left < right { return .orderedAscending }
            if left > right { return .orderedDescending }
        }
        if lhs.count == rhs.count { return .orderedSame }
        return lhs.count < rhs.count ? .orderedAscending : .orderedDescending
    }

    /// Stable numeric driver: lines with a key come first, lines without one
    /// keep their original order at the end in both directions. Ties also
    /// keep original order.
    private static func sortLinesNumerically<Key>(_ text: String,
                                                  ascending: Bool,
                                                  key: (String) -> Key?,
                                                  compare: (Key, Key) -> ComparisonResult) -> String {
        let lines = text.components(separatedBy: "\n")
        let keyed = lines.enumerated().map { (index: $0.offset, line: $0.element, key: key($0.element)) }
        let sorted = keyed.sorted { lhs, rhs in
            switch (lhs.key, rhs.key) {
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lhs.index < rhs.index
            case let (.some(lKey), .some(rKey)):
                let result = compare(lKey, rKey)
                if result == .orderedSame { return lhs.index < rhs.index }
                return ascending ? result == .orderedAscending : result == .orderedDescending
            }
        }
        return sorted.map { $0.line }.joined(separator: "\n")
    }

    /// Whether the integer ascending/descending sort would reorder `text`.
    ///
    /// Same ordering rule as ``sortLinesNumerically``: keyed lines first in
    /// key order (ties keep index), keyless lines last in original order.
    static func sortLinesIntegerWouldChange(_ text: String, ascending: Bool) -> Bool {
        sortedOrderChanges(text, ascending: ascending, key: integerKey, compare: compareIntegerKeys)
    }

    /// Whether the dot-decimal ascending/descending sort would reorder `text`.
    static func sortLinesDecimalWouldChange(_ text: String, ascending: Bool) -> Bool {
        sortedOrderChanges(text, ascending: ascending, key: decimalKey, compare: compareDecimalKeys)
    }

    private static func sortedOrderChanges<Key>(_ text: String,
                                                ascending: Bool,
                                                key: (String) -> Key?,
                                                compare: (Key, Key) -> ComparisonResult) -> Bool {
        CommandApplicability.withUnits(text) { buffer in
            var previousKey: Key?
            var sawKeyless = false
            return CommandApplicability.forEachLine(buffer) { range in
                let slice = UnsafeBufferPointer(rebasing: buffer[range])
                guard let currentKey = key(CommandApplicability.decodeUnits(slice)) else {
                    sawKeyless = true
                    return false
                }
                if sawKeyless { return true }
                if let previousKey {
                    let result = compare(previousKey, currentKey)
                    if result != .orderedSame {
                        let inOrder = ascending ? result == .orderedAscending
                                                : result == .orderedDescending
                        if !inOrder { return true }
                    }
                }
                previousKey = currentKey
                return false
            }
        }
    }
}
