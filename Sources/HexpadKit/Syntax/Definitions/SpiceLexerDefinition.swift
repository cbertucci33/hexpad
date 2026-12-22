import Foundation

extension LexerDefinition {

    /// The Spice grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let spiceSource = #"""
    {
      "language": "Spice",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:subckt|ends|model|param|tran|dc|ac|print|plot|include|lib|end|nodeset|ic|op|measure|step|temp)\\b",
            "\\b(?i:resistor|capacitor|inductor|voltage|current|diode|nmos|pmos|npn|pnp|v|i|r|c|l|d|q|m)\\b"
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
            "(?m)\\*[^\\n]*"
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
        "linePrefix": "*"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Spice definition. Decoding happens once, lazily.
    public static let spiceDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: spiceSource)
        } catch {
            preconditionFailure("Embedded Spice lexer definition is invalid: \(error)")
        }
    }()
}
