import Foundation

extension LexerDefinition {

    /// The Visual Basic grammar (`.vb` and `.vbs` files).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// Visual Basic keywords are case-insensitive, so every keyword pattern
    /// sets the `(?i)` flag.
    public static let visualbasicSource = #"""
    {
      "language": "Visual Basic",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:Dim|As|New|If|Then|ElseIf|Else|End|For|To|Step|Next|Each|In)\\b",
            "(?i)\\b(?:While|Wend|Do|Loop|Until|Select|Case|Function|Sub|Return|Exit)\\b",
            "(?i)\\b(?:ByVal|ByRef|Optional|Public|Private|Protected|Friend|Static|Const)\\b",
            "(?i)\\b(?:Class|Module|Interface|Implements|Inherits|Overrides|Property|Get|Set)\\b",
            "(?i)\\b(?:Try|Catch|Finally|Throw|On|Error|Resume|GoTo|With)\\b",
            "(?i)\\b(?:True|False|Nothing|IsNot|Is|And|Or|Not|Xor|Mod)\\b"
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

    /// The decoded Visual Basic definition. Decoding happens once, lazily.
    public static let visualbasicDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: visualbasicSource)
        } catch {
            preconditionFailure("Embedded Visual Basic lexer definition is invalid: \(error)")
        }
    }()
}
