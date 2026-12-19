import Foundation

extension FoldModel {
    // MARK: - Computation

    func canonicalFold(for fold: FoldRange) -> FoldRange? {
        foldableRanges.first { $0.range == fold.range }
    }

    func lineNumber(of location: Int) -> Int {
        GutterGeometry.logicalLine(of: location, in: text)
    }

    /// Depth of each range = 1 + the number of ranges that strictly contain it.
    ///
    /// A fold `G` strictly contains `F` when `G.location <= F.location` and
    /// `G.upperBound >= F.upperBound` with `G != F` (equal spans are deduped, so
    /// a same-location equal-length pair never arises). `foldableRanges` arrives
    /// sorted by location — outer before nested at a shared offset — so every
    /// container of a fold precedes it in the array.
    ///
    /// Counting, for each fold, how many *preceding* folds end at or after its
    /// own end is a 2D dominance query. A Fenwick tree over the
    /// coordinate-compressed upper bounds answers it in O(log folds) per fold:
    /// O(folds log folds) total instead of the old O(folds²) pairwise scan that
    /// stalled large files on every keystroke.
    static func computeFoldDepths(for ranges: [FoldRange]) -> [FoldRange: Int] {
        var depths: [FoldRange: Int] = [:]
        depths.reserveCapacity(ranges.count)
        guard !ranges.isEmpty else { return depths }

        // Coordinate-compress upper bounds to contiguous 0-based ranks.
        let distinctBounds = Array(Set(ranges.map(\.upperBound))).sorted()
        let rank: [Int: Int] = Dictionary(uniqueKeysWithValues:
            distinctBounds.enumerated().map { ($1, $0) })

        // Fenwick tree keyed by rank (1-based internally). `insert` adds one
        // fold at a bound; `countStrictlyBelow` returns how many inserted folds
        // end at a bound smaller than `bound`.
        var tree = [Int](repeating: 0, count: distinctBounds.count + 1)
        func insert(_ bound: Int) {
            var treeIndex = rank[bound]! + 1
            while treeIndex < tree.count {
                tree[treeIndex] += 1
                treeIndex += treeIndex & (-treeIndex)
            }
        }
        func countStrictlyBelow(_ bound: Int) -> Int {
            var sum = 0
            var treeIndex = rank[bound]!
            while treeIndex > 0 {
                sum += tree[treeIndex]
                treeIndex -= treeIndex & (-treeIndex)
            }
            return sum
        }

        var inserted = 0
        for fold in ranges {
            // Every fold already inserted starts at or before this fold, so it
            // contains this fold exactly when it also ends at or after it.
            // (Closed siblings and partial overlaps end earlier and drop out.)
            depths[fold] = 1 + (inserted - countStrictlyBelow(fold.upperBound))
            insert(fold.upperBound)
            inserted += 1
        }
        return depths
    }

    /// Logical-line maps for every foldable range, computed in a single pass
    /// over the text.
    ///
    /// `ranges` is sorted by location, so one scan maps each start to its line
    /// without the O(document) `logicalLine` call the marker layer used to make
    /// per fold on every gutter draw. The same pass records each range's end
    /// line (its last UTF-16 unit) and the first range per start line, so both
    /// fold commands are lookup-only afterwards.
    struct FoldLineMaps {
        let startLines: [FoldRange: Int]
        let startByLine: [Int: FoldRange]
        let endLines: [FoldRange: Int]
    }

    static func computeFoldLineMaps(
        for ranges: [FoldRange],
        in text: String
    ) -> FoldLineMaps {
        var startLines: [FoldRange: Int] = [:]
        var startByLine: [Int: FoldRange] = [:]
        var endLines: [FoldRange: Int] = [:]
        startLines.reserveCapacity(ranges.count)
        startByLine.reserveCapacity(ranges.count)
        endLines.reserveCapacity(ranges.count)
        guard !ranges.isEmpty else {
            return FoldLineMaps(startLines: startLines, startByLine: startByLine, endLines: endLines)
        }

        var endsByOffset: [Int: [FoldRange]] = [:]
        endsByOffset.reserveCapacity(ranges.count)
        for fold in ranges where fold.length > 0 {
            endsByOffset[fold.upperBound - 1, default: []].append(fold)
        }

        var foldIndex = 0
        var line = 1
        var offset = 0
        for unit in text.utf16 {
            foldIndex = recordFoldStarts(
                ranges: ranges,
                foldIndex: foldIndex,
                offset: offset,
                line: line,
                startLines: &startLines,
                startByLine: &startByLine
            )
            if let ending = endsByOffset[offset] {
                for fold in ending { endLines[fold] = line }
            }
            offset += 1
            if unit == 10 { line += 1 } // "\n"
        }
        recordRemainingFoldStarts(
            ranges: ranges,
            foldIndex: foldIndex,
            line: line,
            startLines: &startLines,
            startByLine: &startByLine
        )
        return FoldLineMaps(startLines: startLines, startByLine: startByLine, endLines: endLines)
    }

    // swiftlint:disable:next function_parameter_count
    static func recordFoldStarts(
        ranges: [FoldRange],
        foldIndex: Int,
        offset: Int,
        line: Int,
        startLines: inout [FoldRange: Int],
        startByLine: inout [Int: FoldRange]
    ) -> Int {
        var currentIndex = foldIndex
        while currentIndex < ranges.count, ranges[currentIndex].location == offset {
            let fold = ranges[currentIndex]
            startLines[fold] = line
            if startByLine[line] == nil { startByLine[line] = fold }
            currentIndex += 1
        }
        return currentIndex
    }

    static func recordRemainingFoldStarts(
        ranges: [FoldRange],
        foldIndex: Int,
        line: Int,
        startLines: inout [FoldRange: Int],
        startByLine: inout [Int: FoldRange]
    ) {
        var currentIndex = foldIndex
        while currentIndex < ranges.count {
            let fold = ranges[currentIndex]
            startLines[fold] = line
            if startByLine[line] == nil { startByLine[line] = fold }
            currentIndex += 1
        }
    }

    static func computeFoldableRanges(
        in text: String,
        definition: LexerDefinition,
        configuration: FoldConfiguration
    ) -> [FoldRange] {
        let nsText = text as NSString
        guard nsText.length > 0 else { return [] }

        let blockComments = blockCommentSpans(in: nsText, comments: definition.comments)
        let lineComments = lineCommentSpans(
            in: nsText,
            prefix: definition.comments?.linePrefix,
            excluding: blockComments
        )
        let excluded = mergedSpans(blockComments + lineComments)

        var candidates = braceFoldRanges(
            in: nsText,
            pairs: activeBracketPairs(definition: definition, configuration: configuration),
            excluding: excluded
        )
        candidates.append(contentsOf: blockComments.map {
            FoldRange(range: $0, kind: .blockComment)
        })
        candidates.append(contentsOf: regionFoldRanges(in: nsText,
                                                       markers: configuration.regionMarkers))

        var seen = Set<FoldRange>()
        var result: [FoldRange] = []
        for fold in candidates {
            guard fold.length > 0 else { continue }
            guard configuration.foldsSingleLineRanges || containsLineBreak(fold.range, in: nsText) else {
                continue
            }
            guard seen.insert(fold).inserted else { continue }
            result.append(fold)
        }

        return result.sorted { lhs, rhs in
            if lhs.location != rhs.location { return lhs.location < rhs.location }
            if lhs.length != rhs.length { return lhs.length > rhs.length }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
    }
}
