import Foundation

extension LexerDefinition {

    /// The SAS grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let sasSource = #"""
    {
      "language": "SAS",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:data|set|run|if|then|else|do|end|proc|by|where|merge|keep|drop|rename|retain|array|input|cards)\\b",
            "\\b(?i:datalines|output|put|length|format|informat|label|bygroup|class|model|var|quit|macro|mend|let)\\b"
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
            "(?m)//[^\\n]*"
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
      "symbols": [
        { "rule": "function", "kind": "function" }
      ],
      "comments": {
        "linePrefix": "//",
        "blockStart": "/*",
        "blockEnd": "*/"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded SAS definition. Decoding happens once, lazily.
    public static let sasDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: sasSource)
        } catch {
            preconditionFailure("Embedded SAS lexer definition is invalid: \(error)")
        }
    }()
}
