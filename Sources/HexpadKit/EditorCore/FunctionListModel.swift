import Foundation

/// One entry in a document outline.
///
/// `range` is the UTF-16 range of the symbol's name (not of the whole
/// declaration), so a caller can select or scroll to the identifier directly.
/// `line` is the 1-based logical line that contains the name, computed with the
/// same line math the gutter uses.
public struct FunctionSymbol: Hashable {

    /// The symbol's display name, with declaration punctuation removed.
    public let name: String

    /// What kind of construct the symbol names.
    public let kind: SymbolKind

    /// 1-based logical line containing the symbol.
    public let line: Int

    /// UTF-16 range of the symbol's name in the document.
    public let range: NSRange

    /// Nested outline entries owned by this symbol, in document order.
    ///
    /// A type owns the methods, properties and nested types inside its brace
    /// body; a Markdown heading owns the deeper headings below it. Symbols
    /// without a structure around them have no children.
    public let children: [FunctionSymbol]

    /// Alias for `line`, matching the "line number" wording used by editors.
    public var lineNumber: Int { line }

    /// Alias for `range`, making the UTF-16 unit explicit at call sites.
    public var utf16Range: NSRange { range }

    public init(name: String,
                kind: SymbolKind,
                line: Int,
                range: NSRange,
                children: [FunctionSymbol] = []) {
        self.name = name
        self.kind = kind
        self.line = line
        self.range = range
        self.children = children
    }
}

/// A pure, Kit-side outline of the symbols in one document.
///
/// The model does not parse a language independently. Instead it runs the
/// regexes a `LexerDefinition` already declares and interprets the rules the
/// definition lists in its `symbols` metadata. That keeps the outline and the
/// highlighting notion of a function, heading, selector, or tag in lockstep.
///
/// False positives are handled pragmatically:
///
/// - Matches whose names fall inside a comment or string span are skipped.
/// - Matches whose names are covered by the language's keyword, type, or number
///   rules are skipped (`if (` is not a function).
/// - Duplicate symbols on one line are collapsed; callable kinds are limited to
///   one entry per line so a declaration's body on the same line cannot add
///   extra entries.
///
/// The result is sorted by document position. ``symbols`` keeps that flat
/// order for list-style callers; ``roots`` nests the same entries for outline
/// UIs (a type owns the methods inside its brace body, a Markdown heading owns
/// the deeper headings below it). The model has no `NSTextView` dependency; the
/// app can build it from text and hand its entries to a panel.
public struct FunctionListModel {

    /// The document text the outline was computed from.
    public let text: String

    /// The grammar whose rules and `symbols` metadata drive the outline.
    public let definition: LexerDefinition

    /// Outline entries sorted by document position, flattened: roots and all
    /// descendants in document order. Callers that only need a list keep the
    /// behaviour they had before the hierarchy existed.
    public let symbols: [FunctionSymbol]

    /// Top-level outline entries with their descendants nested in
    /// ``FunctionSymbol/children``.
    public let roots: [FunctionSymbol]

    /// Builds an outline using an explicit lexer definition.
    public init(text: String, definition: LexerDefinition) {
        let flat = FunctionListModel.extractSymbols(from: text, definition: definition)
        self.init(text: text,
                  definition: definition,
                  symbols: flat,
                  roots: FunctionListModel.buildHierarchy(flat,
                                                          text: text,
                                                          definition: definition))
    }

    private init(text: String,
                 definition: LexerDefinition,
                 symbols: [FunctionSymbol],
                 roots: [FunctionSymbol]) {
        self.text = text
        self.definition = definition
        self.symbols = symbols
        self.roots = roots
    }

    /// Builds an outline for a language through the definition registry.
    ///
    /// `Language.plain` (and any language without a grammar) has no symbol
    /// metadata, so the resulting outline is empty.
    public init(text: String, language: Language) {
        let definition = LexerDefinitions.definition(for: language)
            ?? LexerDefinition(language: language.rawValue, rules: [])
        self.init(text: text, definition: definition)
    }

    /// Builds an outline for a language name, preferring a user-defined
    /// `functionList.xml` parser association when one exists.
    ///
    /// When `functionList.xml` defines rules for `languageName`, those rules are
    /// used directly (first capture group = symbol name) and the built-in lexer
    /// symbol metadata is ignored. Otherwise this falls back to the built-in
    /// language/definition path, preserving existing behaviour.
    public init(text: String, languageName: String) {
        let builtInLanguage = Language(rawValue: languageName)
        let definition = builtInLanguage.flatMap { LexerDefinitions.definition(for: $0) }
            ?? LexerDefinition(language: languageName, rules: [])

        if let rules = FunctionListDefinitions.load().rules(forLanguage: languageName),
           !rules.isEmpty {
            let flat = FunctionListModel.extractSymbols(from: text,
                                                        rules: rules,
                                                        definition: definition)
            self.init(text: text,
                      definition: definition,
                      symbols: flat,
                      roots: FunctionListModel.buildHierarchy(flat,
                                                              text: text,
                                                              definition: definition))
            return
        }

        if let builtInLanguage {
            self.init(text: text, language: builtInLanguage)
        } else {
            self.init(text: text, definition: definition)
        }
    }

