import Foundation

extension LexerDefinition {

    /// The Fortran grammar (Fortran 90/95/2003/2008).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// Fortran keywords are case-insensitive. `!` starts a line comment.
    public static let fortranSource = #"""
    {
      "language": "Fortran",
      "rules": [
        {
          "name": "comment",
          "patterns": [
            "![^\\n]*"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "(?:\"[^\"\\n]*\"|'[^'\\n]*')"
          ]
        },
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:program|end|subroutine|function|module|use|implicit|none|integer|real|double|precision)\\b",
            "(?i)\\b(?:complex|logical|character|parameter|dimension)\\b",
            "(?i)\\b(?:allocatable|pointer|target|intent|in|out|inout)\\b",
            "(?i)\\b(?:optional|if|then|else|elseif|endif|do|enddo)\\b",
            "(?i)\\b(?:while|select|case|default|where|elsewhere|forall)\\b",
            "(?i)\\b(?:call|return|stop|continue|cycle|exit|print|read)\\b",
            "(?i)\\b(?:write|open|close|allocate|deallocate|nullify)\\b",
            "(?i)\\b(?:contains|interface|type|class|extends|abstract|procedure|public|private|associate|block)\\b",
            "(?i)\\b(?:concurrent|codimension|contiguous|critical|error)\\b",
            "(?i)\\b(?:enum|enumerator|equivalence|external|format)\\b",
            "(?i)\\b(?:goto|import|include|intrinsic|namelist|only)\\b",
            "(?i)\\b(?:operator|result|save|sequence|bind|value|volatile)\\b",
            "(?i)\\b(?:pure|elemental|recursive|non_overridable|nopass|pass|deferred|final|kind|len|data|common)\\b"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "(?i)\\b(?:\\d+(?:\\.\\d*)?(?:[de][+-]?\\d+)?|\\.\\d+(?:[de][+-]?\\d+)?)\\b"
          ]
        },
        {
          "name": "type",
          "patterns": [
            "(?i)\\b(?:integer|real|double\\s+precision|complex|logical|character)\\b"
          ]
        },
        {
          "name": "function",
          "patterns": [
            "(?i)\\b[a-z_]\\w*(?=\\s*\\()"
          ]
        }
      ],
      "symbols": [
        { "rule": "function", "kind": "function" }
      ],
      "comments": {
        "linePrefix": "!"
      },
      "brackets": [
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Fortran definition. Decoding happens once, lazily.
    public static let fortran: LexerDefinition = {
        do {
            return try LexerDefinition(json: fortranSource)
        } catch {
            preconditionFailure("Embedded Fortran lexer definition is invalid: \(error)")
        }
    }()
}
