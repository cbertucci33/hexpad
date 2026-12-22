import Foundation

extension LexerDefinition {

    /// The ActionScript grammar (ActionScript 3.0).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let actionscriptSource = #"""
    {
      "language": "ActionScript",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(package|import|class|interface|extends|implements|public|private)\\b",
            "\\b(protected|internal|static|final|var|const)\\b",
            "\\b(function|return|if|else|for|foreach|while|do|switch|case)\\b",
            "\\b(default|break|continue|try|catch|finally|throw)\\b",
            "\\b(new|delete|typeof|is|as|in|with|use|each|get|set|super|this|null|true|false|undefined|void)\\b"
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
            "(?m)//[^\\n]*|(?ms)/\\*[\\s\\S]*?\\*/"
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

    /// The decoded ActionScript definition. Decoding happens once, lazily.
    public static let actionscriptDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: actionscriptSource)
        } catch {
            preconditionFailure("Embedded ActionScript lexer definition is invalid: \(error)")
        }
    }()
}
