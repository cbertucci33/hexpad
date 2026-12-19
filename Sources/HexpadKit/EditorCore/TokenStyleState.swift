import AppKit
import Foundation

/// The user's five token styles for one document.
///
/// Styles are range-oriented rather than line-oriented: each style is a list of
/// UTF-16 ranges that follow the text through edits. Notepad++ exposes five
/// named styles (1-5); this value keeps them keyed by that 1-based number and
/// preserves the invariant that one styled range belongs to exactly one style.
///
/// The state is independent of any document text. ``TokenStyleModel`` validates
/// it against the text it is built with, and the session projection stores only
/// offsets so a style can be restored before (or after) its text.
public struct TokenStyleState: Equatable {

    /// The styles Notepad++ exposes, 1-based.
    public static let styleNumbers = 1...5

    /// Number of usable styles.
    public static var styleCount: Int { styleNumbers.count }

    /// Ranges per style. Styles with no ranges are omitted.
    private var styles: [Int: [NSRange]]

    /// Creates a state, normalizing every style's ranges.
    ///
    /// Ranges are sorted, contiguous or overlapping ranges in the same style
    /// are merged, and empty/invalid entries are dropped. Overlaps *across*
    /// styles are left untouched here (decoded session data may contain them);
    /// ``add(_:style:)`` resolves them at edit time.
    public init(styles: [Int: [NSRange]] = [:]) {
        self.styles = TokenStyleState.normalized(styles)
    }

    /// Whether no range carries a style.
    public var isEmpty: Bool { styles.isEmpty }

    /// Total number of styled ranges across every style.
    public var styledRangeCount: Int {
        styles.values.reduce(0) { $0 + $1.count }
    }

    /// The ranges carrying `style`, in ascending order.
    public func ranges(for style: Int) -> [NSRange] {
        styles[style] ?? []
    }

    /// Whether `style` has at least one range.
    public func hasRanges(for style: Int) -> Bool {
        !(styles[style] ?? []).isEmpty
    }

    /// Every styled range, sorted by location. Ties prefer the lower style
    /// number so rendering and copying are deterministic.
    public var styledRanges: [(style: Int, range: NSRange)] {
        styles.flatMap { style, ranges in
            ranges.map { (style: style, range: $0) }
        }
        .sorted { lhs, rhs in
            if lhs.range.location != rhs.range.location {
                return lhs.range.location < rhs.range.location
            }
            return lhs.style < rhs.style
        }
    }

    /// The union of every style's ranges, sorted and merged.
    ///
    /// Used by the "all styles" copy command: each stretch of text appears once
    /// even when two styles ever overlapped.
    public var allRanges: [NSRange] {
        TokenStyleState.merged(styles.values.flatMap { $0 })
    }

    /// Applies `style` to `range`.
    ///
    /// A range can carry only one style, so any overlap in another style is
    /// removed (whole ranges, not slices) before the new range is merged into
    /// its own style. This keeps the copy commands from duplicating text.
    ///
    /// - Returns: `true` when the state changed.
    @discardableResult
    public mutating func add(_ range: NSRange, style: Int) -> Bool {
        guard TokenStyleState.styleNumbers.contains(style),
              range.location != NSNotFound,
              range.location >= 0,
              range.length > 0 else { return false }

        var changed = false
        for other in TokenStyleState.styleNumbers where other != style {
            guard let existing = styles[other] else { continue }
            let filtered = existing.filter { !TokenStyleState.intersects($0, range) }
            guard filtered.count != existing.count else { continue }
            changed = true
            if filtered.isEmpty {
                styles.removeValue(forKey: other)
            } else {
                styles[other] = filtered
            }
        }

        let existing = styles[style] ?? []
        let merged = TokenStyleState.merged(existing + [range])
        if merged != existing {
            styles[style] = merged
            changed = true
        }
        return changed
    }

    /// Removes every range carrying `style`.
    ///
    /// - Returns: `true` when the style had any ranges.
    @discardableResult
    public mutating func removeAll(style: Int) -> Bool {
        styles.removeValue(forKey: style) != nil
    }

    /// Removes every styled range in every style.
    ///
    /// - Returns: `true` when anything was removed.
    @discardableResult
    public mutating func removeAll() -> Bool {
        guard !styles.isEmpty else { return false }
        styles.removeAll()
        return true
    }

    // MARK: - Validity

    /// Drops or clips ranges that fall outside `text`.
    public func revalidated(in text: String) -> TokenStyleState {
        let length = (text as NSString).length
        var clipped: [Int: [NSRange]] = [:]
        for (style, ranges) in styles {
            let valid = ranges.compactMap { TokenStyleState.clip($0, to: length) }
            if !valid.isEmpty {
                clipped[style] = valid
            }
        }
        return TokenStyleState(styles: clipped)
    }

    // MARK: - Edit remapping

    /// Remaps every styled range across an edit.
    ///
    /// This is a pure function mirroring ``BookmarkState/remapped(from:for:to:)``:
    /// the edit is expressed in pre-edit UTF-16 offsets and `newText` is the
    /// document after the edit.
    ///
    /// - A range entirely before the edit is unchanged.
    /// - A range entirely after the edit shifts by the edit's delta.
    /// - An insertion inside a range extends it; an insertion at its start
    ///   shifts it, so newly typed text is not retroactively styled.
    /// - A deletion or replacement that covers the whole range drops it;
    ///   partial overlaps shrink or grow the surviving portion.
    public func remapped(from oldText: String,
                         for edit: FoldTextEdit,
                         to newText: String) -> TokenStyleState {
        let newLength = (newText as NSString).length
        var mapped: [Int: [NSRange]] = [:]

        for (style, ranges) in styles {
            let result = ranges.compactMap { range -> NSRange? in
                TokenStyleState.map(range, through: edit, newLength: newLength)
            }
            if !result.isEmpty {
                mapped[style] = TokenStyleState.merged(result)
            }
        }
        return TokenStyleState(styles: mapped)
    }

