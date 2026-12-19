import Foundation

public struct FoldModel {

    /// The document text the ranges were computed from.
    public let text: String

    /// The grammar whose comment and bracket metadata drives folding.
    public let definition: LexerDefinition

    /// Which metadata-derived ranges are allowed to fold.
    public let configuration: FoldConfiguration

    /// Every foldable range, sorted by location. Outer ranges sort before
    /// nested ranges that start at the same offset.
    public let foldableRanges: [FoldRange]

    /// Nesting depth of every foldable range.
    ///
    /// A top-level fold has depth 1; a fold directly inside it has depth 2,
    /// and so on. Depth is derived at build time from containment, because
    /// ``FoldRange`` is just a span and its kind does not record nesting.
    public let foldDepths: [FoldRange: Int]

    /// 1-based logical line each foldable range starts on.
    ///
    /// Derived at build time in a single pass over the text (the ranges are
    /// sorted by location, so one scan maps every start to its line). Marker
    /// derivation reads this through ``startingLine(of:)`` instead of calling
    /// `GutterGeometry.logicalLine` per fold, which was O(document) per marker
    /// on every gutter draw.
    let foldStartLines: [FoldRange: Int]

    /// Reverse of ``foldStartLines``: the first fold in model order that starts
    /// on each 1-based logical line.
    ///
    /// `foldableRanges` sorts outer ranges before nested ones at the same
    /// offset, so the first entry per line is the outermost fold, matching what
    /// the gutter marker represents. Built in the same pass as
    /// ``foldStartLines`` so ``foldableRange(startingAtLine:)`` is O(1).
    let foldStartByLine: [Int: FoldRange]

    /// 1-based logical line each foldable range ends on (the line containing its
    /// last UTF-16 unit). Derived in the same pass as ``foldStartLines`` so
    /// ``innermostFoldableRange(containing:)`` never rescans the document per
    /// fold.
    let foldEndLines: [FoldRange: Int]

    /// Collapsed ranges, persisted independently of `foldableRanges`.
    public internal(set) var foldState: FoldState

    public init(text: String,
                definition: LexerDefinition,
                configuration: FoldConfiguration = .default,
                foldState: FoldState = FoldState()) {
        self.text = text
        self.definition = definition
        self.configuration = configuration
        self.foldableRanges = FoldModel.computeFoldableRanges(
            in: text,
            definition: definition,
            configuration: configuration
        )
        self.foldDepths = FoldModel.computeFoldDepths(for: self.foldableRanges)
        let lineMaps = FoldModel.computeFoldLineMaps(for: self.foldableRanges, in: text)
        self.foldStartLines = lineMaps.startLines
        self.foldStartByLine = lineMaps.startByLine
        self.foldEndLines = lineMaps.endLines
        self.foldState = foldState
    }
}
