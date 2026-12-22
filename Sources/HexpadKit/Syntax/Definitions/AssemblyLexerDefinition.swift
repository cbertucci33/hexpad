import Foundation

extension LexerDefinition {

    /// The Assembly grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let assemblySource = #"""
    {
      "language": "Assembly",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:mov|push|pop|add|sub|mul|div|inc|dec|cmp|jmp|je|jne|jg|jl)\\b",
            "\\b(?i:jz|jnz|call|ret|lea|nop|xor|and|or|not|shl|shr|int|org)\\b",
            "\\b(?i:db|dw|dd|dq|equ|section|global|extern|macro|endm|if|else|endif|proc|endp|public|include)\\b"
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
            "(?m);[^\\n]*"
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
        "linePrefix": ";"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Assembly definition. Decoding happens once, lazily.
    public static let assemblyDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: assemblySource)
        } catch {
            preconditionFailure("Embedded Assembly lexer definition is invalid: \(error)")
        }
    }()
}
