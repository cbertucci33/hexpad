import AppKit
import HexpadKit

/// Presentation state of a fold marker on one gutter line.
enum FoldMarkerState: Equatable {
    /// The fold is collapsed: content below the fold's first line is hidden.
    case collapsed

    /// The fold is expanded: the whole construct is drawn.
    case expanded

    /// Glyph the gutter draws for this state. `nil` lines draw nothing.
    var glyph: String {
        switch self {
        case .collapsed: return "▸"
        case .expanded: return "▾"
        }
    }
}

/// Derives gutter markers from a ``FoldModel``.
///
/// Markers are presentation, not state: the fold model remains the source of
/// truth for which ranges are foldable and which are collapsed. Keeping the
/// line mapping here (instead of inside the gutter) lets the editor container
/// and the gutter agree on exactly one marker per line without duplicating the
/// 1-based logical line math.
enum FoldMargin {

    /// One marker per logical line that starts a foldable range.
    ///
    /// `FoldModel.foldableRanges` sorts outer ranges before nested ranges at the
    /// same offset, so the first fold seen for a line is the one a gutter marker
    /// represents. Nesting deeper on the same line is still foldable through the
    /// model; it just shares the outer marker.
    static func markers(for model: FoldModel?) -> [Int: FoldMarkerState] {
        guard let model else { return [:] }

        var markers: [Int: FoldMarkerState] = [:]
        for fold in model.foldableRanges {
            // `startingLine(of:)` reads a build-time mapping computed in one
            // pass over the text, so deriving markers is O(folds) instead of
            // the old O(document) `GutterGeometry.logicalLine` scan per fold.
            let line = model.startingLine(of: fold)
            guard markers[line] == nil else { continue }
            markers[line] = model.isCollapsed(fold) ? .collapsed : .expanded
        }
        return markers
    }
}

/// Hides collapsed fold content and explicitly hidden lines from text layout
/// without touching the text storage.
///
/// The editor's incremental highlighting pipeline owns character attributes on
/// `DocumentModel.textStorage`. Zero-width fonts or clear foreground colours
/// would be overwritten by the next highlight pass, and replacing the storage
/// would break the shared buffer. Instead this layout-manager delegate swaps
/// the glyphs of hidden characters for null glyphs: layout gives them zero
/// advance and skips their line breaks, so folded or hidden lines disappear
/// from the rendered document while the model, tokenizer, selections, and undo
/// stack all keep operating on the full text.
///
/// Two independent masks share the delegate — one from ``FoldVisibility``, one
/// from ``HideLinesVisibility`` — because the editor must be able to hide a
/// fold and a user-hidden block at the same time. ``hiddenRanges`` is their
/// merged effective set; ``foldHiddenRanges`` keeps the fold mask separate for
/// callers that ask about folds specifically.
///
/// Call `setFoldHiddenRanges(_:)` / `setLineHiddenRanges(_:)` and then
/// invalidate glyphs/layout for the affected range (the editor container does
/// both).
final class FoldGlyphHider: NSObject, NSLayoutManagerDelegate {

    /// Document ranges whose glyphs layout suppresses because their fold is
    /// collapsed. Sorted, non-overlapping.
    private(set) var foldHiddenRanges: [NSRange] = []

    /// Document ranges whose glyphs layout suppresses because the user hid the
    /// lines (View > Hide Lines). Sorted, non-overlapping.
    private(set) var lineHiddenRanges: [NSRange] = []

    /// Effective hidden set: both masks merged. Sorted, non-overlapping.
    private(set) var hiddenRanges: [NSRange] = []

    /// Replaces the fold mask.
    ///
    /// - Returns: `true` when the effective hidden set changed, so callers can
    ///   skip a full layout invalidation when a fold toggle leaves visibility
    ///   alone.
    @discardableResult
    func setHiddenRanges(_ ranges: [NSRange]) -> Bool {
        setFoldHiddenRanges(ranges)
    }

