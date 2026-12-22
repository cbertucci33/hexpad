import Foundation

extension LexerDefinition {

    /// The MMIXAL grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let mmixalSource = #"""
    {
      "language": "MMIXAL",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:ADD|SUB|MUL|DIV|ADDU|SUBU|MULU|DIVU|CMP|CMPU|NEG|NEGU|SL|SR|SLU|SRU)\\b",
            "\\b(?i:AND|OR|XOR|ANDN|ORN|NAND|NOR|NXOR|SET|SETL|INCH|INCML|INCMH|INCL|PUT|GET)\\b",
            "\\b(?i:LDA|LDB|LDBU|LDW|LDWU|LDT|LDTU|LDO|LDOU|STB|STBU|STW|STWU|STT|STTU|STO|STOU)\\b",
            "\\b(?i:JMP|BN|BZ|BP|BNN|BNZ|BNP|PBN|PBNZ|PBP|PBNP|CSN|CSZ|CSP|CSNN|CSNZ|CSNP)\\b",
            "\\b(?i:POP|PUSHJ|PUSHGO|GO|TRAP|LOC|GREG|IS|BYTE|WYDE|TETRA|OCTA)\\b"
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
            "(?m)%[^\\n]*"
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
        "linePrefix": "%"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded MMIXAL definition. Decoding happens once, lazily.
    public static let mmixalDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: mmixalSource)
        } catch {
            preconditionFailure("Embedded MMIXAL lexer definition is invalid: \(error)")
        }
    }()
}
