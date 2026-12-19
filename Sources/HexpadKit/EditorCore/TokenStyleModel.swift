import Foundation
#if canImport(AppKit)
import AppKit
#endif

public struct TokenStyleModel {

    /// The document text the ranges are valid against.
    public private(set) var text: String

    /// The styled ranges, persisted independently of the text.
    public private(set) var tokenStyleState: TokenStyleState

    /// Creates a model, dropping or clipping ranges the text cannot hold.
    public init(text: String, tokenStyleState: TokenStyleState = TokenStyleState()) {
        self.text = text
        self.tokenStyleState = tokenStyleState.revalidated(in: text)
    }

    /// Whether no range is styled.
    public var isEmpty: Bool { tokenStyleState.isEmpty }

    /// The ranges carrying `style`.
    public func ranges(for style: Int) -> [NSRange] {
        tokenStyleState.ranges(for: style)
    }

    /// Whether `style` has at least one range.
    public func hasRanges(for style: Int) -> Bool {
        tokenStyleState.hasRanges(for: style)
    }

    /// Every styled range across every style, sorted and merged.
    public var allRanges: [NSRange] { tokenStyleState.allRanges }

    // MARK: - Mutations

    /// Styles `range`, clipping it to the document.
    ///
    /// - Returns: `true` when the state changed.
    @discardableResult
    public mutating func style(_ range: NSRange, as style: Int) -> Bool {
        guard let clipped = TokenStyleState.clip(range, to: (text as NSString).length) else {
            return false
        }
        return tokenStyleState.add(clipped, style: style)
    }

    /// Styles every occurrence of `token`, matching Notepad++'s
    /// "Style All Occurrences of Token".
    ///
    /// Word-like tokens match whole words only (`foo` does not match inside
    /// `foobar`). Selections containing punctuation or whitespace are matched
    /// literally, so styling `a + b` styles exactly that text.
    ///
    /// - Returns: `true` when the state changed.
    @discardableResult
    public mutating func styleAllOccurrences(of token: String, as style: Int) -> Bool {
        let ranges = TokenStyleModel.occurrenceRanges(of: token, in: text)
        guard !ranges.isEmpty else { return false }
        var changed = false
        for range in ranges where tokenStyleState.add(range, style: style) {
            changed = true
        }
        return changed
    }

    /// Removes every range carrying `style`.
    @discardableResult
    public mutating func removeAll(style: Int) -> Bool {
        tokenStyleState.removeAll(style: style)
    }

    /// Removes every styled range.
    @discardableResult
    public mutating func removeAll() -> Bool {
        tokenStyleState.removeAll()
    }

    // MARK: - Navigation

    /// The next styled range of `style` strictly after `location`, wrapping.
    ///
    /// A caret inside a styled range therefore advances to the following
    /// range; with a single range the same range's start is returned.
    public func nextRange(for style: Int, after location: Int) -> NSRange? {
        let ranges = tokenStyleState.ranges(for: style)
        return ranges.first { $0.location > location } ?? ranges.first
    }

    /// The previous styled range of `style` wholly before `location`, wrapping.
    ///
    /// Using the range's end rather than its start means a caret in the middle
    /// of a range jumps to the previous range, not back to the one it is in.
    public func previousRange(for style: Int, before location: Int) -> NSRange? {
        let ranges = tokenStyleState.ranges(for: style)
        return ranges.last { $0.location + $0.length <= location } ?? ranges.last
    }

    // MARK: - Copying

    /// The text of every range carrying `style`, in document order, separated
    /// by newlines. `nil` when the style is empty.
    public func styledText(for style: Int) -> String? {
        let ranges = tokenStyleState.ranges(for: style)
        guard !ranges.isEmpty else { return nil }
        let sourceText = text as NSString
        return ranges
            .filter { $0.location + $0.length <= sourceText.length }
            .map { sourceText.substring(with: $0) }
            .joined(separator: "\n")
    }

    /// The text of every styled range across all styles, each stretch once.
    public func allStyledText() -> String? {
        let ranges = tokenStyleState.allRanges
        guard !ranges.isEmpty else { return nil }
        let sourceText = text as NSString
        return ranges
            .filter { $0.location + $0.length <= sourceText.length }
            .map { sourceText.substring(with: $0) }
            .joined(separator: "\n")
    }

    // MARK: - Remapping

    /// The state remapped across `edit`, without adopting the new text.
    public func remappedState(for edit: FoldTextEdit, in newText: String) -> TokenStyleState {
        tokenStyleState.remapped(from: text, for: edit, to: newText)
    }

