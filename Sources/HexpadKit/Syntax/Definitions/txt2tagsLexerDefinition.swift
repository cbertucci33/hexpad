import Foundation

extension LexerDefinition {

    /// The txt2tags grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let txt2tagsSource = #"""
    {
      "language": "txt2tags",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?:%!include|%!preproc|%!postproc|%!target|%!options|%!encoding|%!language|%!raw)",
            "(?:%!style|%!template|%%%|%%toc|%%mtime|%%date|%%fname)"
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
            "(?m)%(?!!)[^\\n]*"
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

    /// The decoded txt2tags definition. Decoding happens once, lazily.
    public static let txt2tagsDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: txt2tagsSource)
        } catch {
            preconditionFailure("Embedded txt2tags lexer definition is invalid: \(error)")
        }
    }()
}
