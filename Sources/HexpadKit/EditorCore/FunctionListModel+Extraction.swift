import Foundation

extension FunctionListModel {
    // MARK: - Extraction

    struct Candidate {
        let symbol: FunctionSymbol
        let ruleOrder: Int
    }

    static func extractSymbols(from text: String, definition: LexerDefinition) -> [FunctionSymbol] {
        let nsText = text as NSString
        guard nsText.length > 0,
              let symbolRules = definition.symbols,
              !symbolRules.isEmpty else {
            return []
        }
        let context = SymbolScanContext(
            text: text,
            nsText: nsText,
            lineIndex: LineIndex(text),
            spans: symbolScanSpans(in: nsText, text: text, definition: definition)
        )
        var candidates: [Candidate] = []
        for (ruleOrder, symbolRule) in symbolRules.enumerated() {
            appendDefinitionCandidates(
                for: symbolRule,
                ruleOrder: ruleOrder,
                definition: definition,
                context: context,
                into: &candidates
            )
        }
        return dedupedSymbols(from: candidates)
    }

    struct SymbolScanSpans {
        let comment: [NSRange]
        let string: [NSRange]
        let keyword: [NSRange]
    }

    struct SymbolScanContext {
        let text: String
        let nsText: NSString
        let lineIndex: LineIndex
        let spans: SymbolScanSpans
    }

    private static func symbolScanSpans(
        in nsText: NSString,
        text: String,
        definition: LexerDefinition
    ) -> SymbolScanSpans {
        let blockSpans = blockCommentSpans(in: nsText, comments: definition.comments)
        let commentSpans = mergedSpans(
            blockSpans + lineCommentSpans(
                in: nsText,
                prefix: definition.comments?.linePrefix,
                excluding: blockSpans
            )
        )
        return SymbolScanSpans(
            comment: commentSpans,
            string: mergedSpans(matchesForRules(named: ["string"], in: text, definition: definition)),
            keyword: mergedSpans(
                matchesForRules(named: ["keyword", "type", "number"], in: text, definition: definition)
            )
        )
    }

    private static func appendDefinitionCandidates(
        for symbolRule: LexerDefinition.SymbolRule,
        ruleOrder: Int,
        definition: LexerDefinition,
        context: SymbolScanContext,
        into candidates: inout [Candidate]
    ) {
        let matchingRules = definition.rules.filter { $0.name == symbolRule.rule }
        for rule in matchingRules {
            for pattern in rule.patterns {
                appendPatternCandidates(
                    pattern: pattern,
                    symbolRule: symbolRule,
                    ruleOrder: ruleOrder,
                    context: context,
                    into: &candidates
                )
            }
        }
    }

    private static func appendPatternCandidates(
        pattern: String,
        symbolRule: LexerDefinition.SymbolRule,
        ruleOrder: Int,
        context: SymbolScanContext,
        into candidates: inout [Candidate]
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let fullRange = NSRange(location: 0, length: context.nsText.length)
        for match in regex.matches(in: context.text, options: [], range: fullRange) where match.range.length > 0 {
            guard let candidate = definitionCandidate(
                match: match,
                symbolRule: symbolRule,
                ruleOrder: ruleOrder,
                context: context
            ) else { continue }
            candidates.append(candidate)
        }
    }

    private static func definitionCandidate(
        match: NSTextCheckingResult,
        symbolRule: LexerDefinition.SymbolRule,
        ruleOrder: Int,
        context: SymbolScanContext
    ) -> Candidate? {
        guard let (name, nameRange) = symbolName(from: match, in: context.nsText, kind: symbolRule.kind) else {
            return nil
        }
        guard !overlaps(nameRange, context.spans.comment), !overlaps(nameRange, context.spans.string) else {
            return nil
        }
        if name != "init", overlaps(nameRange, context.spans.keyword) {
            return nil
        }
        let line = context.lineIndex.line(of: nameRange.location)
        return Candidate(
            symbol: FunctionSymbol(name: name, kind: symbolRule.kind, line: line, range: nameRange),
            ruleOrder: ruleOrder
        )
    }

    /// Practical bounds for user-defined regex extraction. These prevent a
    /// pathological rule/pattern from producing unbounded work or results.
    private static let maxUserRulePatternLength = 500
    private static let maxMatchesPerUserRule = 5_000
    private static let maxTotalUserRuleCandidates = 20_000

    /// Extracts symbols using explicit user-defined rules. Each rule's regex is
    /// run over the text and the first capture group is taken as the symbol
    /// name. Comment/string spans from `definition` are skipped where available.
    static func extractSymbols(
        from text: String,
        rules: [FunctionListRule],
        definition: LexerDefinition
    ) -> [FunctionSymbol] {
        let nsText = text as NSString
        guard nsText.length > 0, !rules.isEmpty else { return [] }
        let context = SymbolScanContext(
            text: text,
            nsText: nsText,
            lineIndex: LineIndex(text),
            spans: symbolScanSpans(in: nsText, text: text, definition: definition)
        )
        var candidates: [Candidate] = []
        var totalCandidates = 0
        ruleLoop: for (ruleOrder, symbolRule) in rules.enumerated() {
            guard symbolRule.pattern.count <= maxUserRulePatternLength else { continue }
            guard let regex = try? NSRegularExpression(pattern: symbolRule.pattern) else { continue }
            let fullRange = NSRange(location: 0, length: nsText.length)
            var matchesForRule = 0
            for match in regex.matches(in: text, options: [], range: fullRange) where match.range.length > 0 {
                guard totalCandidates < maxTotalUserRuleCandidates else { break ruleLoop }
                guard matchesForRule < maxMatchesPerUserRule else { break }
                matchesForRule += 1
                guard let candidate = userRuleCandidate(
                    match: match,
                    symbolRule: symbolRule,
                    ruleOrder: ruleOrder,
                    context: context
                ) else { continue }
                candidates.append(candidate)
                totalCandidates += 1
            }
        }
        return dedupedSymbols(from: candidates)
    }

