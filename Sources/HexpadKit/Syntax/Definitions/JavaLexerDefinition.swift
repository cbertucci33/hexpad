import Foundation

extension LexerDefinition {

    /// The Java grammar (Java 21).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let javaSource = #"""
    {
      "language": "Java",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(abstract|assert|boolean|break|byte|case|catch|char)\\b",
            "\\b(class|const|continue|default|do|double|else|enum)\\b",
            "\\b(extends|final|finally|float|for|goto|if|implements)\\b",
            "\\b(import|instanceof|int|interface|long|native|new)\\b",
            "\\b(package|private|protected|public|return|short)\\b",
            "\\b(static|strictfp|super|switch|synchronized|this|throw)\\b",
            "\\b(throws|transient|try|var|void|volatile|while|record)\\b",
            "\\b(sealed|permits|non-sealed|yield|true|false|null)\\b"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "(?:\\\"\\\"\\\"[\\s\\S]*?\\\"\\\"\\\"|\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\"|'[^'\\\\]*(?:\\\\.[^'\\\\]*)*')"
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
            "\\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)[lLfFdD]?\\b"
          ]
        },
        {
          "name": "type",
          "patterns": [
            "\\b(String|Object|Integer|Long|Short|Byte|Double|Float|Boolean|Character|Number)\\b",
            "\\b(BigInteger|BigDecimal|List|ArrayList|LinkedList|Map|HashMap|TreeMap|Set|HashSet)\\b",
            "\\b(TreeSet|Collection|Collections|Arrays|Optional|Stream|Function|Consumer)\\b",
            "\\b(Supplier|Predicate|Thread|Runnable|Exception|RuntimeException|Error|System|Math)\\b"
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
        { "rule": "function", "kind": "method" }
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

    /// The decoded Java definition. Decoding happens once, lazily.
    public static let java: LexerDefinition = {
        do {
            return try LexerDefinition(json: javaSource)
        } catch {
            preconditionFailure("Embedded Java lexer definition is invalid: \(error)")
        }
    }()
}
