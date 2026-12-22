import Foundation

extension LexerDefinition {

    /// The REBOL grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let rebolSource = #"""
    {
      "language": "REBOL",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:if|either|unless|case|switch|foreach|repeat|loop|while|until|for|forall|forever|func|function)\\b",
            "\\b(?i:does|return|exit|break|continue|local|make|object|copy|append|insert|remove|find)\\b",
            "\\b(?i:select|pick|poke|length|head|tail|next|back|first|second|third|true|false|none|and|or|not|xor)\\b"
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
            "(?m);[^\\n]*"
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
        "linePrefix": ";"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded REBOL definition. Decoding happens once, lazily.
    public static let rebolDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: rebolSource)
        } catch {
            preconditionFailure("Embedded REBOL lexer definition is invalid: \(error)")
        }
    }()
}
