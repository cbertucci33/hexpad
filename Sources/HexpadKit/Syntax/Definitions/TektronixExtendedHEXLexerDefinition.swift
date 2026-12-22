import Foundation

extension LexerDefinition {

    /// The Tektronix extended HEX grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let tektronixhexSource = #"""
    {
      "language": "Tektronix extended HEX",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "%%",
            "%\\."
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

    /// The decoded Tektronix extended HEX definition. Decoding happens once, lazily.
    public static let tektronixhexDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: tektronixhexSource)
        } catch {
            preconditionFailure("Embedded Tektronix extended HEX lexer definition is invalid: \(error)")
        }
    }()
}
