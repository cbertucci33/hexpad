import Foundation

extension LexerDefinition {

    /// The ASP grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// ASP embeds VBScript, whose keywords are case-insensitive, so every
    /// keyword pattern sets the `(?i)` flag.
    public static let aspSource = #"""
    {
      "language": "ASP",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:If|Then|Else|ElseIf|End|For|To|Step|Next|Each|In)\\b",
            "(?i)\\b(?:While|Wend|Do|Loop|Until|Select|Case|Function|Sub|Return|Exit)\\b",
            "(?i)\\b(?:Dim|ReDim|Const|Set|Get|Public|Private|Class|On|Error|Resume|GoTo|With)\\b",
            "(?i)\\b(?:True|False|Nothing|And|Or|Not|Xor|Mod)\\b",
            "(?i)\\b(?:Response|Request|Session|Application|Server|Err|CreateObject)\\b",
            "(?i)\\b(?:Write|Redirect|BinaryWrite|Cookies|QueryString|Form|ServerVariables)\\b"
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

    /// The decoded ASP definition. Decoding happens once, lazily.
    public static let aspDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: aspSource)
        } catch {
            preconditionFailure("Embedded ASP lexer definition is invalid: \(error)")
        }
    }()
}
