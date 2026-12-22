import Foundation

extension LexerDefinition {

    /// The Nncrontab grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let nncrontabSource = #"""
    {
      "language": "Nncrontab",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:MAILTO|MAILFROM|PATH|SHELL|HOME|CRON_TZ|RANDOM_DELAY)\\b",
            "(?i:@reboot|@yearly|@annually|@monthly|@weekly|@daily|@midnight|@hourly)\\b"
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

    /// The decoded Nncrontab definition. Decoding happens once, lazily.
    public static let nncrontabDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: nncrontabSource)
        } catch {
            preconditionFailure("Embedded Nncrontab lexer definition is invalid: \(error)")
        }
    }()
}
