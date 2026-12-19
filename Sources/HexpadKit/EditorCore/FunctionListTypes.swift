import Foundation

/// One entry in a document outline.
///
/// `range` is the UTF-16 range of the symbol's name (not of the whole
/// declaration), so a caller can select or scroll to the identifier directly.
/// `line` is the 1-based logical line that contains the name, computed with the
/// same line math the gutter uses.
public struct FunctionSymbol: Hashable {

    /// The symbol's display name, with declaration punctuation removed.
    public let name: String

    /// What kind of construct the symbol names.
    public let kind: SymbolKind

    /// 1-based logical line containing the symbol.
    public let line: Int

    /// UTF-16 range of the symbol's name in the document.
    public let range: NSRange

    /// Nested outline entries owned by this symbol, in document order.
    ///
    /// A type owns the methods, properties and nested types inside its brace
    /// body; a Markdown heading owns the deeper headings below it. Symbols
    /// without a structure around them have no children.
    public let children: [FunctionSymbol]

    /// Alias for `line`, matching the "line number" wording used by editors.
    public var lineNumber: Int { line }

    /// Alias for `range`, making the UTF-16 unit explicit at call sites.
    public var utf16Range: NSRange { range }

    public init(name: String,
                kind: SymbolKind,
                line: Int,
                range: NSRange,
                children: [FunctionSymbol] = []) {
        self.name = name
        self.kind = kind
        self.line = line
        self.range = range
        self.children = children
    }
}

/// A pure, Kit-side outline of the symbols in one document.
///
/// The model does not parse a language independently. Instead it runs the
/// regexes a `LexerDefinition` already declares and interprets the rules the
/// definition lists in its `symbols` metadata. That keeps the outline and the
/// highlighting notion of a function, heading, selector, or tag in lockstep.
///
/// False positives are handled pragmatically:
///
/// - Matches whose names fall inside a comment or string span are skipped.
/// - Matches whose names are covered by the language's keyword, type, or number
///   rules are skipped (`if (` is not a function).
/// - Duplicate symbols on one line are collapsed; callable kinds are limited to
///   one entry per line so a declaration's body on the same line cannot add
///   extra entries.
///
/// The result is sorted by document position. ``symbols`` keeps that flat
/// order for list-style callers; ``roots`` nests the same entries for outline
/// UIs (a type owns the methods inside its brace body, a Markdown heading owns
/// the deeper headings below it). The model has no `NSTextView` dependency; the
/// app can build it from text and hand its entries to a panel.
