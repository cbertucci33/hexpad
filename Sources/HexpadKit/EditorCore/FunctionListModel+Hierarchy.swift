import Foundation

extension FunctionListModel {
    // MARK: - Hierarchy

    /// A matched `{ ... }` pair. Pairs are sorted by opener location.
    struct BracePair {
        let open: NSRange
        let close: NSRange
    }

    /// Nests the flat extraction into roots.
    ///
    /// Two rules drive the tree, each with its own stack:
    ///
    /// - A `.type` symbol owns following `.method`, `.property` and `.type`
    ///   symbols whose position falls inside the type's brace body.
    /// - A `.section` whose source line is an ATX heading owns deeper headings
    ///   until a heading of the same or a shallower level appears.
    ///
    /// Every symbol is visited once and can be attached only to an earlier
    /// symbol, so malformed documents (unbalanced braces, a level jump, a
    /// closing brace before its opener) degrade to a flatter tree; they cannot
    /// loop or create a cycle. Depth is bounded by the document's own brace and
    /// heading structure.
    static func buildHierarchy(_ symbols: [FunctionSymbol],
                               text: String,
                               definition: LexerDefinition) -> [FunctionSymbol] {
        guard symbols.contains(where: { $0.kind == .type || $0.kind == .section }) else { return symbols }

        let nsText = text as NSString
        let context = HierarchyContext(
            nsText: nsText,
            lineIndex: symbols.contains(where: { $0.kind == .section }) ? LineIndex(text) : nil,
            bracePairs: symbols.contains(where: { $0.kind == .type })
                ? matchedBracePairs(in: nsText, definition: definition)
                : []
        )
        var state = HierarchyBuildState(parents: [Int?](repeating: nil, count: symbols.count))

        for (index, symbol) in symbols.enumerated() {
            while let top = state.typeStack.last, top.bodyEnd <= symbol.range.location {
                state.typeStack.removeLast()
            }
            assignHierarchyParent(index: index, symbol: symbol, context: context, state: &state)
        }
        return materializedHierarchy(symbols: symbols, parents: state.parents)
    }

    struct HierarchyContext {
        let nsText: NSString
        let lineIndex: LineIndex?
        let bracePairs: [BracePair]
    }

    struct HierarchyBuildState {
        var parents: [Int?]
        var typeStack: [(index: Int, bodyEnd: Int)] = []
        var headingStack: [(level: Int, index: Int)] = []
    }

    private static func assignHierarchyParent(
                                              index: Int,
                                              symbol: FunctionSymbol,
                                              context: HierarchyContext,
                                              state: inout HierarchyBuildState
                                              ) {
        switch symbol.kind {
        case .method, .property, .type:
            if let owner = state.typeStack.last?.index {
                state.parents[index] = owner
            }
            if symbol.kind == .type,
               let body = bracePair(after: NSMaxRange(symbol.range), in: context.bracePairs) {
                state.typeStack.append((index, NSMaxRange(body.close)))
            }
        case .section:
            assignSectionParent(index: index, symbol: symbol, context: context, state: &state)
        default:
            break
        }
    }

    private static func assignSectionParent(
                                            index: Int,
                                            symbol: FunctionSymbol,
                                            context: HierarchyContext,
                                            state: inout HierarchyBuildState
                                            ) {
        guard let lineIndex = context.lineIndex else { return }
        let level = headingLevel(of: symbol, in: context.nsText, lineIndex: lineIndex)
        guard level > 0 else { return }
        while let top = state.headingStack.last, top.level >= level {
            state.headingStack.removeLast()
        }
        if let owner = state.headingStack.last?.index {
            state.parents[index] = owner
        }
        state.headingStack.append((level, index))
    }

