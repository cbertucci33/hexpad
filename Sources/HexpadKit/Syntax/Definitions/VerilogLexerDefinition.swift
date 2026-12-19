import Foundation

extension LexerDefinition {

    /// The Verilog grammar (Verilog-2005 / IEEE 1364).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let verilogSource = #"""
    {
      "language": "Verilog",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?:module|endmodule|input|output|inout|wire|reg|integer|real|time|realtime|parameter)\\b",
            "\\b(?:localparam|genvar|assign|always|initial|begin|end|if|else|case|casez|casex)\\b",
            "\\b(?:endcase|for|while|repeat|forever|function|endfunction|task|endtask|generate)\\b",
            "\\b(?:endgenerate|posedge|negedge|or|and|not|nand|nor|xor|xnor|buf|bufif0|bufif1|notif0)\\b",
            "\\b(?:notif1|pullup|pulldown|cmos|nmos|pmos|rcmos|rnmos|rpmos|tran|tranif0|tranif1)\\b",
            "\\b(?:rtran|rtranif0|rtranif1|specify|endspecify|table|endtable|primitive|endprimitive)\\b",
            "\\b(?:force|release|wait|fork|join|disable|deassign|defparam|signed|unsigned|automatic)\\b",
            "\\b(?:supply0|supply1|tri|triand|trior|tri0|tri1|wand|wor|uwire|default|event)\\b"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\""
          ]
        },
        {
          "name": "comment",
          "patterns": [
            "(?m)//[^\\n]*|(?ms)/\\*[\\s\\S]*?\\*/"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "\\b(?:\\d+'[bBoOdDhH][0-9a-fA-F_xXzZ?]+|\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)\\b"
          ]
        },
        {
          "name": "type",
          "patterns": [
            "\\b(?:wire|reg|integer|real|time|realtime|signed|event|genvar)\\b"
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

    /// The decoded Verilog definition. Decoding happens once, lazily.
    public static let verilog: LexerDefinition = {
        do {
            return try LexerDefinition(json: verilogSource)
        } catch {
            preconditionFailure("Embedded Verilog lexer definition is invalid: \(error)")
        }
    }()
}