    /// Whether the document produced no symbols.
    public var isEmpty: Bool { symbols.isEmpty }

    /// The symbols that start on a 1-based logical line.
    public func symbols(onLine line: Int) -> [FunctionSymbol] {
        symbols.filter { $0.line == line }
    }

    // MARK: - Extraction

    private struct Candidate {
        let symbol: FunctionSymbol
        let ruleOrder: Int
    }

    private static func extractSymbols(from text: String,
                                       definition: LexerDefinition) -> [FunctionSymbol] {
        let nsText = text as NSString
        guard nsText.length > 0,
              let symbolRules = definition.symbols,
              !symbolRules.isEmpty else {
            return []
        }

        // One line index for the whole pass: every symbol's line is a binary
        // search instead of another full-buffer scan.
        let lineIndex = LineIndex(text)

        let blockSpans = blockCommentSpans(in: nsText, comments: definition.comments)
        let commentSpans = mergedSpans(
            blockSpans
                + lineCommentSpans(in: nsText,
                                   prefix: definition.comments?.linePrefix,
                                   excluding: blockSpans)
        )
        let stringSpans = mergedSpans(matchesForRules(named: ["string"],
                                                      in: text,
                                                      definition: definition))
        let keywordSpans = mergedSpans(matchesForRules(named: ["keyword", "type", "number"],
                                                       in: text,
                                                       definition: definition))

        var candidates: [Candidate] = []
        for (ruleOrder, symbolRule) in symbolRules.enumerated() {
            let matchingRules = definition.rules.filter { $0.name == symbolRule.rule }
            for rule in matchingRules {
                for pattern in rule.patterns {
                    guard let regex = try? NSRegularExpression(pattern: pattern) else {
                        continue
                    }
                    let fullRange = NSRange(location: 0, length: nsText.length)
                    for match in regex.matches(in: text, options: [], range: fullRange)
                    where match.range.length > 0 {
                        guard let (name, nameRange) = symbolName(from: match,
                                                                 in: nsText,
                                                                 kind: symbolRule.kind) else {
                            continue
                        }
                        // Comments and strings win over every symbol rule.
                        guard !overlaps(nameRange, commentSpans),
                              !overlaps(nameRange, stringSpans) else {
                            continue
                        }
                        // A keyword/type/number token at the same location is a
                        // construct, not a declared symbol. Swift initializers
                        // are the one callable keyword worth keeping.
                        if name != "init", overlaps(nameRange, keywordSpans) {
                            continue
                        }

                        let line = lineIndex.line(of: nameRange.location)
                        candidates.append(Candidate(
                            symbol: FunctionSymbol(name: name,
                                                   kind: symbolRule.kind,
                                                   line: line,
                                                   range: nameRange),
                            ruleOrder: ruleOrder
                        ))
                    }
                }
            }
        }

        return dedupedSymbols(from: candidates)
    }

    /// Practical bounds for user-defined regex extraction. These prevent a
    /// pathological rule/pattern from producing unbounded work or results.
    private static let maxUserRulePatternLength = 500
    private static let maxMatchesPerUserRule = 5_000
    private static let maxTotalUserRuleCandidates = 20_000