    private static func userRuleCandidate(
        match: NSTextCheckingResult,
        symbolRule: FunctionListRule,
        ruleOrder: Int,
        context: SymbolScanContext
    ) -> Candidate? {
        guard match.numberOfRanges > 1 else { return nil }
        let nameRange = match.range(at: 1)
        guard nameRange.location != NSNotFound, nameRange.length > 0 else { return nil }
        let rawName = context.nsText.substring(with: nameRange)
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard !overlaps(nameRange, context.spans.comment), !overlaps(nameRange, context.spans.string) else {
            return nil
        }
        if name != "init", overlaps(nameRange, context.spans.keyword) { return nil }
        let line = context.lineIndex.line(of: nameRange.location)
        return Candidate(
            symbol: FunctionSymbol(name: name, kind: symbolRule.kind, line: line, range: nameRange),
            ruleOrder: ruleOrder
        )
    }

    static func dedupedSymbols(from candidates: [Candidate]) -> [FunctionSymbol] {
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
    static func symbolName(
        from match: NSTextCheckingResult,
        in text: NSString,
        kind: SymbolKind
    ) -> (String, NSRange)? {
        let matched = text.substring(with: match.range) as NSString
        let length = matched.length
        guard length > 0 else { return nil }

        let localRange = trimmedSymbolRange(in: matched, length: length, kind: kind)
        guard localRange.length > 0 else { return nil }
        let name = matched.substring(with: localRange)
        guard name.contains(where: { $0.isLetter || $0.isNumber || $0 == "_" }) else {
            return nil
        }
        let absoluteRange = NSRange(location: match.range.location + localRange.location,
                                    length: localRange.length)
        return (name, absoluteRange)
    }

    private static func trimmedSymbolRange(in matched: NSString, length: Int, kind: SymbolKind) -> NSRange {
        switch kind {
        case .section:
            return trimmedSectionRange(in: matched, length: length)
        case .tag:
            return trimmedTagRange(in: matched, length: length)
        default:
            return trimmedDefaultSymbolRange(in: matched, length: length, kind: kind)
        }
    }

    private static func isSymbolWhitespace(_ character: unichar) -> Bool {
        character == 0x20 || character == 0x09 || character == 0x0A || character == 0x0D
    }

    private static func trimmedSectionRange(in matched: NSString, length: Int) -> NSRange {
        var start = 0
        var end = length
        while start < end, matched.character(at: start) == 0x23 { start += 1 }
        while start < end, isSymbolWhitespace(matched.character(at: start)) { start += 1 }
        while end > start, isSymbolWhitespace(matched.character(at: end - 1)) { end -= 1 }
        var hashStart = end
        while hashStart > start, matched.character(at: hashStart - 1) == 0x23 { hashStart -= 1 }
        if hashStart < end, hashStart > start, isSymbolWhitespace(matched.character(at: hashStart - 1)) {
            end = hashStart - 1
            while end > start, isSymbolWhitespace(matched.character(at: end - 1)) { end -= 1 }
        }
        return NSRange(location: start, length: max(0, end - start))
    }

    private static func trimmedTagRange(in matched: NSString, length: Int) -> NSRange {
        var start = 0
        var end = length
        if start < end, matched.character(at: start) == 0x3C { start += 1 }
        if start < end, matched.character(at: start) == 0x2F { start += 1 }
        while end > start, isSymbolWhitespace(matched.character(at: end - 1)) { end -= 1 }
        if end > start, matched.character(at: end - 1) == 0x3E { end -= 1 }
        return NSRange(location: start, length: max(0, end - start))
    }

    private static func trimmedDefaultSymbolRange(
        in matched: NSString,
        length: Int,
        kind: SymbolKind
    ) -> NSRange {
        var start = 0
        var end = length
        while start < end, isSymbolWhitespace(matched.character(at: start)) { start += 1 }
        while end > start, isSymbolWhitespace(matched.character(at: end - 1)) { end -= 1 }
        var tokenStart = end
        while tokenStart > start, !isSymbolWhitespace(matched.character(at: tokenStart - 1)) {
            tokenStart -= 1
        }
        if tokenStart > start {
            start = tokenStart
        }
        if kind == .function || kind == .method {
            while end > start {
                let character = matched.character(at: end - 1)
                if character != 0x28 && character != 0x29 { break }
                end -= 1
            }
            while end > start, isSymbolWhitespace(matched.character(at: end - 1)) { end -= 1 }
        }
        return NSRange(location: start, length: max(0, end - start))
    }
}
