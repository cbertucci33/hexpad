import Foundation

extension LexerDefinition {

    /// The JSON5 grammar, modelled on `JSONLexerDefinition`.
    ///
    /// The source of truth is the JSON text below rather than a `.json5`
    /// resource file. `Package.swift` declares no `resources:` for the
    /// `HexpadKit` target, so a loose file would be reported as an unhandled
    /// resource and would not be present in the built module unless the
    /// manifest were changed. Keeping the JSON as an embedded string preserves
    /// the data-driven format while staying inside the Syntax scope.
    ///
    /// JSON5 extends JSON with comments, single-quoted strings, unquoted keys,
    /// trailing commas, and the `Infinity`/`NaN` literals, so unlike JSON it
    /// declares comment syntax and the extra keyword spellings.
    public static let json5Source = #"""
    {
      "language": "JSON5",
      "rules": [
        {
          "name": "keyword",
          "patterns": ["true", "false", "null", "Infinity", "NaN"]
        },
        {
          "name": "comment",
          "patterns": [
            "(?m)//[^\\n]*",
            "(?ms)/\\*[\\s\\S]*?\\*/"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\"",
            "'[^'\\\\]*(?:\\\\.[^'\\\\]*)*'"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "[+-]?(?:0[xX][0-9a-fA-F]+|(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][+-]?\\d+)?)"
          ]
        },
        {
          "name": "function",
          "patterns": ["\\b[a-zA-Z_$]\\w*(?=\\s*\\()"]
        }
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

    /// The decoded JSON5 definition. Decoding happens once, lazily.
    public static let json5Definition: LexerDefinition = {
        do {
            return try LexerDefinition(json: json5Source)
        } catch {
            preconditionFailure("Embedded JSON5 lexer definition is invalid: \(error)")
        }
    }()
}