    /// A new model over `newText` with the ranges remapped across `edit`.
    public func remapped(for edit: FoldTextEdit, in newText: String) -> TokenStyleModel {
        TokenStyleModel(text: newText,
                        tokenStyleState: remappedState(for: edit, in: newText))
    }

    /// Applies an edit: remaps the ranges and adopts `newText`.
    public mutating func remap(for edit: FoldTextEdit, in newText: String) {
        tokenStyleState = remappedState(for: edit, in: newText)
        text = newText
    }

    /// Adopts `newText` without an edit, clipping ranges that still fit.
    public mutating func updateText(_ newText: String) {
        text = newText
        tokenStyleState = tokenStyleState.revalidated(in: newText)
    }

    /// The state revalidated against `newText`.
    public func revalidatedState(in newText: String) -> TokenStyleState {
        tokenStyleState.revalidated(in: newText)
    }

    // MARK: - Occurrence search

    /// All non-overlapping occurrences of `token` in `text`.
    ///
    /// Word-like tokens (alphanumerics plus `_`) require word boundaries;
    /// anything else is matched as literal text.
    public static func occurrenceRanges(of token: String, in text: String) -> [NSRange] {
        let sourceText = text as NSString
        let tokenLength = (token as NSString).length
        guard tokenLength > 0, sourceText.length >= tokenLength else { return [] }

        let wholeWord = isWordToken(token)
        var result: [NSRange] = []
        var searchLocation = 0

        while searchLocation <= sourceText.length - tokenLength {
            let searchRange = NSRange(location: searchLocation,
                                      length: sourceText.length - searchLocation)
            let found = sourceText.range(of: token, options: [], range: searchRange)
            guard found.location != NSNotFound else { break }
            if !wholeWord || isWholeWord(found, in: sourceText) {
                result.append(found)
            }
            searchLocation = found.location + max(1, found.length)
        }
        return result
    }

    private static func isWordToken(_ token: String) -> Bool {
        let sourceText = token as NSString
        guard sourceText.length > 0 else { return false }
        for index in 0..<sourceText.length where !isWordCharacter(sourceText.character(at: index)) {
            return false
        }
        return true
    }

    private static func isWholeWord(_ range: NSRange, in text: NSString) -> Bool {
        if range.location > 0, isWordCharacter(text.character(at: range.location - 1)) {
            return false
        }
        let end = range.location + range.length
        if end < text.length, isWordCharacter(text.character(at: end)) {
            return false
        }
        return true
    }

    private static func isWordCharacter(_ unit: unichar) -> Bool {
        guard let scalar = UnicodeScalar(unit) else { return false }
        return wordCharacters.contains(scalar)
    }

    private static let wordCharacters = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "_"))
}

/// Theme-aware background colours for the five token styles.
///
/// The palette derives every colour from the system accent hue so the editor's
/// built-in themes stay coherent: the five styles rotate that hue by
/// `0 / 0.28 / 0.50 / 0.68 / 0.85`, with a lower brightness on light themes and
/// a higher one on dark themes. Alpha stays low (0.22 light, 0.30 dark) so the
/// text underneath remains readable.
public enum TokenStylePalette {

    /// The five background colours in style order.
    public static func colors(for theme: Theme) -> [NSColor] {
        let accent = NSColor.controlAccentColor.usingColorSpace(.deviceRGB)
            ?? NSColor.systemBlue.usingColorSpace(.deviceRGB)
            ?? NSColor.blue
        let baseHue = accent.hueComponent
        let dark = luminance(theme.background) < 0.5
        let saturation: CGFloat = dark ? 0.70 : 0.65
        let brightness: CGFloat = dark ? 0.95 : 0.75
        let alpha: CGFloat = dark ? 0.30 : 0.22
        let offsets: [CGFloat] = [0, 0.28, 0.50, 0.68, 0.85]

        return offsets.map { offset in
            var hue = (baseHue + offset).truncatingRemainder(dividingBy: 1)
            if hue < 0 { hue += 1 }
            return NSColor(hue: hue,
                           saturation: saturation,
                           brightness: brightness,
                           alpha: alpha)
        }
    }

    /// The background colour for `style`, or `nil` outside 1...5.
    public static func color(for style: Int, theme: Theme) -> NSColor? {
        let colors = colors(for: theme)
        guard style >= 1, style <= colors.count else { return nil }
        return colors[style - 1]
    }

    private static func luminance(_ color: NSColor) -> CGFloat {
        let rgb = color.usingColorSpace(.deviceRGB) ?? NSColor.white
        return 0.2126 * rgb.redComponent
            + 0.7152 * rgb.greenComponent
            + 0.0722 * rgb.blueComponent
    }
}
