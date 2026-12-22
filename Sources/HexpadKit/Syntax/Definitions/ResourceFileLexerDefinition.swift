import Foundation

extension LexerDefinition {

    /// The Resource file grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let resourcefileSource = #"""
    {
      "language": "Resource file",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:MENU|MENUITEM|POPUP|DIALOG|DIALOGEX|CAPTION|FONT|STYLE|EXSTYLE|BEGIN|END)\\b",
            "\\b(?i:ICON|BITMAP|CURSOR|VERSIONINFO|FILEVERSION|PRODUCTVERSION|STRINGTABLE|ACCELERATORS)\\b",
            "\\b(?i:DEFPUSHBUTTON|PUSHBUTTON|EDITTEXT|LTEXT|RTEXT|COMBOBOX|LISTBOX|GROUPBOX|CONTROL)\\b"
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

    /// The decoded Resource file definition. Decoding happens once, lazily.
    public static let resourcefileDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: resourcefileSource)
        } catch {
            preconditionFailure("Embedded Resource file lexer definition is invalid: \(error)")
        }
    }()
}
