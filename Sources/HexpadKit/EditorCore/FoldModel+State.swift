import Foundation

extension FoldModel {
    // MARK: - Fold state

    /// The collapsed ranges, for persistence or inspection.
    public var collapsedRanges: Set<FoldRange> { foldState.collapsedRanges }

    /// Whether `fold` is currently collapsed.
    public func isCollapsed(_ fold: FoldRange) -> Bool {
        foldState.isCollapsed(fold)
    }

    /// Whether `range` is one of the ranges computed from the current text.
    public func isFoldable(_ range: NSRange) -> Bool {
        foldableRanges.contains { $0.range == range }
    }

    /// The foldable range that starts on `line`, if any.
    ///
    /// Lines are 1-based logical lines. When several folds start on the same
    /// line (for example two braces on one line), the outermost fold wins,
    /// which is the one a gutter marker normally represents.
    public func foldableRange(startingAtLine line: Int) -> FoldRange? {
        foldStartByLine[line]
    }

    /// Nesting depth of `fold`: 1 for a top-level fold, 2 when directly inside
    /// another fold, and so on.
    public func depth(of fold: FoldRange) -> Int? {
        foldDepths[fold]
    }

    /// 1-based logical line `fold` starts on.
    ///
    /// Read from the build-time mapping (O(1)); falls back to a direct line
    /// scan for a range not present in the model.
    public func startingLine(of fold: FoldRange) -> Int {
        foldStartLines[fold] ?? lineNumber(of: fold.location)
    }

    /// Every foldable range at `depth`, in model order.
    public func foldableRanges(atDepth depth: Int) -> [FoldRange] {
        guard depth > 0 else { return [] }
        return foldableRanges.filter { foldDepths[$0] == depth }
    }

    /// The innermost foldable range whose lines include the caret line.
    ///
    /// Containment is line-based so a caret anywhere on a construct's opening
    /// line (including before the brace) targets that construct. The deepest
    /// range wins; equal depths fall back to the shorter span. Returns `nil`
    /// when the caret line is not inside any foldable range.
    public func innermostFoldableRange(containing selection: NSRange) -> FoldRange? {
        guard !foldableRanges.isEmpty else { return nil }
        let caretLine = lineNumber(of: max(0, selection.location))
        return foldableRanges
            .filter { fold in
                let firstLine = startingLine(of: fold)
                let lastLine = foldEndLines[fold]
                    ?? lineNumber(of: max(fold.location, fold.upperBound - 1))
                return firstLine <= caretLine && caretLine <= lastLine
            }
            .max { lhs, rhs in
                let lhsDepth = foldDepths[lhs] ?? 0
                let rhsDepth = foldDepths[rhs] ?? 0
                if lhsDepth != rhsDepth { return lhsDepth < rhsDepth }
                return lhs.length > rhs.length
            }
    }

    /// Collapses `fold`.
    ///
    /// - Returns: `true` when the range is foldable and was not already
    ///   collapsed.
    @discardableResult
    public mutating func fold(_ fold: FoldRange) -> Bool {
        guard let canonical = canonicalFold(for: fold) else { return false }
        guard !foldState.isCollapsed(canonical) else { return false }
        foldState.insert(canonical)
        return true
    }

    /// Expands `fold`.
    ///
    /// - Returns: `true` when the fold was collapsed.
    @discardableResult
    public mutating func unfold(_ fold: FoldRange) -> Bool {
        foldState.remove(fold)
    }

    /// Collapses `fold` when expanded, or expands it when collapsed.
    ///
    /// - Returns: `true` when a foldable range was toggled.
    @discardableResult
    public mutating func toggle(_ fold: FoldRange) -> Bool {
        guard isFoldable(fold.range) else { return false }
        if foldState.isCollapsed(fold) {
            foldState.remove(fold)
        } else if let canonical = canonicalFold(for: fold) {
            foldState.insert(canonical)
        }
        return true
    }

    /// Collapses every foldable range.
    ///
    /// - Returns: The number of ranges newly added to the collapsed set.
    @discardableResult
    public mutating func foldAll() -> Int {
        let before = foldState.count
        for fold in foldableRanges {
            foldState.insert(fold)
        }
        return foldState.count - before
    }

    /// Expands every collapsed range.
    ///
    /// - Returns: The number of ranges removed from the collapsed set.
    @discardableResult
    public mutating func unfoldAll() -> Int {
        let removed = foldState.count
        foldState.removeAll()
        return removed
    }

    /// Collapses the innermost foldable range containing the caret line.
    ///
    /// This is the "Fold Current Level" operation: repeated invocations on the
    /// same caret line walk outward only because collapsing the innermost range
    /// hides its contents, and the caret stays on the visible opening line.
    /// Toggle semantics (a single N++ preference) are deliberately not folded
    /// into this command; Fold and Unfold are separate commands.
    ///
    /// - Returns: `true` when an expanded range was collapsed.
    @discardableResult
    public mutating func foldCurrentLevel(selection: NSRange) -> Bool {
        guard let target = innermostFoldableRange(containing: selection) else { return false }
        return fold(target)
    }

