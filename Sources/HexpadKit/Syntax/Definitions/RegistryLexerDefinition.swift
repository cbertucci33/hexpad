import Foundation

extension LexerDefinition {

    /// The Registry grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let registrySource = #"""
    {
      "language": "Registry",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:Windows Registry Editor Version 5\\.00|REGEDIT4)\\b",
            "\\b(?i:HKEY_CLASSES_ROOT|HKEY_CURRENT_USER|HKEY_LOCAL_MACHINE|HKEY_USERS|HKEY_CURRENT_CONFIG)\\b",
            "\\b(?i:hex|dword|delete|currentversion|default)\\b",
            "(?i:\\bhex\\((?:2|7|b)\\))"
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

    /// The decoded Registry definition. Decoding happens once, lazily.
    public static let registryDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: registrySource)
        } catch {
            preconditionFailure("Embedded Registry lexer definition is invalid: \(error)")
        }
    }()
}
