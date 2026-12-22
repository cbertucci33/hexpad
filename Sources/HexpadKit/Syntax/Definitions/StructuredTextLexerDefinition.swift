import Foundation

extension LexerDefinition {

    /// The Structured Text (IEC 61131-3) grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let structuredtextSource = #"""
    {
      "language": "Structured Text",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:IF|THEN|ELSE|ELSIF|END_IF|FOR|TO|BY|DO|END_FOR)\\b",
            "\\b(?i:WHILE|END_WHILE|REPEAT|UNTIL|END_REPEAT|CASE|OF|END_CASE)\\b",
            "\\b(?i:VAR|VAR_INPUT|VAR_OUTPUT|VAR_IN_OUT|VAR_GLOBAL|END_VAR)\\b",
            "\\b(?i:FUNCTION|END_FUNCTION|FUNCTION_BLOCK|END_FUNCTION_BLOCK)\\b",
            "\\b(?i:PROGRAM|END_PROGRAM|TYPE|END_TYPE|STRUCT|END_STRUCT|ARRAY)\\b",
            "\\b(?i:AND|OR|XOR|NOT|TRUE|FALSE|MOD|RETURN|EXIT|CONTINUE)\\b"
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
            "(?m)//[^\\n]*|(?s)\\(\\*.*?\\*\\)"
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
        "linePrefix": "//",
        "blockStart": "(*",
        "blockEnd": "*)"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Structured Text definition. Decoding happens once, lazily.
    public static let structuredtextDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: structuredtextSource)
        } catch {
            preconditionFailure("Embedded Structured Text lexer definition is invalid: \(error)")
        }
    }()
}
