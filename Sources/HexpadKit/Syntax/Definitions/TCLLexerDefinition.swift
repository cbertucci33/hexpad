import Foundation

extension LexerDefinition {

    /// The TCL grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let tclSource = #"""
    {
      "language": "TCL",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(proc|set|unset|if|else|elseif|for|foreach|while|switch|break|continue|return)\\b",
            "\\b(namespace|package|variable|global|array|list|upvar|uplevel|expr|source|file|open)\\b",
            "\\b(close|puts|gets|read|eval|exec|catch|try|error|throw|rename|string|regexp|regsub)\\b",
            "\\b(lindex|llength|lappend|lsort|incr|append|subst|format|scan)\\b"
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
            "(?m)#[^\\n]*"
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
        "linePrefix": "#"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded TCL definition. Decoding happens once, lazily.
    public static let tclDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: tclSource)
        } catch {
            preconditionFailure("Embedded TCL lexer definition is invalid: \(error)")
        }
    }()
}
