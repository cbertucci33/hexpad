import Foundation

extension LexerDefinition {

    /// The ESCRIPT grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let escriptSource = #"""
    {
      "language": "ESCRIPT",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:if|else|elseif|endif|while|endwhile|for|endfor)\\b",
            "\\b(?i:function|endfunction|return|break|continue|var|global|local)\\b",
            "\\b(?i:print|input|true|false|null|and|or|not)\\b"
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

    /// The decoded ESCRIPT definition. Decoding happens once, lazily.
    public static let escriptDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: escriptSource)
        } catch {
            preconditionFailure("Embedded ESCRIPT lexer definition is invalid: \(error)")
        }
    }()
}
