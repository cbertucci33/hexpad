import Foundation

// MARK: - Packed lists

extension UserDefineLang {

    /// Decode Notepad++'s packed list format: a two-digit slot id followed by
    /// the slot value, all separated by whitespace (for example
    /// `00# 01/* 02*/`). Tokens that do not start with two digits continue the
    /// previous value, which is how values containing spaces survive.
    static func packedEntries(_ raw: String) -> [(id: Int, value: String)] {
        var entries: [(id: Int, value: String)] = []
        let characters = Array(raw)
        var index = 0

        while index < characters.count {
            if characters[index].isWhitespace {
                index += 1
                continue
            }

            if characters[index] == "\"" {
                let segment = quotedSegment(characters, from: index)
                index = segment.next
                if !entries.isEmpty {
                    entries[entries.count - 1].value += " " + segment.content
                }
                continue
            }

            var run = ""
            while index < characters.count,
                  characters[index] != "\"",
                  !characters[index].isWhitespace {
                run.append(characters[index])
                index += 1
            }

            let runCharacters = Array(run)
            if runCharacters.count >= 2,
               let id = Int(String(runCharacters[0...1])) {
                var value = String(runCharacters.dropFirst(2))
                if value.isEmpty, index < characters.count, characters[index] == "\"" {
                    let segment = quotedSegment(characters, from: index)
                    index = segment.next
                    value = segment.content
                }
                entries.append((id, value))
            } else if !entries.isEmpty {
                entries[entries.count - 1].value += " " + run
            }
        }
        return entries
    }

    /// Reads a double-quoted segment starting at `index`, unescaping `\\` and
    /// `\"`, and returns its content plus the index just past the closing quote.
    private static func quotedSegment(_ characters: [Character],
                                      from index: Int) -> (content: String, next: Int) {
        var content = ""
        var cursor = index + 1
        while cursor < characters.count {
            let character = characters[cursor]
            if character == "\\", cursor + 1 < characters.count {
                content.append(characters[cursor + 1])
                cursor += 2
            } else if character == "\"" {
                return (content, cursor + 1)
            } else {
                content.append(character)
                cursor += 1
            }
        }
        return (content, cursor)
    }
}

// MARK: - XML parsing

/// Collects `<UserLang>` elements from a UDL document.
final class XMLDelegate: NSObject, XMLParserDelegate {

    var languages: [UserDefineLang] = []

    private var builder: UserDefineLangXMLBuilder?
    private var keywordListName: String?
    private var keywordListText = ""

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "UserLang":
            builder = UserDefineLangXMLBuilder(attributes: attributeDict)

        case "Global":
            guard builder != nil else { return }
            applyGlobalAttributes(attributeDict)

        case "Prefix":
            guard builder != nil else { return }
            applyPrefixModes(attributeDict)

        case "Keywords":
            keywordListName = attributeDict["name"]
            keywordListText = ""

        default:
            break
        }
    }

    private func applyGlobalAttributes(_ attributes: [String: String]) {
        if let value = attribute(attributes, "caseIgnored"),
           value.caseInsensitiveCompare("yes") == .orderedSame
            || value == "1"
            || value.caseInsensitiveCompare("true") == .orderedSame {
            builder?.caseInsensitive = true
        }
        if let value = attribute(attributes, "commentLine"), !value.isEmpty {
            builder?.globalCommentLine = value
        }
        if let value = attribute(attributes, "commentStart"), !value.isEmpty {
            builder?.globalCommentStart = value
        }
        if let value = attribute(attributes, "commentEnd"), !value.isEmpty {
            builder?.globalCommentEnd = value
        }
    }

    private func applyPrefixModes(_ attributes: [String: String]) {
        for (key, value) in attributes {
            guard key.lowercased().hasPrefix("keywords") else { continue }
            let index = Int(key.drop(while: { !$0.isNumber })) ?? 1
            builder?.prefixModes[index] = value.caseInsensitiveCompare("yes") == .orderedSame
                || value == "1"
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if keywordListName != nil {
            keywordListText += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard keywordListName != nil else { return }
        keywordListText += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "Keywords":
            if let name = keywordListName {
                builder?.apply(keywordList: keywordListText, named: name)
            }
            keywordListName = nil
            keywordListText = ""

        case "UserLang":
            if let builder {
                languages.append(builder.build())
            }
            builder = nil

        default:
            break
        }
    }

    private func attribute(_ attributes: [String: String], _ name: String) -> String? {
        if let value = attributes[name] { return value }
        let lowered = name.lowercased()
        for (key, value) in attributes where key.lowercased() == lowered {
            return value
        }
        return nil
    }

}

    /// Mutable state for one `<UserLang>` element.
private struct UserDefineLangXMLBuilder {
    var name = ""
    var extensions: [String] = []
    var caseInsensitive = false
    var globalCommentLine: String?
    var globalCommentStart: String?
    var globalCommentEnd: String?

    var prefixModes: [Int: Bool] = [:]
    var keywords: [Int: [String]] = [:]
    var lineComments: [String] = []
    var blockStart: String?
    var blockEnd: String?
    var numbers = UserDefineLang.NumberStyle()
    var operators1: [String] = []
    var operators2: [String] = []
    var delimiterSlots: [Int: String] = [:]
    var folderRules = UserDefineLang.FolderRules()

