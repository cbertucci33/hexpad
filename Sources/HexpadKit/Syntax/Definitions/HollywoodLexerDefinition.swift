import Foundation

extension LexerDefinition {

    /// The Hollywood grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let hollywoodSource = #"""
    {
      "language": "Hollywood",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:If|Then|Else|ElseIf|EndIf|For|To|Step|Next|While|Wend)\\b",
            "\\b(?i:Repeat|Until|Forever|Switch|Case|Default|EndSwitch)\\b",
            "\\b(?i:Function|EndFunction|Return|Local|Global|Break|Continue|Goto|Do)\\b",
            "\\b(?i:And|Or|Not|True|False|Nil)\\b"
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
        "linePrefix": "//"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Hollywood definition. Decoding happens once, lazily.
    public static let hollywoodDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: hollywoodSource)
        } catch {
            preconditionFailure("Embedded Hollywood lexer definition is invalid: \(error)")
        }
    }()
}
