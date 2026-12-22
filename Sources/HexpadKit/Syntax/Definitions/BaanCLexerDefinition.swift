import Foundation

extension LexerDefinition {

    /// The BaanC grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let baancSource = #"""
    {
      "language": "BaanC",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:function|extern|domain|table|dialog|form|main)\\b",
            "\\b(?i:before|after|section|choice|field|declaration|end)\\b",
            "\\b(?i:if|then|else|endif|for|next|while|break|continue|return)\\b",
            "\\b(?i:string|long|double|date|time|boolean|select|case|default)\\b"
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
            "(?m)\\|[^\\n]*"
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
        "linePrefix": "|"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded BaanC definition. Decoding happens once, lazily.
    public static let baancDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: baancSource)
        } catch {
            preconditionFailure("Embedded BaanC lexer definition is invalid: \(error)")
        }
    }()
}
