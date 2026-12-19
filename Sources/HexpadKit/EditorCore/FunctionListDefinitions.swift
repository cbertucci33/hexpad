import Foundation

/// One user-defined outline rule: a regex whose first capture group is the
/// symbol name, tagged with the kind it represents.
public struct FunctionListRule: Equatable {
    public let kind: SymbolKind
    public let pattern: String

    public init(kind: SymbolKind, pattern: String) {
        self.kind = kind
        self.pattern = pattern
    }
}

/// A named parser made of ``FunctionListRule``s, as stored in
/// `functionList.xml`.
public struct FunctionListParserDefinition: Equatable {
    public let id: String
    public let displayName: String
    public let rules: [FunctionListRule]

    public init(id: String, displayName: String, rules: [FunctionListRule]) {
        self.id = id
        self.displayName = displayName
        self.rules = rules
    }
}

/// User-defined Function List parser definitions loaded from
/// `Application Support/Hexpad/functionList.xml`.
///
/// The format mirrors Notepad++'s functionList shape (association map + named
/// parsers). Parsing is tolerant: unknown elements are ignored and malformed
/// XML yields an empty result rather than throwing, so a broken file never
/// breaks the built-in outline.
public struct FunctionListDefinitions: Equatable {

    /// Test seam: when set, `functionList.xml` is resolved from this directory
    /// instead of Application Support. Production never sets this.
    public static var overrideDirectory: URL?

    /// Directory holding `functionList.xml`.
    public static var directoryURL: URL {
        if let overrideDirectory { return overrideDirectory }
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Hexpad", isDirectory: true)
    }

    /// The definition file read by ``load()``.
    public static var definitionFileURL: URL {
        directoryURL.appendingPathComponent("functionList.xml")
    }

    /// Language name (lowercased) -> parser id.
    private let associations: [String: String]
    /// Parser id -> parser definition.
    private let parsers: [String: FunctionListParserDefinition]

    public init(associations: [String: String] = [:],
                parsers: [String: FunctionListParserDefinition] = [:]) {
        self.associations = associations
        self.parsers = parsers
    }

    /// Loads definitions from ``definitionFileURL``. Missing or malformed XML
    /// produces an empty result.
    public static func load() -> FunctionListDefinitions {
        let url = definitionFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return FunctionListDefinitions()
        }
        return parse(data: data)
    }

    /// The parser associated with a Hexpad language raw value
    /// (case-insensitive), or `nil` when none is defined.
    public func parser(forLanguage name: String) -> FunctionListParserDefinition? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let parserID = associations[key] else { return nil }
        return parsers[parserID]
    }

    /// The rules for a language's associated parser, or `nil` when there is no
    /// association/parser. An associated parser with no rules returns an empty
    /// array (meaning "override exists but matches nothing") so callers can
    /// distinguish "no override" from "override".
    public func rules(forLanguage name: String) -> [FunctionListRule]? {
        parser(forLanguage: name)?.rules
    }

    /// Maximum pattern length accepted for a user-defined function-list rule.
    /// Longer patterns are rejected to avoid pathological regex work.
    public static let maxPatternLength = 500

    /// Validates rules by attempting to compile each regex. Returns the rules
    /// whose patterns compile successfully and are within size bounds.
    public static func validate(rules: [FunctionListRule]) -> [FunctionListRule] {
        rules.filter { rule in
            rule.pattern.count <= maxPatternLength
                && (try? NSRegularExpression(pattern: rule.pattern)) != nil
        }
    }

    // MARK: - Parsing

    private static func parse(data: Data) -> FunctionListDefinitions {
        guard let document = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]) else {
            return FunctionListDefinitions()
        }
        guard let root = document.rootElement() else {
            return FunctionListDefinitions()
        }

        // Accept <NotepadPlus><functionList>...</functionList></NotepadPlus>
        // and also a root-level <functionList>.
        let functionList = firstElement(named: "functionList", in: root)
            ?? (root.name == "functionList" ? root : nil)
        guard let functionList else { return FunctionListDefinitions() }

        var associations: [String: String] = [:]
        var parsers: [String: FunctionListParserDefinition] = [:]

        for node in functionList.children ?? [] {
            guard let element = node as? XMLElement, let name = element.name else { continue }
            switch name {
            case "associationMap":
                parseAssociations(in: element, into: &associations)
            case "parsers":
                parseParsers(in: element, into: &parsers)
            default:
                // Unknown elements are skipped (tolerant).
                continue
            }
        }

        return FunctionListDefinitions(associations: associations, parsers: parsers)
    }

    private static func parseAssociations(in element: XMLElement,
                                          into associations: inout [String: String]) {
        for node in element.children ?? [] {
            guard let child = node as? XMLElement, child.name == "association" else { continue }
            guard let lang = attribute("lang", in: child),
                  let parserID = attribute("id", in: child) ?? attribute("parser", in: child) else {
                continue
            }
            let key = lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = parserID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            associations[key] = value
        }
    }

    private static func parseParsers(in element: XMLElement,
                                     into parsers: inout [String: FunctionListParserDefinition]) {
        for node in element.children ?? [] {
            guard let child = node as? XMLElement, child.name == "parser" else { continue }
            guard let id = attribute("id", in: child), !id.isEmpty else { continue }
            let displayName = attribute("displayName", in: child) ?? id
            var rules: [FunctionListRule] = []
            for ruleNode in child.children ?? [] {
                guard let ruleElement = ruleNode as? XMLElement,
                      ruleElement.name == "function" else { continue }
                guard let kindRaw = attribute("kind", in: ruleElement),
                      let pattern = attribute("regex", in: ruleElement)
                        ?? attribute("pattern", in: ruleElement),
                      !pattern.isEmpty else {
                    continue
                }
                let kindName = kindRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard let kind = SymbolKind(rawValue: kindName) else { continue }
                rules.append(FunctionListRule(kind: kind, pattern: pattern))
            }
            parsers[id] = FunctionListParserDefinition(id: id,
                                                        displayName: displayName,
                                                        rules: rules)
        }
    }

    private static func firstElement(named name: String, in element: XMLElement) -> XMLElement? {
        for node in element.children ?? [] {
            if let child = node as? XMLElement, child.name == name {
                return child
            }
        }
        return nil
    }

    private static func attribute(_ name: String, in element: XMLElement) -> String? {
        element.attribute(forName: name)?.stringValue
    }
}
