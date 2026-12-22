import Foundation

extension LexerDefinition {

    /// The Escape Sequence (ANSI) grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let escapeSequenceANSISource = #"""
    {
      "language": "Escape Sequence (ANSI)",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?:0m|1m|2m|3m|4m|5m|7m|8m|30m|31m|32m|33m|34m|35m|36m|37m|39m|40m|41m|42m|43m|44m|45m|46m|47m|49m)\\b",
            "\\b(?:90m|91m|92m|93m|94m|95m|96m|97m|100m|101m|102m|103m|104m|105m|106m|107m|2J|H|K|s|u)\\b"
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

    /// The decoded Escape Sequence (ANSI) definition. Decoding happens once, lazily.
    public static let escapeSequenceANSIDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: escapeSequenceANSISource)
        } catch {
            preconditionFailure("Embedded Escape Sequence (ANSI) lexer definition is invalid: \(error)")
        }
    }()
}
