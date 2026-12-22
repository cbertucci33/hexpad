import Foundation

extension LexerDefinition {

    /// The BlitzBasic grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let blitzbasicSource = #"""
    {
      "language": "Blitzbasic",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(Global|Local|Dim|Const|Function|End|If|Then|Else|ElseIf|EndIf|For|To|Next|Step)\\b",
            "(?i)\\b(While|Wend|Repeat|Until|Forever|Select|Case|Default|Return|Exit|Type|Field)\\b",
            "(?i)\\b(New|Delete|Each|Mod|And|Or|Xor|Not|True|False|Null)\\b"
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

    /// The decoded BlitzBasic definition. Decoding happens once, lazily.
    public static let blitzbasicDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: blitzbasicSource)
        } catch {
            preconditionFailure("Embedded BlitzBasic lexer definition is invalid: \(error)")
        }
    }()
}
