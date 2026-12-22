import Foundation

extension LexerDefinition {

    /// The TeX grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let texSource = #"""
    {
      "language": "TeX",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\\\(?:documentclass|usepackage|begin|end|section|subsection)\\b",
            "\\\\(?:subsubsection|paragraph|textbf|textit|emph|ref)\\b",
            "\\\\(?:label|cite|frac|sqrt|sum|int|left|right)\\b",
            "\\\\(?:alpha|beta|gamma|item|title|author|date)\\b",
            "\\\\(?:maketitle|tableofcontents|newcommand|renewcommand|input|include|def|let|newenvironment)\\b"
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

    /// The decoded TeX definition. Decoding happens once, lazily.
    public static let texDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: texSource)
        } catch {
            preconditionFailure("Embedded TeX lexer definition is invalid: \(error)")
        }
    }()
}
