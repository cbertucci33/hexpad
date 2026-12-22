import Foundation

extension LexerDefinition {

    /// The PureBasic grammar (`.pb` and `.pbi` files).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// PureBasic keywords are case-insensitive, so every keyword pattern sets
    /// the `(?i)` flag. Semicolons start comments.
    public static let purebasicSource = #"""
    {
      "language": "Purebasic",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:ForEver|ForEach|ElseIf|EndIf|Else|If|For|To|Step|Next|While|Wend)\\b",
            "(?i)\\b(?:Repeat|Until|Select|Case|Default|EndSelect|ProcedureReturn|EndProcedure)\\b",
            "(?i)\\b(?:Procedure|Return|Break|Continue|Declare|Global|Protected|Shared|Static)\\b",
            "(?i)\\b(?:Dim|Redim|NewList|NewMap|Define|Structure|EndStructure|Interface|EndInterface)\\b",
            "(?i)\\b(?:Enumeration|EndEnumeration|DataSection|EndDataSection|Macro|EndMacro)\\b",
            "(?i)\\b(?:Import|EndImport|IncludeFile|Module|EndModule|Or|And|Not|XOr|True|False)\\b"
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

    /// The decoded PureBasic definition. Decoding happens once, lazily.
    public static let purebasicDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: purebasicSource)
        } catch {
            preconditionFailure("Embedded Purebasic lexer definition is invalid: \(error)")
        }
    }()
}
