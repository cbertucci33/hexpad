import Foundation

extension LexerDefinition {

    /// The Microsoft Transact-SQL (T-SQL) grammar.
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    public static let mssqlSource = #"""
    {
      "language": "Microsoft Transact-SQL",
      "rules": [
        {
          "name": "keyword",
          "patterns": [
            "(?i)\\b(SELECT|FROM|WHERE|INSERT|UPDATE|DELETE|CREATE|ALTER)\\b",
            "(?i)\\b(DROP|TABLE|VIEW|INDEX|PROCEDURE|FUNCTION|BEGIN|END)\\b",
            "(?i)\\b(IF|ELSE|WHILE|RETURN|DECLARE|SET|EXEC|EXECUTE)\\b",
            "(?i)\\b(JOIN|INNER|LEFT|RIGHT|FULL|OUTER|ON|GROUP)\\b",
            "(?i)\\b(BY|ORDER|HAVING|UNION|ALL|DISTINCT|TOP|AS)\\b",
            "(?i)\\b(INTO|VALUES|PRIMARY|KEY|FOREIGN|REFERENCES|CONSTRAINT|NOT)\\b",
            "(?i)\\b(NULL|AND|OR|CASE|WHEN|THEN|GO|OUTPUT)\\b",
            "(?i)\\b(MERGE|TRIGGER|DATABASE|SCHEMA|ROLE|GRANT|REVOKE|DENY)\\b"
          ]
        },
        {
          "name": "string",
          "patterns": [
            "'(?:[^']|'')*'|\"(?:[^\"]|\"\")*\""
          ]
        },
        {
          "name": "comment",
          "patterns": [
            "(?m)--[^\\n]*|(?ms)/\\*[\\s\\S]*?\\*/"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "\\b\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b"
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
        "linePrefix": "--",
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

    /// The decoded Microsoft Transact-SQL definition. Decoding happens once, lazily.
    public static let mssqlDefinition: LexerDefinition = {
        do {
            return try LexerDefinition(json: mssqlSource)
        } catch {
            preconditionFailure("Embedded Microsoft Transact-SQL lexer definition is invalid: \(error)")
        }
    }()
}
