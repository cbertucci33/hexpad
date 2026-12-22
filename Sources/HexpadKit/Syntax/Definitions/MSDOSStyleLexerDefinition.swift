import Foundation

extension LexerDefinition {

    /// The MS-DOS Style grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let msdosstyleSource = #"""
    {
      "language": "MS-DOS Style",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "[═║╔╗╚╝╠╣╦╩╬─│┌┐└┘├┤┬┴┼]+"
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

    /// The decoded MS-DOS Style definition. Decoding happens once, lazily.
    public static let msdosstyleDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: msdosstyleSource)
        } catch {
            preconditionFailure("Embedded MS-DOS Style lexer definition is invalid: \(error)")
        }
    }()
}
