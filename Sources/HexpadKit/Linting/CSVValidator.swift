import Foundation

/// Structural validation for delimited text tables, built on
/// ``CSVTableModel`` so it sees exactly the rows the CSV viewer would.
public enum CSVValidator {

    /// Validates `source` as a table using `delimiter`.
    ///
    /// Reports an unterminated quoted field as an error at the end of the
    /// source, and every row after the header whose column count differs from
    /// the header's as a warning covering that row's line. Sources rejected
    /// for size produce no diagnostics because nothing was parsed.
    public static func validate(_ source: String, delimiter: Character) -> [Diagnostic] {
        let table = CSVTableModel.parse(source, delimiter: delimiter)
        guard !table.isSourceTooLarge else { return [] }

        var diagnostics: [Diagnostic] = []
        if table.isQuoteUnterminated {
            diagnostics.append(Diagnostic(range: NSRange(location: source.utf16.count, length: 0),
                                          severity: .error,
                                          message: "Unterminated quoted field",
                                          source: "csv"))
        }

        if table.rows.count >= 2 {
            let header = table.rows[0].count
            let lineIndex = LineIndex(source)
            let nsSource = source as NSString
            for rowIndex in 1..<table.rows.count where table.rows[rowIndex].count != header {
                let columnCount = table.rows[rowIndex].count
                let range = lineRange(forLine: table.rowStartLines[rowIndex],
                                      lineIndex: lineIndex,
                                      nsSource: nsSource)
                diagnostics.append(Diagnostic(range: range,
                                              severity: .warning,
                                              message: "Row has \(columnCount) columns; header has \(header)",
                                              source: "csv"))
            }
        }

        return DiagnosticsModel.normalize(diagnostics)
    }

    /// UTF-16 range of a 1-based line's text, excluding its line terminator.
    private static func lineRange(forLine line: Int,
                                  lineIndex: LineIndex,
                                  nsSource: NSString) -> NSRange {
        let start = lineIndex.firstCharIndex(of: line)
        var end = line < lineIndex.count
            ? lineIndex.firstCharIndex(of: line + 1)
            : lineIndex.textLength
        if end > start, nsSource.character(at: end - 1) == 0x0A {
            end -= 1
        }
        if end > start, nsSource.character(at: end - 1) == 0x0D {
            end -= 1
        }
        return NSRange(location: start, length: end - start)
    }
}
