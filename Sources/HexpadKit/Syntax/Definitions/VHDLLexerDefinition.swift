import Foundation

extension LexerDefinition {

    /// The VHDL grammar (VHDL-2008).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// VHDL keywords are case-insensitive. `--` starts a line comment. Strings
    /// double an embedded quote.
    public static let vhdlSource = #"""
    {
      "language": "VHDL",
      "rules": [
        {
          "name": "comment",
          "patterns": [
            "--[^\\n]*"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "\"(?:[^\"]|\"\")*\"|'(?:[^'\\\\]|\\\\.)'"
          ]
        },
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:library|use|entity|architecture|is|of|port|generic|map|signal|variable)\\b",
            "(?i)\\b(?:constant|type|subtype|begin|end|process|if|then|elsif|else|case|when|others)\\b",
            "(?i)\\b(?:for|loop|while|generate|return|function|procedure|package|body|component)\\b",
            "(?i)\\b(?:configuration|record|array|in|out|inout|buffer|linkage|open|downto|to|range)\\b",
            "(?i)\\b(?:with|select|wait|until|after|report|severity|assert|null|not|and|or|nand)\\b",
            "(?i)\\b(?:nor|xor|xnor|mod|rem|abs|sll|srl|sla|sra|rol|ror|all|file|attribute|alias)\\b",
            "(?i)\\b(?:group|literal|units|impure|pure|shared|protected|transport|inertial|reject)\\b",
            "(?i)\\b(?:disconnect|postponed|register|guarded|block|exit|next|true|false|context)\\b"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "(?i)\\b(?:\\d+#[0-9a-fA-F_]+#(?:[eE][+-]?\\d+)?|\\d[\\d_]*(?:\\.\\d[\\d_]*)?(?:[eE][+-]?\\d+)?)\\b"
          ]
        },
        {
          "name": "type",
          "patterns": [
            "(?i)\\b(?:std_logic|std_logic_vector|std_ulogic|std_ulogic_vector)\\b",
            "(?i)\\b(?:signed|unsigned|integer|natural|positive|real|boolean)\\b",
            "(?i)\\b(?:bit|bit_vector|character|string|time|severity_level)\\b",
            "(?i)\\b(?:boolean_vector|integer_vector|real_vector|time_vector)\\b"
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
        "linePrefix": "--"
      },
      "brackets": [
        { "open": "(", "close": ")" }
      ]
    }
    """#

    /// The decoded VHDL definition. Decoding happens once, lazily.
    public static let vhdl: LexerDefinition = {
        do {
            return try LexerDefinition(json: vhdlSource)
        } catch {
            preconditionFailure("Embedded VHDL lexer definition is invalid: \(error)")
        }
    }()
}
