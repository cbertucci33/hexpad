import Foundation

extension LexerDefinition {

    /// The ErrorList grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let errorlistSource = #"""
    {
      "language": "ErrorList",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:error|warning|fatal|note|info|undefined|unreferenced|expected|found|missing|cannot|failed)\\b"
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
      "comments": {
        "linePrefix": "//"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded ErrorList definition. Decoding happens once, lazily.
    public static let errorlistDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: errorlistSource)
        } catch {
            preconditionFailure("Embedded ErrorList lexer definition is invalid: \(error)")
        }
    }()
}
