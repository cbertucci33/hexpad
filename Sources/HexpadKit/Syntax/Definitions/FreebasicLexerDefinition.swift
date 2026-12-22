import Foundation

extension LexerDefinition {

    /// The Freebasic grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let freebasicSource = #"""
    {
      "language": "Freebasic",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:Dim|As|If|Then|Else|ElseIf|EndIf|For|To|Step|Next|Each|In)\\b",
            "\\b(?i:While|Wend|Do|Loop|Until|Select|Case|Function|Sub|Return|Exit)\\b",
            "\\b(?i:Shared|Static|Const|Redim|Preserve|Type|End|Enum|Attr|With|Declare|Extern)\\b",
            "\\b(?i:ByVal|ByRef|Over|Operator|True|False|And|Or|Not|Xor|Mod)\\b",
            "\\b(?i:Print|Input|Open|Close|Line|Get|Put)\\b"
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
            "(?m)'[^\\n]*"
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
        "linePrefix": "'"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Freebasic definition. Decoding happens once, lazily.
    public static let freebasicDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: freebasicSource)
        } catch {
            preconditionFailure("Embedded Freebasic lexer definition is invalid: \(error)")
        }
    }()
}
