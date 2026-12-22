import Foundation

extension LexerDefinition {

    /// The Intel HEX grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let intelhexSource = #"""
    {
      "language": "Intel HEX",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            ":00000001FF",
            ":02000004",
            ":02000000",
            ":02000002",
            ":02000003",
            ":02000005",
            ":04000001",
            ":00",
            ":01",
            ":02",
            ":03",
            ":04",
            ":05"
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

    /// The decoded Intel HEX definition. Decoding happens once, lazily.
    public static let intelhexDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: intelhexSource)
        } catch {
            preconditionFailure("Embedded Intel HEX lexer definition is invalid: \(error)")
        }
    }()
}
