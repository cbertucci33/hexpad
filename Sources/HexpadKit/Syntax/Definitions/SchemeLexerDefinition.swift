import Foundation

extension LexerDefinition {

    /// The Scheme grammar (R5RS/R6RS/R7RS common forms).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// Scheme line comments start with `;`. Block comments (`#| ... |#`) are not
    /// modeled.
    public static let schemeSource = #"""
    {
      "language": "Scheme",
      "rules": [
        {
          "name": "comment",
          "patterns": [
            "(?m);[^\\n]*"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "\"(?:[^\"\\\\]|\\\\.)*\""
          ]
        },
        {
          "name": "keyword",
          "patterns": [
            "(?<![\\w!?*+\\-=<>/])(?:define|define-syntax|syntax-rules|lambda|let|let\\*|letrec|letrec\\*|let-values|let\\*-values|if|cond|case|else|and|or|not|begin|do|delay|force|quote|quasiquote|unquote|unquote-splicing|set!|set-car!|set-cdr!|define-record-type|import|export|library|module|when|unless|guard|parameterize|map|for-each|apply|call/cc|call-with-current-continuation|values|call-with-values|eval|read|write|display|newline|cons|car|cdr|list|append|null\\?|pair\\?|eq\\?|eqv\\?|equal\\?|number\\?|string\\?|symbol\\?|boolean\\?|procedure\\?|vector\\?|#t|#f)(?![\\w!?*+\\-=<>/])"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "(?<![\\w!?*+\\-=<>/])(?:[+-]?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?|#x[0-9a-fA-F]+|#b[01]+|#o[0-7]+)(?![\\w!?*+\\-=<>/])"
          ]
        },
        {
          "name": "function",
          "patterns": [
            "(?<=\\(define \\()[A-Za-z_+\\-*/<>=!?][A-Za-z0-9_+\\-*/<>=!?]*",
            "(?<=\\(define )[A-Za-z_+\\-*/<>=!?][A-Za-z0-9_+\\-*/<>=!?]*"
          ]
        }
      ],
      "symbols": [
        { "rule": "function", "kind": "function" }
      ],
      "comments": {
        "linePrefix": ";"
      },
      "brackets": [
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded Scheme definition. Decoding happens once, lazily.
    public static let scheme: LexerDefinition = {
        do {
            return try LexerDefinition(json: schemeSource)
        } catch {
            preconditionFailure("Embedded Scheme lexer definition is invalid: \(error)")
        }
    }()
}
