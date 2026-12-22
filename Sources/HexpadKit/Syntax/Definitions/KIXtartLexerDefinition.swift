import Foundation

extension LexerDefinition {

    /// The KIXtart grammar (KiXtart script `.kix` files).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let kixtartSource = #"""
    {
      "language": "KIXtart",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(?:if|else|endif|select|case|endselect|while|loop|until|for|to|step|next|each|in|do)\\b",
            "(?i)\\b(?:function|endfunction|return|exit|break|continue|goto|gosub)\\b",
            "(?i)\\b(?:dim|global|local|redim|preserve)\\b",
            "(?i)\\b(?:shell|run|sleep|display|messagebox|sets|get|read|write|open|close)\\b",
            "(?i)\\b(?:del|cd|md|rd|copy|move|dir|exist|ingroup|enum)\\b",
            "(?i)\\b(?:and|or|not|true|false)\\b"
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

    /// The decoded KIXtart definition. Decoding happens once, lazily.
    public static let kixtartDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: kixtartSource)
        } catch {
            preconditionFailure("Embedded KIXtart lexer definition is invalid: \(error)")
        }
    }()
}
