import Foundation

extension LexerDefinition {

    /// The COBOL grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let cobolSource = #"""
    {
      "language": "COBOL",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:IDENTIFICATION|DIVISION|DATA|PROCEDURE|ENVIRONMENT|CONFIGURATION|WORKING-STORAGE|SECTION)\\b",
            "\\b(?i:PERFORM|MOVE|ADD|SUBTRACT|MULTIPLY|DIVIDE|COMPUTE|DISPLAY|ACCEPT)\\b",
            "\\b(?i:IF|ELSE|END-IF|EVALUATE|WHEN|OTHER|SET|TO|PIC|PICTURE|VALUE|OCCURS|REDEFINES|FILLER)\\b",
            "\\b(?i:STOP|RUN|CALL|OPEN|CLOSE|READ|WRITE|REWRITE|DELETE|START|NEXT|SENTENCE|PARAGRAPH)\\b",
            "\\b(?i:THRU|UNTIL|VARYING|FROM|BY|GIVING|NOT|AND|OR)\\b"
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
            "(?m)\\*[^\\n]*"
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
        "linePrefix": "*"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded COBOL definition. Decoding happens once, lazily.
    public static let cobolDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: cobolSource)
        } catch {
            preconditionFailure("Embedded COBOL lexer definition is invalid: \(error)")
        }
    }()
}
