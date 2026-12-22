import Foundation

extension LexerDefinition {

    /// The PostScript grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let postscriptSource = #"""
    {
      "language": "PostScript",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:def|begin|end|if|ifelse|for|forall|repeat|loop|exit|stopped|stop)\\b",
            "\\b(?i:dup|exch|pop|copy|index|roll|clear|count|mark|cleartomark|counttomark)\\b",
            "\\b(?i:moveto|lineto|curveto|closepath|stroke|fill|newpath|setrgbcolor|setgray)\\b",
            "\\b(?i:show|findfont|scalefont|setfont|save|restore)\\b"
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
            "(?m)%[^\\n]*"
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
        "linePrefix": "%"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded PostScript definition. Decoding happens once, lazily.
    public static let postscriptDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: postscriptSource)
        } catch {
            preconditionFailure("Embedded PostScript lexer definition is invalid: \(error)")
        }
    }()
}
