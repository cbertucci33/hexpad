import Foundation

extension LexerDefinition {

    /// The ASN.1 grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let asn1Source = #"""
    {
      "language": "ASN.1",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "\\b(?:SEQUENCE|SET|CHOICE|INTEGER|BOOLEAN|OCTET|STRING|BIT|NULL|ENUMERATED)\\b",
            "\\b(?:OBJECT|IDENTIFIER|REAL|CHARACTER|UTF8String|IA5String|PrintableString)\\b",
            "\\b(?:VisibleString|BMPString|UniversalString|DEFINITIONS|BEGIN|END|IMPORTS)\\b",
            "\\b(?:EXPORTS|FROM|OPTIONAL|DEFAULT|COMPONENTS|OF|CLASS|ANY|IMPLICIT|EXPLICIT)\\b",
            "\\b(?:TAGS|MODULE|CONTAINING|EXTENSIBILITY|SYNTAX)\\b"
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
            "(?m)--[^\\n]*"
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
        "linePrefix": "--"
      },
      "brackets": [
        { "open": "{", "close": "}" },
        { "open": "(", "close": ")" },
        { "open": "[", "close": "]" }
      ]
    }
    """#

    /// The decoded ASN.1 definition. Decoding happens once, lazily.
    public static let asn1Definition: LexerDefinition = {
        do {
            return try LexerDefinition(json: asn1Source)
        } catch {
            preconditionFailure("Embedded ASN.1 lexer definition is invalid: \(error)")
        }
    }()
}
