import Foundation

extension LexerDefinition {

    /// The CSound grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let csoundSource = #"""
    {
      "language": "CSound",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:instr|endin|opcode|endop|sr|kr|ksmps|nchnls|0dbfs|gi|gk|ga|k|a|i|p)\\b",
            "\\b(?i:table|oscil|oscili|oscir|out|outs|outq|in|ins|line|linen|expon|expseg|linseg)\\b",
            "\\b(?i:adsr|madsr|filtre|butlp|buthp|butbp|reverb|delay|delayr|delayw|schedule|event)\\b",
            "\\b(?i:turnoff|turnon|tigoto|if|then|elseif|else|endif|while|do|od|until|goto|igoto)\\b",
            "\\b(?i:kgoto|loop|printf|print|printk|printn|chnget|chnset|seed|random|rand)\\b"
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

    /// The decoded CSound definition. Decoding happens once, lazily.
    public static let csoundDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: csoundSource)
        } catch {
            preconditionFailure("Embedded CSound lexer definition is invalid: \(error)")
        }
    }()
}
