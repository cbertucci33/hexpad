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
            "(?<![\\w!?*+\\-=<>/])(?:define|define-syntax|syntax-rules)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:lambda|let|let\\*|letrec|letrec\\*)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:let-values|let\\*-values|if|cond)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:case|else|and|or|not|begin|do)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:delay|force|quote|quasiquote|unquote)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:unquote-splicing|set!|set-car!)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:set-cdr!|define-record-type|import)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:export|library|module|when|unless)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:guard|parameterize|map|for-each|apply)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:call/cc|call-with-current-continuation)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:values|call-with-values|eval|read|write|display|newline)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:cons|car|cdr|list|append|null\\?)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:pair\\?|eq\\?|eqv\\?|equal\\?)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:number\\?|string\\?|symbol\\?)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:boolean\\?|procedure\\?|vector\\?|#t|#f)(?![\\w!?*+\\-=<>/])"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "(?<![\\w!?*+\\-=<>/])(?:[+-]?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)(?![\\w!?*+\\-=<>/])",
            "(?<![\\w!?*+\\-=<>/])(?:#x[0-9a-fA-F]+|#b[01]+|#o[0-7]+)(?![\\w!?*+\\-=<>/])"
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
