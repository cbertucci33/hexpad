import Foundation

extension FoldModel {
    private struct BraceStackEntry {
        let pair: LexerDefinition.BracketPair
        let kind: FoldRange.Kind
        let location: Int
    }

    static func containsLineBreak(_ range: NSRange, in text: NSString) -> Bool {
        guard range.length > 0, range.location < text.length else { return false }
        let clamped = NSRange(location: range.location,
                              length: min(range.length, text.length - range.location))
        return text.range(of: "\n", options: [], range: clamped).location != NSNotFound
    }

    static func activeBracketPairs(definition: LexerDefinition,
                                   configuration: FoldConfiguration) -> [LexerDefinition.BracketPair] {
        definition.brackets.filter { pair in
            guard !pair.open.isEmpty, !pair.close.isEmpty else { return false }
            if pair.open == "[" || pair.close == "]" {
                return configuration.foldsSquareBrackets
            }
            return true
        }
    }

    static func braceFoldRanges(
                                in text: NSString,
                                pairs: [LexerDefinition.BracketPair],
                                excluding excluded: [NSRange]
                                ) -> [FoldRange] {
        guard !pairs.isEmpty else { return [] }

        var folds: [FoldRange] = []
        var stack: [BraceStackEntry] = []
        var index = 0
        var excludedIndex = 0
        let length = text.length

        while index < length {
            // Skip comment text so delimiters inside comments are not matched.
            while excludedIndex < excluded.count, NSMaxRange(excluded[excludedIndex]) <= index {
                excludedIndex += 1
            }
            if excludedIndex < excluded.count {
                let span = excluded[excludedIndex]
                if span.location <= index, index < NSMaxRange(span) {
                    index = NSMaxRange(span)
                    continue
                }
            }

            var advanced = false
            for pair in pairs {
                if matches(pair.open, at: index, in: text) {
                    stack.append(BraceStackEntry(pair: pair, kind: kind(for: pair), location: index))
                    index += pair.open.utf16.count
                    advanced = true
                    break
                }
                if matches(pair.close, at: index, in: text) {
                    if let top = stack.last, top.pair.close == pair.close {
                        stack.removeLast()
                        let end = index + pair.close.utf16.count
                        folds.append(FoldRange(location: top.location,
                                               length: end - top.location,
                                               kind: top.kind))
                    }
                    index += pair.close.utf16.count
                    advanced = true
                    break
                }
            }
            if !advanced {
                index += 1
            }
        }
        return folds
    }

    static func kind(for pair: LexerDefinition.BracketPair) -> FoldRange.Kind {
        switch pair.open {
        case "{": return .braces
        case "(": return .parentheses
        default: return .brackets
        }
    }

    static func matches(_ token: String, at index: Int, in text: NSString) -> Bool {
        let tokenLength = token.utf16.count
        guard tokenLength > 0,
              index + tokenLength <= text.length,
              text.character(at: index) == token.utf16.first else {
            return false
        }
        return text.substring(with: NSRange(location: index, length: tokenLength)) == token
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
            while blockIndex < blockSpans.count, NSMaxRange(blockSpans[blockIndex]) <= index {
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
               text.substring(with: NSRange(location: index, length: prefixLength)) == prefix {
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

    static func regionFoldRanges(in text: NSString,
                                 markers: [FoldRegionMarker]) -> [FoldRange] {
        guard !markers.isEmpty else { return [] }

        var folds: [FoldRange] = []
        var stack: [(markerIndex: Int, location: Int)] = []
        var lineStart = 0
        let length = text.length

        while lineStart <= length {
            let searchRange = NSRange(location: lineStart, length: length - lineStart)
            let newline = text.range(of: "\n", options: [], range: searchRange)
            let lineEnd = newline.location == NSNotFound ? length : newline.location
            let line = text.substring(with: NSRange(location: lineStart, length: lineEnd - lineStart))
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            var matchedStart = false
            for (markerIndex, marker) in markers.enumerated()
            where !marker.start.isEmpty && trimmed.hasPrefix(marker.start) {
                stack.append((markerIndex, lineStart))
                matchedStart = true
                break
            }

            if !matchedStart {
                for (markerIndex, marker) in markers.enumerated()
                where !marker.end.isEmpty && trimmed.hasPrefix(marker.end) {
                    if let openIndex = stack.lastIndex(where: { $0.markerIndex == markerIndex }) {
                        let start = stack[openIndex].location
                        stack.removeSubrange(openIndex...)
                        folds.append(FoldRange(location: start,
                                               length: lineEnd - start,
                                               kind: .region))
                    }
                    break
                }
            }

            if newline.location == NSNotFound { break }
            lineStart = NSMaxRange(newline)
        }
        return folds
    }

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
}
