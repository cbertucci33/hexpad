import Foundation

extension LexerDefinition {

    /// The Kotlin grammar (Kotlin 2.x).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let kotlinSource = #"""
    {
      "language": "Kotlin",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(abstract|actual|annotation|as|break|by|catch|class|companion)\\b",
            "\\b(const|constructor|continue|crossinline|data|delegate|do)\\b",
            "\\b(dynamic|else|enum|expect|external|false|field|final|finally)\\b",
            "\\b(for|fun|get|if|import|in|infix|init|inline|inner|interface)\\b",
            "\\b(internal|is|lateinit|noinline|null|object|open|operator|out)\\b",
            "\\b(override|package|param|private|property|protected|public)\\b",
            "\\b(reified|return|sealed|set|super|suspend|tailrec|this|throw)\\b",
            "\\b(true|try|typealias|typeof|val|var|vararg|when|where|while)\\b"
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
            "\\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)[fFlLuU]*\\b"
          ]
        },
        {
          "name": "type",
          "patterns": [
            "\\b(Any|Boolean|Byte|Char|Double|Float|Int|Long|Short|String|Unit)\\b",
            "\\b(Nothing|Array|List|MutableList|Set|MutableSet|Map|MutableMap)\\b",
            "\\b(Pair|Triple|Sequence|Collection|Iterable|IntArray|LongArray)\\b",
            "\\b(DoubleArray|BooleanArray|Result|Lazy|Regex|Exception|Throwable)\\b"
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

    /// The decoded Kotlin definition. Decoding happens once, lazily.
    public static let kotlin: LexerDefinition = {
        do {
            return try LexerDefinition(json: kotlinSource)
        } catch {
            preconditionFailure("Embedded Kotlin lexer definition is invalid: \(error)")
        }
    }()
}
