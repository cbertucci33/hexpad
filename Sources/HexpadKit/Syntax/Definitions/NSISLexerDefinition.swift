import Foundation

extension LexerDefinition {

    /// The NSIS grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let nsisSource = #"""
    {
      "language": "NSIS",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i)(?:Section|SectionEnd|SectionIn|SubSection|Function|EndFunction|If|Else|EndIf|IfDef|IfNDef)\\b",
            "\\b(?i)(?:Macro|MacroEnd|Var|OutFile|Name|InstallDir|InstallDirRegKey|SetCompressor)\\b",
            "\\b(?i)(?:RequestExecutionLevel|Page|PageEx|PageExEnd|UninstPage|UninstSection|UninstSectionEnd|Call)\\b",
            "\\b(?i)(?:Return|Push|Pop|StrLen|IntOp|IntCmp|StrCmp|StrCmpS|MessageBox|DetailPrint|Exec|ExecWait)\\b",
            "\\b(?i)(?:File|Delete|RMDir|CreateDirectory|SetOutPath|WriteRegStr|WriteRegDWORD|ReadRegStr)\\b",
            "\\b(?i)(?:DeleteRegKey|SetShellVarContext|SilentInstall|SilentUninstall|LangString|LoadLanguageFile)\\b"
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
        "linePrefix": "#",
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

    /// The decoded NSIS definition. Decoding happens once, lazily.
    public static let nsisDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: nsisSource)
        } catch {
            preconditionFailure("Embedded NSIS lexer definition is invalid: \(error)")
        }
    }()
}
