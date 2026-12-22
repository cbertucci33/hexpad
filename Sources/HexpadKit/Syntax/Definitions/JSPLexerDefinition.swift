import Foundation

extension LexerDefinition {

    /// The JSP grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let jspSource = #"""
    {
      "language": "JSP",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:page|include|taglib|import|contentType|pageEncoding|session|buffer|errorPage|isELIgnored)\\b",
            "\\b(?i:package|class|interface|extends|implements|public|private|protected)\\b",
            "\\b(?i:static|final|abstract|synchronized|new|this|super|null|true|false)\\b",
            "\\b(?i:if|else|for|while|do|switch|case|default|break|continue|return)\\b",
            "\\b(?i:try|catch|finally|throw|throws|void|int|long|double|float|boolean|char|String)\\b",
            "\\b(?i:request|response|application|out|pageContext|config|exception)\\b"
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

    /// The decoded JSP definition. Decoding happens once, lazily.
    public static let jspDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: jspSource)
        } catch {
            preconditionFailure("Embedded JSP lexer definition is invalid: \(error)")
        }
    }()
}
