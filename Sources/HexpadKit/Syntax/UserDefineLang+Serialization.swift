import Foundation

// MARK: - XML serialization

public extension UserDefineLang {

    /// Serialize this language as one `<UserLang>` element.
    ///
    /// The output uses the same element and packed-list spellings
    /// ``parse(xml:)`` reads, so a language that came from a file (or from the
    /// Define Your Language dialog) survives a save/load round trip. Empty
    /// optional sections are omitted rather than written as empty elements.
    func xmlEntry() -> String {
        var lines: [String] = []

        lines.append(userLangElement())

        if caseInsensitive {
            lines.append("    <Global caseIgnored=\"yes\"/>")
        }

        appendPrefixElement(to: &lines)
        appendCommentsElement(to: &lines)
        appendKeywordElements(to: &lines)
        appendNumberElements(to: &lines)
        appendOperatorElements(to: &lines)
        appendDelimiterElement(to: &lines)
        appendFolderElements(to: &lines)

        lines.append("</UserLang>")
        return lines.joined(separator: "\n")
    }

    private func userLangElement() -> String {
        var attributes = "name=\"\(Self.xmlEscaped(name))\""
        let extensionList = extensions.filter { !$0.isEmpty }.joined(separator: " ")
        if !extensionList.isEmpty {
            attributes += " ext=\"\(Self.xmlEscaped(extensionList))\""
        }
        return "<UserLang \(attributes)>"
    }

    /// Prefix modes live on their own element; the parser matches them to
    /// keyword groups by the KeywordsN attribute name.
    private func appendPrefixElement(to lines: inout [String]) {
        let prefixAttributes = keywordGroups.enumerated().compactMap { offset, group -> String? in
            guard group.prefixMode else { return nil }
            return "Keywords\(Self.keywordIndex(for: group, fallback: offset + 1))=\"yes\""
        }
        if !prefixAttributes.isEmpty {
            lines.append("    <Prefix \(prefixAttributes.joined(separator: " "))/>")
        }
    }

    /// Comments use the packed slot format: 0 line comment, 1/2 block
    /// start/end (3/4 are Notepad++'s alternates and are not modelled).
    private func appendCommentsElement(to lines: inout [String]) {
        var commentSlots: [String] = []
        for comment in lineComments where !comment.isEmpty {
            commentSlots.append(Self.packedSlot(0, comment))
        }
        if let blockCommentStart, !blockCommentStart.isEmpty {
            commentSlots.append(Self.packedSlot(1, blockCommentStart))
        }
        if let blockCommentEnd, !blockCommentEnd.isEmpty {
            commentSlots.append(Self.packedSlot(2, blockCommentEnd))
        }
        if !commentSlots.isEmpty {
            lines.append(Self.keywordElement("Comments", commentSlots.joined(separator: " ")))
        }
    }

    private func appendKeywordElements(to lines: inout [String]) {
        for (offset, group) in keywordGroups.enumerated() {
            let text = Self.serializedTokens(group.keywords)
            guard !text.isEmpty else { continue }
            let index = Self.keywordIndex(for: group, fallback: offset + 1)
            lines.append(Self.keywordElement("Keywords\(index)", text))
        }
    }

    private func appendNumberElements(to lines: inout [String]) {
        Self.appendKeywordElement(named: "Numbers, Prefix1", tokens: numbers.prefixes, to: &lines)
        Self.appendKeywordElement(named: "Numbers, Suffix1", tokens: numbers.suffixes, to: &lines)
        Self.appendKeywordElement(named: "Numbers, Extras1", tokens: numbers.extras, to: &lines)
        if let range = numbers.range?.trimmingCharacters(in: .whitespacesAndNewlines),
           !range.isEmpty {
            lines.append(Self.keywordElement("Numbers, Range", range))
        }
    }

    private func appendOperatorElements(to lines: inout [String]) {
        Self.appendKeywordElement(named: "Operators1", tokens: operators1, to: &lines)
        Self.appendKeywordElement(named: "Operators2", tokens: operators2, to: &lines)
    }

