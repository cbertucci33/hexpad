import Foundation

extension LexerDefinition {

    /// The AviSynth grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let avisynthSource = #"""
    {
      "language": "AviSynth",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?i:function|return|global|local|if|else|try|catch|true|false)\\b",
            "\\b(?i:clip|int|float|string|bool|val|last|video|audio|image)\\b",
            "\\b(?i:LoadPlugin|LoadVirtualDubPlugin|LoadCPlugin|DirectShowSource|AviSource|AVISource)\\b",
            "\\b(?i:BlankClip|ColorBars|Trim|Splice|Resize|Crop|Overlay|Subtitle)\\b",
            "\\b(?i:ConvertToRGB|ConvertToYV12|AssumeFPS|ChangeFPS|SelectEvery|Loop|StackHorizontal|StackVertical)\\b"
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
            "(?m)#[^\\n]*"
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
        "linePrefix": "#"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded AviSynth definition. Decoding happens once, lazily.
    public static let avisynthDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: avisynthSource)
        } catch {
            preconditionFailure("Embedded AviSynth lexer definition is invalid: \(error)")
        }
    }()
}