    private static func materializedHierarchy(
                                              symbols: [FunctionSymbol],
                                              parents: [Int?]
                                              ) -> [FunctionSymbol] {
        var childIndices = [[Int]](repeating: [], count: symbols.count)
        for (index, parent) in parents.enumerated() {
            if let parent {
                childIndices[parent].append(index)
            }
        }
        var built = symbols
        for index in stride(from: symbols.count - 1, through: 0, by: -1) {
            let symbol = symbols[index]
            let children = childIndices[index].map { built[$0] }
            built[index] = FunctionSymbol(
                name: symbol.name,
                kind: symbol.kind,
                line: symbol.line,
                range: symbol.range,
                children: children
            )
        }
        return symbols.indices.compactMap { index in
            parents[index] == nil ? built[index] : nil
        }
    }

    /// First matched brace pair whose opener starts at or after `location`.
    static func bracePair(after location: Int,
                          in pairs: [BracePair]) -> BracePair? {
        var low = 0
        var high = pairs.count
        while low < high {
            let mid = (low + high) / 2
            if pairs[mid].open.location < location {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low < pairs.count ? pairs[low] : nil
    }

    /// Matches `{`/`}` outside comments and strings with a stack.
    ///
    /// Unmatched closers are ignored and an unclosed opener simply never
    /// produces a pair, so a truncated or malformed file cannot trap the scan.
    static func matchedBracePairs(in text: NSString,
                                  definition: LexerDefinition) -> [BracePair] {
        let length = text.length
        guard length > 0 else { return [] }

        let blockSpans = blockCommentSpans(in: text, comments: definition.comments)
        let commentSpans = mergedSpans(
            blockSpans
                + lineCommentSpans(in: text,
                                   prefix: definition.comments?.linePrefix,
                                   excluding: blockSpans)
        )
        let stringSpans = mergedSpans(
            matchesForRules(named: ["string"], in: text as String, definition: definition)
        )
        let skipped = mergedSpans(commentSpans + stringSpans)

        var pairs: [BracePair] = []
        var openStack: [Int] = []
        var skipIndex = 0
        var index = 0

        while index < length {
            while skipIndex < skipped.count, NSMaxRange(skipped[skipIndex]) <= index {
                skipIndex += 1
            }
            if skipIndex < skipped.count {
                let span = skipped[skipIndex]
                if span.location <= index, index < NSMaxRange(span) {
                    index = NSMaxRange(span)
                    continue
                }
            }

            switch text.character(at: index) {
            case 0x7B: // "{"
                openStack.append(index)
            case 0x7D: // "}"
                if let open = openStack.popLast() {
                    pairs.append(BracePair(open: NSRange(location: open, length: 1),
                                           close: NSRange(location: index, length: 1)))
                }
            default:
                break
            }
            index += 1
        }

        pairs.sort { $0.open.location < $1.open.location }
        return pairs
    }

    /// ATX heading level of the symbol's source line (count of leading `#`),
    /// or 0 when the line is not a heading.
    static func headingLevel(of symbol: FunctionSymbol,
                             in text: NSString,
                             lineIndex: LineIndex) -> Int {
        let line = symbol.line
        guard line >= 1, line <= lineIndex.count else { return 0 }
        let start = lineIndex.firstCharIndex(of: line)
        let end = line < lineIndex.count ? lineIndex.lineStarts[line] : lineIndex.textLength
        guard end > start else { return 0 }

        var index = start
        // Markdown permits a few leading spaces before an ATX heading; accept
        // them so indented headings keep their nesting instead of dropping out.
        var leadingWhitespace = 0
        while index < end, leadingWhitespace < 4,
              text.character(at: index) == 0x20 || text.character(at: index) == 0x09 {
            index += 1
            leadingWhitespace += 1
        }

        var level = 0
        while index < end, text.character(at: index) == 0x23 { // "#"
            level += 1
            index += 1
        }
        return level
    }

    // MARK: - Span helpers

    static func matchesForRules(named names: [String],
                                in text: String,
                                definition: LexerDefinition) -> [NSRange] {
        let nameSet = Set(names)
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var spans: [NSRange] = []

        for rule in definition.rules where nameSet.contains(rule.name) {
            for pattern in rule.patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern) else {
                    continue
                }
                for match in regex.matches(in: text, options: [], range: fullRange)
                where match.range.length > 0 {
                    spans.append(match.range)
                }
            }
        }
        return spans
    }

