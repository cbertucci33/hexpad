import Foundation

extension LexerDefinition {

    /// The Gui4Cli grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let gui4cliSource = #"""
    {
      "language": "Gui4Cli",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:gui|window|button|text|edit|list|combo|bar|menu|item|xpos|ypos|xsize|ysize|label|image|font)\\b",
            "\\b(?i:color|bgcolor|fgcolor|attributes|command|if|else|endif|switch|case|endswitch)\\b",
            "\\b(?i:for|next|while|endwhile|goto|gosub|return|end|sleep|run|close|update)\\b",
            "\\b(?i:beep|message|ask|file|dir|copy|delete|rename)\\b"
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

    /// The decoded Gui4Cli definition. Decoding happens once, lazily.
    public static let gui4cliDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: gui4cliSource)
        } catch {
            preconditionFailure("Embedded Gui4Cli lexer definition is invalid: \(error)")
        }
    }()
}