    /// Delimiter pairs fill fixed packed slots: even ids open a pair, odd ids
    /// close it, and slot 16 is the escape sequence.
    private func appendDelimiterElement(to lines: inout [String]) {
        var delimiterSlots: [String] = []
        for (index, pair) in delimiters.prefix(8).enumerated() {
            if !pair.open.isEmpty { delimiterSlots.append(Self.packedSlot(index * 2, pair.open)) }
            if !pair.close.isEmpty { delimiterSlots.append(Self.packedSlot(index * 2 + 1, pair.close)) }
        }
        if let escape, !escape.isEmpty {
            delimiterSlots.append(Self.packedSlot(16, escape))
        }
        if !delimiterSlots.isEmpty {
            lines.append(Self.keywordElement("Delimiters", delimiterSlots.joined(separator: " ")))
        }
    }

    private func appendFolderElements(to lines: inout [String]) {
        Self.appendKeywordElement(named: "Folders in code1, open", tokens: folderRules.code1Open, to: &lines)
        Self.appendKeywordElement(named: "Folders in code1, middle", tokens: folderRules.code1Middle, to: &lines)
        Self.appendKeywordElement(named: "Folders in code1, close", tokens: folderRules.code1Close, to: &lines)
        Self.appendKeywordElement(named: "Folders in code2, open", tokens: folderRules.code2Open, to: &lines)
        Self.appendKeywordElement(named: "Folders in code2, middle", tokens: folderRules.code2Middle, to: &lines)
        Self.appendKeywordElement(named: "Folders in code2, close", tokens: folderRules.code2Close, to: &lines)
        Self.appendKeywordElement(named: "Folders in comment, open", tokens: folderRules.commentOpen, to: &lines)
        Self.appendKeywordElement(named: "Folders in comment, middle", tokens: folderRules.commentMiddle, to: &lines)
        Self.appendKeywordElement(named: "Folders in comment, close", tokens: folderRules.commentClose, to: &lines)
    }

    // MARK: Serialization helpers

    /// Escape the five XML metacharacters. The same form is safe in attribute
    /// values and in element text, so callers do not have to pick.
    private static func xmlEscaped(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)
        for character in value {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            default: result.append(character)
            }
        }
        return result
    }

    private static func keywordElement(_ name: String, _ text: String) -> String {
        "    <Keywords name=\"\(xmlEscaped(name))\">\(xmlEscaped(text))</Keywords>"
    }

    private static func appendKeywordElement(named name: String,
                                             tokens: [String],
                                             to lines: inout [String]) {
        let text = serializedTokens(tokens)
        guard !text.isEmpty else { return }
        lines.append(keywordElement(name, text))
    }

    /// Two-digit packed slot id followed by its value. Values containing
    /// whitespace or a quote are double-quoted so the packed-list parser does
    /// not mistake their contents for another slot.
    private static func packedSlot(_ id: Int, _ value: String) -> String {
        let prefix = String(format: "%02d", id)
        guard value.contains(where: { $0.isWhitespace || $0 == "\"" }) else {
            return prefix + value
        }
        var escaped = ""
        escaped.reserveCapacity(value.count)
        for character in value {
            switch character {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            default: escaped.append(character)
            }
        }
        return prefix + "\"" + escaped + "\""
    }

    /// Join tokens the way Notepad++ stores them. Tokens containing
    /// whitespace are wrapped in double quotes, which the parser understands.
    private static func serializedTokens(_ tokens: [String]) -> String {
        tokens
            .filter { !$0.isEmpty }
            .map { token in
                token.contains(where: { $0.isWhitespace }) ? "\"\(token)\"" : token
            }
            .joined(separator: " ")
    }

    /// The `KeywordsN` index a group serializes as. Groups built by the parser
    /// already carry that name; a hand-built group falls back to its position.
    private static func keywordIndex(for group: KeywordGroup, fallback: Int) -> Int {
        let lowered = group.name.lowercased()
        for prefix in ["keywords", "instre", "type"] where lowered.hasPrefix(prefix) {
            if let index = Int(lowered.dropFirst(prefix.count)), (1...8).contains(index) {
                return index
            }
        }
        return min(max(fallback, 1), 8)
    }
}