    static func blockCommentSpans(in text: NSString,
                                  comments: LexerDefinition.CommentSyntax?) -> [NSRange] {
        guard let blockStart = comments?.blockStart,
              let blockEnd = comments?.blockEnd,
              !blockStart.isEmpty,
              !blockEnd.isEmpty else {
            return []
        }

        var spans: [NSRange] = []
        var searchLocation = 0
        let length = text.length
        while searchLocation < length {
            let startRange = text.range(of: blockStart,
                                        options: [],
                                        range: NSRange(location: searchLocation,
                                                       length: length - searchLocation))
            guard startRange.location != NSNotFound else { break }

            let contentStart = NSMaxRange(startRange)
            let endRange = text.range(of: blockEnd,
                                      options: [],
                                      range: NSRange(location: contentStart,
                                                     length: length - contentStart))
            guard endRange.location != NSNotFound else { break }

            spans.append(NSRange(location: startRange.location,
                                 length: NSMaxRange(endRange) - startRange.location))
            searchLocation = NSMaxRange(endRange)
        }
        return spans
    }

    static func lineCommentSpans(in text: NSString,
                                 prefix: String?,
                                 excluding blockSpans: [NSRange]) -> [NSRange] {
        guard let prefix, !prefix.isEmpty else { return [] }

        var spans: [NSRange] = []
        let prefixLength = prefix.utf16.count
        let prefixFirstUnit = prefix.utf16.first
        let length = text.length
        var index = 0
        var blockIndex = 0

        while index < length {
            while blockIndex < blockSpans.count,
                  NSMaxRange(blockSpans[blockIndex]) <= index {
                blockIndex += 1
            }
            if blockIndex < blockSpans.count {
                let block = blockSpans[blockIndex]
                if block.location <= index, index < NSMaxRange(block) {
                    index = NSMaxRange(block)
                    continue
                }
            }

            if text.character(at: index) == prefixFirstUnit,
               index + prefixLength <= length,
               text.substring(with: NSRange(location: index,
                                            length: prefixLength)) == prefix {
                let newline = text.range(of: "\n",
                                         options: [],
                                         range: NSRange(location: index,
                                                        length: length - index))
                let end = newline.location == NSNotFound ? length : newline.location
                spans.append(NSRange(location: index, length: end - index))
                index = end
            } else {
                index += 1
            }
        }
        return spans
    }

    /// Merges overlapping or adjacent spans and sorts by location. The merged
    /// array is the binary-search target for `overlaps(_:_:)`.
    static func mergedSpans(_ spans: [NSRange]) -> [NSRange] {
        let sorted = spans.filter { $0.length > 0 }.sorted { lhs, rhs in
            if lhs.location != rhs.location { return lhs.location < rhs.location }
            return lhs.length > rhs.length
        }
        var result: [NSRange] = []
        for span in sorted {
            if let last = result.last, span.location <= NSMaxRange(last) {
                let start = min(last.location, span.location)
                let end = max(NSMaxRange(last), NSMaxRange(span))
                result[result.count - 1] = NSRange(location: start, length: end - start)
            } else {
                result.append(span)
            }
        }
        return result
    }

    static func overlaps(_ range: NSRange, _ spans: [NSRange]) -> Bool {
        guard !spans.isEmpty, range.length > 0 else { return false }
        var low = 0
        var high = spans.count
        while low < high {
            let mid = (low + high) / 2
            let span = spans[mid]
            if NSMaxRange(span) <= range.location {
                low = mid + 1
            } else if span.location >= NSMaxRange(range) {
                high = mid
            } else {
                return true
            }
        }
        return false
    }
}