    /// Expands the innermost foldable range containing the caret line.
    ///
    /// - Returns: `true` when a collapsed range was expanded.
    @discardableResult
    public mutating func unfoldCurrentLevel(selection: NSRange) -> Bool {
        guard let target = innermostFoldableRange(containing: selection) else { return false }
        return unfold(target)
    }

    /// Collapses every foldable range at `depth` (1-based).
    ///
    /// Only ranges at exactly that nesting depth are touched. Folding a nested
    /// level while its ancestors are expanded is harmless: the nested range is
    /// already marked collapsed and becomes visible as soon as an ancestor opens.
    ///
    /// - Returns: The number of ranges newly added to the collapsed set.
    @discardableResult
    public mutating func foldLevel(_ depth: Int) -> Int {
        guard depth > 0 else { return 0 }
        let before = foldState.count
        for fold in foldableRanges where foldDepths[fold] == depth {
            foldState.insert(fold)
        }
        return foldState.count - before
    }

    /// Expands every collapsed range at `depth` (1-based).
    ///
    /// - Returns: The number of ranges removed from the collapsed set.
    @discardableResult
    public mutating func unfoldLevel(_ depth: Int) -> Int {
        guard depth > 0 else { return 0 }
        var removed = 0
        for fold in foldableRanges where foldDepths[fold] == depth {
            if foldState.remove(fold) {
                removed += 1
            }
        }
        return removed
    }

    /// Toggles the fold that starts on `line`.
    ///
    /// - Returns: `true` when a fold started on that line.
    @discardableResult
    public mutating func toggleFold(atLine line: Int) -> Bool {
        guard let fold = foldableRange(startingAtLine: line) else { return false }
        return toggle(fold)
    }

    // MARK: - Subtree (expand/collapse a whole branch)

    /// Every foldable range contained in `fold`, including `fold` itself.
    public func foldsContained(in fold: FoldRange) -> [FoldRange] {
        foldableRanges.filter { other in
            other.location >= fold.location && other.upperBound <= fold.upperBound
        }
    }

    /// Expands `fold` and every foldable range nested inside it.
    @discardableResult
    public mutating func expandSubtree(_ fold: FoldRange) -> Int {
        guard let canonical = canonicalFold(for: fold) else { return 0 }
        let targets = foldsContained(in: canonical)
        var expanded = 0
        for target in targets where foldState.remove(target) {
            expanded += 1
        }
        return expanded
    }

    /// Collapses `fold` and every foldable range nested inside it.
    @discardableResult
    public mutating func collapseSubtree(_ fold: FoldRange) -> Int {
        guard let canonical = canonicalFold(for: fold) else { return 0 }
        let targets = foldsContained(in: canonical)
        let before = foldState.count
        for target in targets {
            foldState.insert(target)
        }
        return foldState.count - before
    }

    /// Expands the subtree rooted at the fold that starts on `line`.
    @discardableResult
    public mutating func expandSubtree(atLine line: Int) -> Int {
        guard let fold = foldableRange(startingAtLine: line) else { return 0 }
        return expandSubtree(fold)
    }

    /// Collapses the subtree rooted at the fold that starts on `line`.
    @discardableResult
    public mutating func collapseSubtree(atLine line: Int) -> Int {
        guard let fold = foldableRange(startingAtLine: line) else { return 0 }
        return collapseSubtree(fold)
    }

    // MARK: - Visibility

    /// Visible and hidden spans for the current fold state.
    public func visibility() -> FoldVisibility {
        FoldVisibility(text: text, collapsedRanges: foldState.collapsedRanges)
    }

    /// Visible and hidden spans for an explicit fold state.
    public func visibility(for state: FoldState) -> FoldVisibility {
        FoldVisibility(text: text, collapsedRanges: state.collapsedRanges)
    }

    /// Visible document ranges for the current fold state.
    public var visibleRanges: [NSRange] { visibility().visibleRanges }

    /// Maps a document UTF-16 position to its visible position.
    public func visiblePosition(of documentPosition: Int) -> Int {
        visibility().visiblePosition(ofDocumentPosition: documentPosition)
    }

    // MARK: - Remapping

    /// Remaps every collapsed range across an edit, returning a new state.
    ///
    /// This is a pure function; the receiver is unchanged.
    public func remappedFoldState(for edit: FoldTextEdit) -> FoldState {
        foldState.remapped(for: edit)
    }

    /// Remaps the collapsed state across an edit, in place.
    public mutating func remapFolds(for edit: FoldTextEdit) {
        foldState = foldState.remapped(for: edit)
    }

    /// Recomputes foldable ranges from the current text while preserving the
    /// fold state, as a re-tokenization would.
    public func recomputed() -> FoldModel {
        FoldModel(text: text,
                  definition: definition,
                  configuration: configuration,
                  foldState: foldState)
    }
}
