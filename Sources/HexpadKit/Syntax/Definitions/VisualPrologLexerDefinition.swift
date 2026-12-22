import Foundation

extension LexerDefinition {

    /// The Visual Prolog grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let visualprologSource = #"""
    {
      "language": "Visual Prolog",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:class|implement|interface|namespace|domains|predicates|clauses|facts)\\b",
            "\\b(?i:constants|goal|include|supports|inherits|constructors|properties)\\b",
            "\\b(?i:if|then|else|elseif|endif|foreach|do|end\\ foreach)\\b",
            "\\b(?i:fail|succeed|cut|true|false|not|and|or|mod|rem|div)\\b",
            "\\b(?i:try|catch|finally|throw|run|assert|asserta|assertz|retract|retractall)\\b",
            "\\b(?i:findall|bagof|setof|member|append|length)\\b",
            "\\b(?i:my|private|protected|public|open|sealed)\\b"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "(?:\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\"|'[^'\\\\]*(?:\\\\.[^'\\\\]*)*')"
          ]
        },
        {
          "name": "comment",
          "patterns": [
            "(?m)%[^\\n]*"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "\\b(?:0[xX][0-9a-fA-F]+|0[bB][01]+|\\d+(?:\\.\\d*)?(?:[eE][+-]?\\d+)?)[uUlLfF]*\\b"
          ]
        },
        {
          "name": "function",
          "patterns": [
            "\\b[a-zA-Z_]\\w*(?=\\s*\\()"
          ]
        }
      ],
      "comments": {
        "linePrefix": "%"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Visual Prolog definition. Decoding happens once, lazily.
    public static let visualprologDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: visualprologSource)
        } catch {
            preconditionFailure("Embedded Visual Prolog lexer definition is invalid: \(error)")
        }
    }()
}