    /// Replaces the fold mask. Kept separate from the hidden-lines mask so each
    /// owner can update its own ranges without clobbering the other's.
    @discardableResult
    func setFoldHiddenRanges(_ ranges: [NSRange]) -> Bool {
        let sorted = FoldGlyphHider.normalized(ranges)
        guard sorted != foldHiddenRanges else { return false }
        foldHiddenRanges = sorted
        return rebuildEffectiveRanges()
    }

    /// Replaces the user-hidden-lines mask.
    @discardableResult
    func setLineHiddenRanges(_ ranges: [NSRange]) -> Bool {
        let sorted = FoldGlyphHider.normalized(ranges)
        guard sorted != lineHiddenRanges else { return false }
        lineHiddenRanges = sorted
        return rebuildEffectiveRanges()
    }

    /// Whether the character at `characterIndex` is hidden by a collapsed fold
    /// or by a hidden line.
    ///
    /// `hiddenRanges` is sorted and non-overlapping, so this is a binary search:
    /// the glyph-generation delegate calls it once per generated glyph, and a
    /// linear scan made Fold All on a large file O(glyphs × hidden ranges).
    func isHidden(characterIndex: Int) -> Bool {
        var low = 0
        var high = hiddenRanges.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let range = hiddenRanges[mid]
            if characterIndex < range.location {
                high = mid - 1
            } else if characterIndex >= NSMaxRange(range) {
                low = mid + 1
            } else {
                return true
            }
        }
        return false
    }

    private func rebuildEffectiveRanges() -> Bool {
        let before = hiddenRanges
        hiddenRanges = FoldGlyphHider.merged(foldHiddenRanges + lineHiddenRanges)
        return hiddenRanges != before
    }

    private static func normalized(_ ranges: [NSRange]) -> [NSRange] {
        ranges.filter { $0.length > 0 }.sorted { lhs, rhs in
            if lhs.location != rhs.location { return lhs.location < rhs.location }
            return lhs.length < rhs.length
        }
    }

    /// Merges touching and overlapping ranges so the glyph loop checks the
    /// smallest possible set (fold and hide masks often overlap exactly).
    private static func merged(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in normalized(ranges) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                let end = max(NSMaxRange(last), NSMaxRange(range))
                result[result.count - 1] = NSRange(location: last.location,
                                                   length: end - last.location)
            } else {
                result.append(range)
            }
        }
        return result
    }

    // MARK: - NSLayoutManagerDelegate

    // Signature is fixed by NSLayoutManagerDelegate; it cannot be reduced.
    // swiftlint:disable:next function_parameter_count
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes charIndexes: UnsafePointer<Int>,
                       font aFont: NSFont,
                       forGlyphRange glyphRange: NSRange) -> Int {
        guard !hiddenRanges.isEmpty, glyphRange.length > 0 else { return 0 }

        var newGlyphs = [CGGlyph]()
        var newProperties = [NSLayoutManager.GlyphProperty]()
        newGlyphs.reserveCapacity(glyphRange.length)
        newProperties.reserveCapacity(glyphRange.length)

        var changedAny = false
        for offset in 0..<glyphRange.length {
            if isHidden(characterIndex: charIndexes[offset]) {
                // NSNullGlyph: no advance, no drawing, and a hidden newline does
                // not start a new line fragment.
                newGlyphs.append(0)
                newProperties.append(.null)
                changedAny = true
            } else {
                newGlyphs.append(glyphs[offset])
                newProperties.append(props[offset])
            }
        }

        guard changedAny else { return 0 }
        layoutManager.setGlyphs(newGlyphs,
                                properties: newProperties,
                                characterIndexes: charIndexes,
                                font: aFont,
                                forGlyphRange: glyphRange)
        return glyphRange.length
    }
}

/// Hidden-lines state plus the live line count, handed to the gutter in one
/// pull so a draw pass never rescans the document to number its rows.
struct HiddenLinesPresentation {
    let state: HideLinesState
    let lineCount: Int

    static let empty = HiddenLinesPresentation(state: HideLinesState(), lineCount: 0)
}
