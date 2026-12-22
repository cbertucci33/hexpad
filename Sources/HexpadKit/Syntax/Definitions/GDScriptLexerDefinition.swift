import Foundation

extension LexerDefinition {

    /// The GDScript grammar (Godot 4).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let gdscriptSource = #"""
    {
      "language": "GDScript",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(func|class|class_name|extends|var|const|signal|onready|export|static|tool)\\b",
            "\\b(if|elif|else|for|while|match|break|continue|pass|return|yield|await|preload|load)\\b",
            "\\b(self|true|false|null|and|or|not|in|is|as|enum)\\b"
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

    /// The decoded GDScript definition. Decoding happens once, lazily.
    public static let gdscriptDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: gdscriptSource)
        } catch {
            preconditionFailure("Embedded GDScript lexer definition is invalid: \(error)")
        }
    }()
}
