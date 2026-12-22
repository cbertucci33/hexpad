import Foundation

extension LexerDefinition {

    /// The Raku grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let rakuSource = #"""
    {
      "language": "Raku",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:my|our|has|sub|method|class|role|grammar|token|rule|regex|multi|proto|only)\\b",
            "\\b(?i:if|elsif|else|unless|with|orwith|without|for|loop|while|until|given|when|default)\\b",
            "\\b(?i:return|last|next|redo|try|CATCH|die|say|print|put|use|need|is|does|but)\\b",
            "\\b(?i:not|and|or|xor|True|False|Nil|Mu|Any|Int|Str|Bool|Array|Hash)\\b",
            "\\b(?i:Promise|Supply|Channel|await|react|whenever|start|supply|emit|done)\\b"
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

    /// The decoded Raku definition. Decoding happens once, lazily.
    public static let rakuDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: rakuSource)
        } catch {
            preconditionFailure("Embedded Raku lexer definition is invalid: \(error)")
        }
    }()
}
