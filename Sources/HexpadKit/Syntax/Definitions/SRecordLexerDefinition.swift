import Foundation

extension LexerDefinition {

    /// The S-Record grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let srecordSource = #"""
    {
      "language": "S-Record",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?m)^S(?:0|1|2|3|5|7|8|9)"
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
            "(?m)(?i)\\b[0-9A-F]{2,}\\b"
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
        "linePrefix": ";"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded S-Record definition. Decoding happens once, lazily.
    public static let srecordDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: srecordSource)
        } catch {
            preconditionFailure("Embedded S-Record lexer definition is invalid: \(error)")
        }
    }()
}
