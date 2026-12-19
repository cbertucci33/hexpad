import Foundation

/// A foldable span in a document.
///
/// Ranges are UTF-16 code-unit offsets, matching `NSRange` and the rest of the
/// editor core. A range covers the complete construct: for a brace fold it
/// starts at the opening delimiter and ends just past the closing delimiter,
/// for a block comment it covers `/* ... */`, and for a region marker it starts
/// at the beginning of the opening marker's line and ends at the end of the
/// closing marker's line.
///
/// A fold's identity is its span, not its `kind`. The kind records how the
/// range was discovered and is used for presentation (for example, a gutter
/// may draw comments differently from braces); two folds with the same span
/// are the same fold even if the language metadata changes how it was found.
public struct FoldRange: Hashable, Codable {

    /// How a foldable range was discovered.
    public enum Kind: String, Codable {
        /// A `{ ... }` pair declared by the lexer definition.
        case braces
        /// A `( ... )` pair declared by the lexer definition.
        case parentheses
        /// A `[ ... ]` pair (or another non-curly pair) declared by the lexer
        /// definition.
        case brackets
        /// A block comment declared by the lexer definition.
        case blockComment
        /// A start/end region marker from `FoldConfiguration`.
        case region
    }

    /// The UTF-16 span of the fold, including its delimiters.
    public let range: NSRange

    /// How the range was discovered.
    public let kind: Kind

    public init(range: NSRange, kind: Kind) {
        self.range = range
        self.kind = kind
    }

    public init(location: Int, length: Int, kind: Kind) {
        self.init(range: NSRange(location: location, length: length), kind: kind)
    }

    /// UTF-16 start offset.
    public var location: Int { range.location }

    /// UTF-16 length.
    public var length: Int { range.length }

    /// UTF-16 end offset (exclusive).
    public var upperBound: Int { NSMaxRange(range) }

    public static func == (lhs: FoldRange, rhs: FoldRange) -> Bool {
        lhs.range == rhs.range
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(range.location)
        hasher.combine(range.length)
    }
}

/// A pair of region markers that delimit a foldable section.
///
/// Region markers belong to the fold policy rather than to the grammar: the
/// markers are matched against the leading whitespace-trimmed text of a line.
/// Nested regions are supported. For example, Common Lisp-style folding uses
/// `start = ";; region"` and `end = ";; endregion"`.
public struct FoldRegionMarker: Equatable, Hashable, Codable {

    /// Prefix that opens a region when it starts a trimmed line.
    public let start: String

    /// Prefix that closes the most recent matching region.
    public let end: String

    public init(start: String, end: String) {
        self.start = start
        self.end = end
    }
}

/// Policies that decide which metadata-derived ranges are foldable.
///
/// Square brackets are opt-in because in many languages they are used for
/// indexing and are not useful fold points. Curly braces and parentheses are
/// always considered when the lexer definition declares them.
public struct FoldConfiguration: Equatable, Codable {

    /// Whether `[ ... ]` pairs declared by the definition are foldable.
    public var foldsSquareBrackets: Bool

    /// Region markers to match, in priority order. An empty list disables
    /// region folding.
    ///
    /// `LexerDefinition` does not carry region metadata yet, so markers are
    /// supplied by the caller. When definitions gain a region field, this list
    /// can be populated from it without changing the fold model.
    public var regionMarkers: [FoldRegionMarker]

    /// Whether constructs contained on a single line are foldable.
    ///
    /// The default is `false`: a fold must contain a line break. Single-line
    /// folds remove text without reducing the number of visible lines, so
    /// editors normally only offer folds that span lines.
    public var foldsSingleLineRanges: Bool

    public init(foldsSquareBrackets: Bool = false,
                regionMarkers: [FoldRegionMarker] = [],
                foldsSingleLineRanges: Bool = false) {
        self.foldsSquareBrackets = foldsSquareBrackets
        self.regionMarkers = regionMarkers
        self.foldsSingleLineRanges = foldsSingleLineRanges
    }

    public static let `default` = FoldConfiguration()
}

/// One replacement an edit made to the document.
///
/// The edit is expressed in pre-edit UTF-16 offsets: `replacedLength` units
/// starting at `location` were replaced by `insertedLength` units. A pure
/// insertion has `replacedLength == 0`; a pure deletion has
/// `insertedLength == 0`.
public struct FoldTextEdit: Equatable, Codable {

    /// UTF-16 location of the first replaced code unit.
    public let location: Int

    /// Number of UTF-16 code units removed from the old text.
    public let replacedLength: Int

    /// Number of UTF-16 code units inserted in their place.
    public let insertedLength: Int

    public init(location: Int, replacedLength: Int, insertedLength: Int) {
        self.location = max(0, location)
        self.replacedLength = max(0, replacedLength)
        self.insertedLength = max(0, insertedLength)
    }

    /// Creates an edit from a position and a signed length delta.
    ///
    /// A positive delta is a pure insertion of that many units; a negative
    /// delta is a pure deletion of that many units. Use the three-value
    /// initializer when the edit also replaces existing text.
    public init(location: Int, delta: Int) {
        self.init(location: location,
                  replacedLength: delta < 0 ? -delta : 0,
                  insertedLength: max(0, delta))
    }

    public init(replacedRange: NSRange, insertedLength: Int) {
        self.init(location: replacedRange.location,
                  replacedLength: replacedRange.length,
                  insertedLength: insertedLength)
    }

    /// A pure insertion at `location`.
    public static func insertion(at location: Int, length: Int) -> FoldTextEdit {
        FoldTextEdit(location: location, replacedLength: 0, insertedLength: length)
    }

    /// A pure deletion of `range`.
    public static func deletion(_ range: NSRange) -> FoldTextEdit {
        FoldTextEdit(replacedRange: range, insertedLength: 0)
    }

    /// The replaced range in the pre-edit document.
    public var replacedRange: NSRange {
        NSRange(location: location, length: replacedLength)
    }

    /// The inserted range in the post-edit document.
    public var insertedRange: NSRange {
        NSRange(location: location, length: insertedLength)
    }

    /// Change in document length: `insertedLength - replacedLength`.
    public var delta: Int { insertedLength - replacedLength }
}

/// The foldable ranges of one document, plus the independent collapsed state.
///
/// `foldableRanges` is derived from the document text and the language's
/// comment/bracket metadata. `foldState` is kept separate from that
/// computation so rebuilding the model after a re-tokenization does not lose
/// which folds the user collapsed: pass the existing state to the new model.
///
/// The model is pure and Kit-side. It has no `NSTextView` dependency; the
/// gutter and session layers consume its ranges and state.
