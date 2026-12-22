import Foundation

extension LexerDefinition {

    /// The CoffeeScript grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let coffeescriptSource = #"""
    {
      "language": "CoffeeScript",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(if|then|else|unless|for|in|of|by|while|until|loop|when|switch|try|catch|finally)\\b",
            "\\b(throw|class|extends|super|new|return|break|continue|this|true|false|null|undefined)\\b",
            "\\b(yes|no|on|off|and|or|not|is|isnt|typeof|instanceof|delete|do|yield|await)\\b"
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

    /// The decoded CoffeeScript definition. Decoding happens once, lazily.
    public static let coffeescriptDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: coffeescriptSource)
        } catch {
            preconditionFailure("Embedded CoffeeScript lexer definition is invalid: \(error)")
        }
    }()
}
