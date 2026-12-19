import Foundation

extension LexerDefinition {

    /// The D grammar (D language).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let dSource = #"""
    {
      "language": "D",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?:abstract|alias|align|asm|assert|auto|body|bool|break|byte|case|cast|catch|cdouble|cent)\\b",
            "\\b(?:cfloat|char|class|const|continue|creal|dchar|debug|default|delegate|delete|deprecated|do)\\b",
            "\\b(?:double|else|enum|export|extern|false|final|finally|float|for|foreach|foreach_reverse|function)\\b",
            "\\b(?:goto|idouble|if|ifloat|immutable|import|in|inout|int|interface|invariant|ireal|is|lazy)\\b",
            "\\b(?:long|macro|mixin|module|new|nothrow|null|out|override|package|pragma|private|protected|public)\\b",
            "\\b(?:pure|real|ref|return|scope|shared|short|static|struct|super|switch|synchronized|template)\\b",
            "\\b(?:this|throw|true|try|typeid|typeof|ubyte|ucent|uint|ulong|union|unittest|ushort|version)\\b",
            "\\b(?:void|volatile|wchar|while|with|__FILE__|__LINE__|__gshared|__traits|__vector|__parameters)\\b"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "(?:`[^`]*`|r\"[^\"]*\"|\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\"|'[^'\\\\]*(?:\\\\.[^'\\\\]*)*')"
          ]
        },
        {
          "name": "comment",
          "patterns": [
            "(?m)//[^\\n]*|(?ms)/\\*[\\s\\S]*?\\*/|(?ms)/\\+[\\s\\S]*?\\+/"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "\\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|\\d[\\d_]*(?:\\.\\d[\\d_]*)?(?:[eE][+-]?\\d+)?)[uUlLfFi]*\\b"
          ]
        },
        {
          "name": "type",
          "patterns": [
            "\\b(?:string|wstring|dstring|size_t|ptrdiff_t|nothrow|Object|Exception|Error|Throwable)\\b"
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

    /// The decoded D definition. Decoding happens once, lazily.
    public static let dDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: dSource)
        } catch {
            preconditionFailure("Embedded D lexer definition is invalid: \(error)")
        }
    }()
}
