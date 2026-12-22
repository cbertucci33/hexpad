import Foundation

extension LexerDefinition {

    /// The AutoIt grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let autoitSource = #"""
    {
      "language": "AutoIt",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:If|Then|Else|ElseIf|EndIf|For|To|Step|Next|While|Wend|Do|Until|Switch|Case|EndSwitch)\\b",
            "\\b(?i:Func|EndFunc|Return|Exit|Local|Global|Const|Dim|Static|ByRef|Select|ContinueLoop|ExitLoop)\\b",
            "\\b(?i:True|False|Default|Null)\\b"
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

    /// The decoded AutoIt definition. Decoding happens once, lazily.
    public static let autoitDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: autoitSource)
        } catch {
            preconditionFailure("Embedded AutoIt lexer definition is invalid: \(error)")
        }
    }()
}
