import Foundation

extension LexerDefinition {

    /// The OScript grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let oscriptSource = #"""
    {
      "language": "OScript",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:Function|End|If|Else|ElseIf|EndIf|For|EndFor)\\b",
            "\\b(?i:While|EndWhile|Switch|Case|Default|EndSwitch)\\b",
            "\\b(?i:Return|Break|Continue|Do|Until)\\b",
            "\\b(?i:Local|Dynamic|Object|Integer|String|Boolean|List|Record|Assoc|Error)\\b",
            "\\b(?i:Dbg|Script|Call|Run|Sleep|Goto|Sub|EndSub|Compile)\\b"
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
        "linePrefix": "//",
        "blockStart": "/*",
        "blockEnd": "*/"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded OScript definition. Decoding happens once, lazily.
    public static let oscriptDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: oscriptSource)
        } catch {
            preconditionFailure("Embedded OScript lexer definition is invalid: \(error)")
        }
    }()
}
