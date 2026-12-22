import Foundation

extension LexerDefinition {

    /// The Smalltalk grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let smalltalkSource = #"""
    {
      "language": "Smalltalk",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:self|super|nil|true|false|new|initialize|subclass)\\b",
            "(?i)\\b(?:instanceVariableNames|classVariableNames|package|yourself|isNil|notNil)\\b",
            "(?i)\\b(?:and|or|not|ifTrue|ifFalse|whileTrue|whileFalse)\\b",
            "(?i)\\b(?:do|collect|select|reject|inject|into|at|atPut|printOn)\\b"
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
        "blockStart": "\"",
        "blockEnd": "\""
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Smalltalk definition. Decoding happens once, lazily.
    public static let smalltalkDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: smalltalkSource)
        } catch {
            preconditionFailure("Embedded Smalltalk lexer definition is invalid: \(error)")
        }
    }()
}