    /// Extracts symbols using explicit user-defined rules. Each rule's regex is
    /// run over the text and the first capture group is taken as the symbol
    /// name. Comment/string spans from `definition` are skipped where available.
    private static func extractSymbols(from text: String,
                                       rules: [FunctionListRule],
                                       definition: LexerDefinition) -> [FunctionSymbol] {
        let nsText = text as NSString
        guard nsText.length > 0, !rules.isEmpty else {
            return []
        }

        let lineIndex = LineIndex(text)

        let blockSpans = blockCommentSpans(in: nsText, comments: definition.comments)
        let commentSpans = mergedSpans(
            blockSpans
                + lineCommentSpans(in: nsText,
                                   prefix: definition.comments?.linePrefix,
                                   excluding: blockSpans)
        )
        let stringSpans = mergedSpans(matchesForRules(named: ["string"],
                                                      in: text,
                                                      definition: definition))
        let keywordSpans = mergedSpans(matchesForRules(named: ["keyword", "type", "number"],
                                                       in: text,
                                                       definition: definition))

        var candidates: [Candidate] = []
        var totalCandidates = 0
        ruleLoop: for (ruleOrder, symbolRule) in rules.enumerated() {
            guard symbolRule.pattern.count <= maxUserRulePatternLength else { continue }
            guard let regex = try? NSRegularExpression(pattern: symbolRule.pattern) else {
                continue
            }
            let fullRange = NSRange(location: 0, length: nsText.length)
            var matchesForRule = 0
            for match in regex.matches(in: text, options: [], range: fullRange)
            where match.range.length > 0 {
                guard totalCandidates < maxTotalUserRuleCandidates else { break ruleLoop }
                guard matchesForRule < maxMatchesPerUserRule else { break }
                matchesForRule += 1

                guard match.numberOfRanges > 1 else { continue }
                let nameRange = match.range(at: 1)
                guard nameRange.location != NSNotFound, nameRange.length > 0 else { continue }

                let rawName = nsText.substring(with: nameRange)
                let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }

                // Comments and strings win over every symbol rule.
                guard !overlaps(nameRange, commentSpans),
                      !overlaps(nameRange, stringSpans) else {
                    continue
                }
                // A keyword/type/number token at the same location is a
                // construct, not a declared symbol. Swift initializers are the
                // one callable keyword worth keeping.
                if name != "init", overlaps(nameRange, keywordSpans) {
                    continue
                }

                let line = lineIndex.line(of: nameRange.location)
                candidates.append(Candidate(
                    symbol: FunctionSymbol(name: name,
                                           kind: symbolRule.kind,
                                           line: line,
                                           range: nameRange),
                    ruleOrder: ruleOrder
                ))
                totalCandidates += 1
            }
        }

