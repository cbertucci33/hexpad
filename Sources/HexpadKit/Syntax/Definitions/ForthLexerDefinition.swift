import Foundation

extension LexerDefinition {

    /// The Forth grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let forthSource = #"""
    {
      "language": "Forth",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)(?<![\\w-])(?:dup|drop|swap|over|rot|nip|tuck|pick)(?![\\w-])",
            "(?i)(?<![\\w-])(?:roll|mod|negate|abs|min|max|and|or|xor|invert)(?![\\w-])",
            "(?i)(?<![\\w-])(?:if|else|then|endif|begin|until|while|repeat|do|loop|leave)(?![\\w-])",
            "(?i)(?<![\\w-])(?:variable|constant|create|allot|does|immediate|postpone|literal)(?![\\w-])",
            "(?i)(?<![\\w-])(?:emit|type|cr|words|forget)(?![\\w-])",
            "(?i)(?<![\\w-])(?:2dup|2drop|2swap|0=|0<|0>|<=|>=|<>|=|<|>)(?![\\w-])"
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
            "(?m)\\\\[^\\n]*"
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
        "linePrefix": "\\"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Forth definition. Decoding happens once, lazily.
    public static let forthDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: forthSource)
        } catch {
            preconditionFailure("Embedded Forth lexer definition is invalid: \(error)")
        }
    }()
}