    // MARK: - Helpers

    /// Maps one range through a single edit.
    static func map(_ range: NSRange,
                    through edit: FoldTextEdit,
                    newLength: Int) -> NSRange? {
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        let start = range.location
        let end = range.location + range.length
        let editStart = edit.location
        let editEnd = edit.location + edit.replacedLength
        let delta = edit.insertedLength - edit.replacedLength

        let mappedStart: Int
        let mappedEnd: Int

        if end <= editStart {
            // Entirely before the edit.
            mappedStart = start
            mappedEnd = end
        } else if start >= editEnd {
            // Entirely after the edit (including an insertion at the range
            // start, which shifts the range rather than absorbing the new text).
            mappedStart = start + delta
            mappedEnd = end + delta
        } else {
            // The edit overlaps the range.
            mappedStart = start < editStart ? start : editStart
            if end >= editEnd {
                mappedEnd = end + delta
            } else {
                mappedEnd = editStart + edit.insertedLength
            }
        }

        let clampedStart = min(max(0, mappedStart), newLength)
        let clampedEnd = min(max(clampedStart, mappedEnd), newLength)
        guard clampedEnd > clampedStart else { return nil }
        return NSRange(location: clampedStart, length: clampedEnd - clampedStart)
    }

    /// Sorts ranges and merges overlapping or touching ones.
    static func merged(_ ranges: [NSRange]) -> [NSRange] {
        let sorted = ranges
            .filter { $0.location != NSNotFound && $0.location >= 0 && $0.length > 0 }
            .sorted { $0.location < $1.location }
        var result: [NSRange] = []
        for range in sorted {
            if let last = result.last,
               range.location <= last.location + last.length {
                let end = max(last.location + last.length, range.location + range.length)
                result[result.count - 1] = NSRange(location: last.location,
                                                   length: end - last.location)
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// Groups ranges by valid style and normalizes each style's list.
    static func normalized(_ styles: [Int: [NSRange]]) -> [Int: [NSRange]] {
        var result: [Int: [NSRange]] = [:]
        for (style, ranges) in styles where TokenStyleState.styleNumbers.contains(style) {
            let merged = TokenStyleState.merged(ranges)
            if !merged.isEmpty {
                result[style] = merged
            }
        }
        return result
    }

    static func intersects(_ lhs: NSRange, _ rhs: NSRange) -> Bool {
        NSIntersectionRange(lhs, rhs).length > 0
    }

    static func clip(_ range: NSRange, to length: Int) -> NSRange? {
        guard range.location != NSNotFound, range.location >= 0, range.length > 0 else { return nil }
        let start = min(range.location, length)
        let end = min(range.location + range.length, length)
        guard end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }
}

// MARK: - Session persistence

extension TokenStyleState {

    /// JSON-ready projection nested under `editorState.tokenStyles`.
    ///
    /// The projection is offsets per style, not text, and styles are emitted in
    /// ascending order with each style's ranges sorted, so repeated saves are
    /// byte-identical. A state written before this slice has no key and restores
    /// empty.
    func toSessionData() -> [String: Any] {
        var styles: [String: [[Int]]] = [:]
        for style in TokenStyleState.styleNumbers.sorted() {
            let ranges = self.styles[style] ?? []
            guard !ranges.isEmpty else { continue }
            styles[String(style)] = ranges.map { [$0.location, $0.length] }
        }
        return ["styles": styles]
    }

    /// Restores a state written by ``toSessionData()``.
    ///
    /// Malformed styles and ranges are skipped individually. Out-of-bounds
    /// ranges are clipped when a ``TokenStyleModel`` is built over the live text,
    /// because session data deliberately does not carry the text.
    static func fromSessionData(_ data: [String: Any]?) -> TokenStyleState {
        guard let data,
              let rawStyles = data["styles"] as? [String: Any] else {
            return TokenStyleState()
        }

        var decoded: [Int: [NSRange]] = [:]
        for (key, value) in rawStyles {
            guard let style = Int(key),
                  TokenStyleState.styleNumbers.contains(style),
                  let entries = value as? [Any] else { continue }

            var ranges: [NSRange] = []
            for entry in entries {
                guard let pair = entry as? [Any],
                      pair.count == 2,
                      let location = intValue(pair[0]),
                      let length = intValue(pair[1]),
                      location >= 0,
                      length > 0 else { continue }
                ranges.append(NSRange(location: location, length: length))
            }
            if !ranges.isEmpty {
                decoded[style] = ranges
            }
        }
        return TokenStyleState(styles: decoded)
    }

    // JSONSerialization hands numbers back as NSNumber; callers may also supply
    // native Swift numbers. Accept both.
    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        return (value as? NSNumber)?.intValue
    }
}

/// The five token styles of one document, kept in step with its current text.
///
/// Like ``BookmarkModel`` this model is pure and Kit-side: it owns the text only
/// to answer range questions and to run occurrence searches. The app layer
/// renders ``tokenStyleState`` and routes edits through ``remap(for:in:)``.
