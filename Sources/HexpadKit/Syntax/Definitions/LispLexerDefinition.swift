import Foundation

extension LexerDefinition {

    /// The Lisp grammar (Common Lisp).
    ///
    /// The embedded JSON keeps the same format as the migrated definitions:
    /// `Package.swift` declares no `resources:` for `HexpadKit`, so the grammar
    /// ships as a string rather than a loose `.json` file.
    ///
    /// Lisp line comments start with `;`. Block comments (`#| ... |#`) are not
    /// modeled.
    public static let lispSource = #"""
    {
      "language": "Lisp",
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
            "(?<![\\w-])(?:defun|defvar|defparameter|defconstant|defmacro|defgeneric)(?![\\w-])",
            "(?<![\\w-])(?:defmethod|defclass|defstruct|defpackage|in-package|let|let\\*)(?![\\w-])",
            "(?<![\\w-])(?:flet|labels|lambda|if|when|unless|cond|case|ecase|typecase)(?![\\w-])",
            "(?<![\\w-])(?:progn|prog1|prog2|block|return-from|loop|dolist|dotimes|do)(?![\\w-])",
            "(?<![\\w-])(?:do\\*|setq|setf|quote|function|funcall|apply|mapcar|mapc)(?![\\w-])",
            "(?<![\\w-])(?:reduce|cons|car|cdr|list|append|format|print|princ|error|and|or)(?![\\w-])",
            "(?<![\\w-])(?:not|null|eq|eql|equal|equalp|declare|the|check-type|eval-when)(?![\\w-])",
            "(?<![\\w-])(?:multiple-value-bind|values|handler-case|unwind-protect|t|nil)(?![\\w-])"
          ]
        },
        {
          "name": "number",
          "patterns": [
            "(?<![\\w-])(?:[+-]?\\d+/\\d+|[+-]?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)(?![\\w-])"
          ]
        },
        {
          "name": "function",
          "patterns": [
            "(?<=\\(defun )[A-Za-z_+\\-*/<>=!?][A-Za-z0-9_+\\-*/<>=!?]*",
            "(?<=\\(defmacro )[A-Za-z_+\\-*/<>=!?][A-Za-z0-9_+\\-*/<>=!?]*",
            "(?<=\\(defmethod )[A-Za-z_+\\-*/<>=!?][A-Za-z0-9_+\\-*/<>=!?]*"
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

    /// The decoded Lisp definition. Decoding happens once, lazily.
    public static let lisp: LexerDefinition = {
        do {
            return try LexerDefinition(json: lispSource)
        } catch {
            preconditionFailure("Embedded Lisp lexer definition is invalid: \(error)")
        }
    }()
}