        return dedupedSymbols(from: candidates)
    }

    private static func dedupedSymbols(from candidates: [Candidate]) -> [FunctionSymbol] {
        var candidates = candidates
        candidates.sort { lhs, rhs in
            if lhs.symbol.range.location != rhs.symbol.range.location {
                return lhs.symbol.range.location < rhs.symbol.range.location
            }
            if lhs.symbol.range.length != rhs.symbol.range.length {
                return lhs.symbol.range.length > rhs.symbol.range.length
            }
            if lhs.ruleOrder != rhs.ruleOrder {
                return lhs.ruleOrder < rhs.ruleOrder
            }
            return lhs.symbol.name < rhs.symbol.name
        }

        var seenKeys = Set<String>()
        var callableLines = Set<Int>()
        var result: [FunctionSymbol] = []
        for candidate in candidates {
            let symbol = candidate.symbol
            let key = "\(symbol.line)\u{1F}\(symbol.kind.rawValue)\u{1F}\(symbol.name)"
            guard seenKeys.insert(key).inserted else { continue }

            switch symbol.kind {
            case .function, .method:
                guard callableLines.insert(symbol.line).inserted else { continue }
            default:
                break
            }

            result.append(symbol)
        }

        return result
    }

    /// Extracts the display name and absolute UTF-16 range from a rule match.
    private static func symbolName(from match: NSTextCheckingResult,
                                   in text: NSString,
                                   kind: SymbolKind) -> (String, NSRange)? {
        let matched = text.substring(with: match.range) as NSString
        let length = matched.length
        guard length > 0 else { return nil }

        func unit(_ index: Int) -> unichar { matched.character(at: index) }
        func isWhitespace(_ index: Int) -> Bool {
            let character = unit(index)
            return character == 0x20 || character == 0x09
                || character == 0x0A || character == 0x0D
        }

        var start = 0
        var end = length

        switch kind {
        case .section:
            // Drop the leading ATX hashes and whitespace, then an optional
            // closing hash run preceded by whitespace: "## Title ##".
            while start < end, unit(start) == 0x23 { start += 1 }
            while start < end, isWhitespace(start) { start += 1 }
            while end > start, isWhitespace(end - 1) { end -= 1 }
            var hashStart = end
            while hashStart > start, unit(hashStart - 1) == 0x23 { hashStart -= 1 }
            if hashStart < end, hashStart > start, isWhitespace(hashStart - 1) {
                end = hashStart - 1
                while end > start, isWhitespace(end - 1) { end -= 1 }
            }

        case .tag:
            // "<div" or "</div>" -> "div".
            if start < end, unit(start) == 0x3C { start += 1 } // "<"
            if start < end, unit(start) == 0x2F { start += 1 } // "/"
            while end > start, isWhitespace(end - 1) { end -= 1 }
            if end > start, unit(end - 1) == 0x3E { end -= 1 } // ">"

        default:
            while start < end, isWhitespace(start) { start += 1 }
            while end > start, isWhitespace(end - 1) { end -= 1 }

            // Some rules include a declaration keyword before the name
            // (Ruby: "def greet"). Keep the final whitespace-separated token.
            var tokenStart = end
            while tokenStart > start, !isWhitespace(tokenStart - 1) {
                tokenStart -= 1
            }
            if tokenStart > start {
                start = tokenStart
            }

            // Shell's function rule includes the empty parameter list.
            if kind == .function || kind == .method {
                while end > start, unit(end - 1) == 0x28 || unit(end - 1) == 0x29 {
                    end -= 1
                }
                while end > start, isWhitespace(end - 1) { end -= 1 }
            }
        }

        guard end > start else { return nil }
        let localRange = NSRange(location: start, length: end - start)
        let name = matched.substring(with: localRange)
        guard name.contains(where: { $0.isLetter || $0.isNumber || $0 == "_" }) else {
            return nil
        }

        let absoluteRange = NSRange(location: match.range.location + localRange.location,
                                    length: localRange.length)
        return (name, absoluteRange)
    }

    // MARK: - Hierarchy

    /// A matched `{ ... }` pair. Pairs are sorted by opener location.
    private struct BracePair {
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
    private static func buildHierarchy(_ symbols: [FunctionSymbol],
                                       text: String,
                                       definition: LexerDefinition) -> [FunctionSymbol] {
        guard symbols.contains(where: { $0.kind == .type || $0.kind == .section }) else {
            return symbols
        }

        let nsText = text as NSString
        let lineIndex = symbols.contains(where: { $0.kind == .section })
            ? LineIndex(text)
            : nil
        let bracePairs = symbols.contains(where: { $0.kind == .type })
            ? matchedBracePairs(in: nsText, definition: definition)
            : []

        var parents = [Int?](repeating: nil, count: symbols.count)
        var typeStack: [(index: Int, bodyEnd: Int)] = []
        var headingStack: [(level: Int, index: Int)] = []

        for (index, symbol) in symbols.enumerated() {
            // A symbol after the body's closing brace is no longer owned by
            // that type. Popping before the switch also keeps the stack in
            // step for nested types.
            while let top = typeStack.last, top.bodyEnd <= symbol.range.location {
                typeStack.removeLast()
            }

            switch symbol.kind {
            case .method, .property, .type:
                if let owner = typeStack.last?.index {
                    parents[index] = owner
                }
                if symbol.kind == .type,
                   let body = bracePair(after: NSMaxRange(symbol.range), in: bracePairs) {
                    typeStack.append((index, NSMaxRange(body.close)))
                }

            case .section:
                guard let lineIndex else { break }
                let level = headingLevel(of: symbol, in: nsText, lineIndex: lineIndex)
                guard level > 0 else { break }
                while let top = headingStack.last, top.level >= level {
                    headingStack.removeLast()
                }
                if let owner = headingStack.last?.index {
                    parents[index] = owner
                }
                headingStack.append((level, index))

            default:
                break
            }
        }

        var childIndices = [[Int]](repeating: [], count: symbols.count)
        for (index, parent) in parents.enumerated() {
            if let parent {
                childIndices[parent].append(index)
            }
        }

        // Materialize bottom-up: a parent always precedes its children in the
        // flat list, so the reverse pass has every child's subtree ready.
        // Iterative on purpose: nesting depth is document-controlled and must
        // not become call-stack depth.
        var built = symbols
        for index in stride(from: symbols.count - 1, through: 0, by: -1) {
            let symbol = symbols[index]
            let children = childIndices[index].map { built[$0] }
            built[index] = FunctionSymbol(name: symbol.name,
                                          kind: symbol.kind,
                                          line: symbol.line,
                                          range: symbol.range,
                                          children: children)
        }

        var roots: [FunctionSymbol] = []
        roots.reserveCapacity(symbols.count)
        for index in symbols.indices where parents[index] == nil {
            roots.append(built[index])
        }
        return roots
    }

    /// First matched brace pair whose opener starts at or after `location`.
    private static func bracePair(after location: Int,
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
    private static func matchedBracePairs(in text: NSString,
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
    private static func headingLevel(of symbol: FunctionSymbol,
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

    private static func matchesForRules(named names: [String],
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

    private static func blockCommentSpans(in text: NSString,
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

    private static func lineCommentSpans(in text: NSString,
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
    private static func mergedSpans(_ spans: [NSRange]) -> [NSRange] {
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

    private static func overlaps(_ range: NSRange, _ spans: [NSRange]) -> Bool {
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
