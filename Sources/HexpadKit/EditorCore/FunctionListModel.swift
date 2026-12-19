import Foundation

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
}
