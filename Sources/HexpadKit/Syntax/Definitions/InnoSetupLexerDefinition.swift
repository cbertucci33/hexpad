import Foundation

extension LexerDefinition {

    /// The Inno Setup grammar (Inno Setup script `.iss` files).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// An Inno Setup script mixes `[Section]` names and directives with a
    /// Pascal-like `[Code]` section, so the keyword rule covers all three.
    /// Semicolons start comments, as in INI files.
    public static let innosetupSource = #"""
    {
      "language": "Inno Setup",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(Setup|Files|Registry|Run|Icons|Code|Tasks|Dirs|Languages|Messages|Types|Components)\\b",
            "\\b(CustomMessages|UninstallRun|UninstallDelete)\\b",
            "\\b(appName|appVersion|defaultDirName|outputDir|outputBaseFilename|compression|source|destDir)\\b",
            "\\b(flags|filename|parameters|name|value|type|data|section)\\b",
            "\\b(function|begin|end|if|then|else|for|to|do|while|var|const|procedure)\\b"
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

    /// The decoded Inno Setup definition. Decoding happens once, lazily.
    public static let innosetupDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: innosetupSource)
        } catch {
            preconditionFailure("Embedded Inno Setup lexer definition is invalid: \(error)")
        }
    }()
}