    init(attributes: [String: String]) {
        name = attributes["name"] ?? ""
        extensions = (attributes["ext"] ?? "")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    mutating func apply(keywordList text: String, named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = name.lowercased()

        if let index = Self.keywordGroupIndex(lowered) {
            keywords[index, default: []].append(contentsOf: Self.tokens(in: text))
            return
        }

        switch lowered {
        case "comments":
            applyCommentEntries(text)

        case "operators1":
            operators1.append(contentsOf: Self.tokens(in: text))

        case "operators2":
            operators2.append(contentsOf: Self.tokens(in: text))

        case "delimiters":
            applyDelimiterSlots(text)

        default:
            if !applyNumberStyle(named: lowered, text: text) {
                applyFolderRule(named: lowered, text: text)
            }
        }
    }

    private mutating func applyCommentEntries(_ text: String) {
        for entry in UserDefineLang.packedEntries(text) where !entry.value.isEmpty {
            switch entry.id {
            case 0:
                lineComments.append(entry.value)
            case 1, 3:
                if blockStart == nil { blockStart = entry.value }
            case 2, 4:
                if blockEnd == nil { blockEnd = entry.value }
            default:
                break
            }
        }
    }

    /// Applies a `<Keywords name="Numbers, ...">` entry; returns whether the
    /// name was a number-style entry.
    private mutating func applyNumberStyle(named name: String, text: String) -> Bool {
        switch name {
        case "numbers, prefix1", "numbers, prefix2", "numbers, prefix":
            numbers.prefixes.append(contentsOf: Self.tokens(in: text))
        case "numbers, suffix1", "numbers, suffix2", "numbers, suffix":
            numbers.suffixes.append(contentsOf: Self.tokens(in: text))
        case "numbers, extras1", "numbers, extras2", "numbers, extra":
            numbers.extras.append(contentsOf: Self.tokens(in: text))
        case "numbers, range":
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { numbers.range = value }
        default:
            return false
        }
        return true
    }

    /// Packed slots: even ids below 16 are a pair's open marker, odd ids its
    /// close marker, and slot 16 is the escape. Later duplicates of a slot
    /// replace earlier ones, matching how Notepad++ fills its fixed slot
    /// array.
    private mutating func applyDelimiterSlots(_ text: String) {
        for entry in UserDefineLang.packedEntries(text) where !entry.value.isEmpty {
            delimiterSlots[entry.id] = entry.value
        }
    }

    private mutating func applyFolderRule(named name: String, text: String) {
        let tokens = Self.tokens(in: text)
        if applyCodeFolderRule(named: name, tokens: tokens) { return }
        applyCommentFolderRule(named: name, tokens: tokens)
    }

    private mutating func applyCodeFolderRule(named name: String, tokens: [String]) -> Bool {
        switch name {
        case "folders in code1, open": folderRules.code1Open = tokens
        case "folders in code1, middle": folderRules.code1Middle = tokens
        case "folders in code1, close": folderRules.code1Close = tokens
        case "folders in code2, open": folderRules.code2Open = tokens
        case "folders in code2, middle": folderRules.code2Middle = tokens
        case "folders in code2, close": folderRules.code2Close = tokens
        default: return false
        }
        return true
    }

    private mutating func applyCommentFolderRule(named name: String, tokens: [String]) {
        switch name {
        case "folders in comment, open": folderRules.commentOpen = tokens
        case "folders in comment, middle": folderRules.commentMiddle = tokens
        case "folders in comment, close": folderRules.commentClose = tokens
        default: break
        }
    }

    /// `KeywordsN`, plus the older `instreN` and `typeN` spellings.
    static func keywordGroupIndex(_ loweredName: String) -> Int? {
        for prefix in ["keywords", "instre", "type"] where loweredName.hasPrefix(prefix) {
            let suffix = loweredName.dropFirst(prefix.count)
            if suffix.isEmpty { return 1 }
            if let index = Int(suffix), (1...8).contains(index) { return index }
        }
        return nil
    }

    /// Split a keyword/operator list on whitespace, honouring the double
    /// quotes Notepad++ uses for phrases that contain spaces.
    static func tokens(in text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quoted = false
        for character in text {
            if character == "\"" {
                quoted.toggle()
            } else if !quoted && character.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    func build() -> UserDefineLang {
        var lineComments = self.lineComments
        if let global = globalCommentLine, !global.isEmpty,
           !lineComments.contains(global) {
            lineComments.append(global)
        }
        let blockStart = self.blockStart ?? globalCommentStart
        let blockEnd = self.blockEnd ?? globalCommentEnd

        let groups: [UserDefineLang.KeywordGroup] = (1...8).compactMap { index in
            guard let words = keywords[index], !words.isEmpty else { return nil }
            return UserDefineLang.KeywordGroup(
                name: "Keywords\(index)",
                keywords: words,
                prefixMode: prefixModes[index] ?? false
            )
        }

        let pairs: [UserDefineLang.DelimiterPair] = (0..<8).compactMap { index in
            let open = delimiterSlots[index * 2] ?? ""
            let close = delimiterSlots[index * 2 + 1] ?? ""
            guard !open.isEmpty, !close.isEmpty else { return nil }
            return UserDefineLang.DelimiterPair(open: open, close: close)
        }

        return UserDefineLang(
            name: name,
            extensions: extensions,
            caseInsensitive: caseInsensitive,
            keywordGroups: groups,
            lineComments: lineComments,
            blockCommentStart: blockStart,
            blockCommentEnd: blockEnd,
            numbers: numbers,
            operators1: operators1,
            operators2: operators2,
            delimiters: pairs,
            escape: delimiterSlots[16],
            folderRules: folderRules
        )
    }
}
