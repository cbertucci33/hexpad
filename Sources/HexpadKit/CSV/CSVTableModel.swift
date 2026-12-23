/// The parsed contents of a delimited text table, after the configured caps
/// have been applied.
///
/// `rows` holds cell values with surrounding quotes removed. Embedded newlines
/// inside quoted cells are preserved. `rowStartLines` maps each stored row to
/// the 1-based source line where the record begins, so a quoted cell containing
/// newlines still points back at the record's first line.
public struct CSVTableResult: Equatable {
    /// Stored cell values, with surrounding quotes removed.
    public let rows: [[String]]
    /// 1-based source line where each stored row begins.
    public let rowStartLines: [Int]
    /// Maximum number of columns across the stored rows.
    public let columnCount: Int
    /// A row was dropped because `CSVTableModel.maxRows` was reached.
    public let isRowTruncated: Bool
    /// A field was dropped because `CSVTableModel.maxColumns` was reached.
    public let isColumnTruncated: Bool
    /// A cell was truncated because `CSVTableModel.maxCellBytes` was reached.
    public let isCellTruncated: Bool
    /// The source was rejected because `CSVTableModel.maxSourceBytes` was exceeded.
    public let isSourceTooLarge: Bool
    /// A quoted field reached the end of the source without a closing quote.
    public let isQuoteUnterminated: Bool
}

/// RFC 4180-style parsing for comma- and tab-delimited tables.
///
/// Parsing is bounded: oversized sources are rejected outright, and rows,
/// columns and cell bytes are capped independently with a flag for each cap.
public enum CSVTableModel {
    /// Largest source accepted by `parse(_:delimiter:)`, measured in UTF-8 bytes.
    public static let maxSourceBytes = 2_000_000
    /// Maximum number of rows stored in a result.
    public static let maxRows = 5000
    /// Maximum number of columns stored per row.
    public static let maxColumns = 100
    /// Maximum UTF-8 bytes stored for a single cell.
    public static let maxCellBytes = 65536

    /// Parses `source` into rows of cells using `delimiter`.
    ///
    /// A field beginning with a double quote is quoted; a doubled quote inside
    /// it is a literal quote, and delimiters or newlines inside it are part of
    /// the value. Outside quotes, LF ends a record and a CR immediately before
    /// that LF is discarded.
    public static func parse(_ source: String, delimiter: Character) -> CSVTableResult {
        guard source.utf8.count <= maxSourceBytes else {
            return CSVTableResult(rows: [], rowStartLines: [], columnCount: 0,
                                  isRowTruncated: false, isColumnTruncated: false,
                                  isCellTruncated: false, isSourceTooLarge: true,
                                  isQuoteUnterminated: false)
        }
        var parser = TableParser(source: source, delimiter: delimiter)
        return parser.run()
    }
}

/// Mutable state for one bounded CSV parse.
private struct TableParser {
    private let characters: [Character]
    private let delimiter: Character
    private var index = 0
    private var line = 1
    private var rows: [[String]] = []
    private var rowStartLines: [Int] = []
    private var columnCount = 0
    private var isRowTruncated = false
    private var isColumnTruncated = false
    private var isCellTruncated = false
    private var isQuoteUnterminated = false

    init(source: String, delimiter: Character) {
        self.characters = Array(source)
        self.delimiter = delimiter
    }

    mutating func run() -> CSVTableResult {
        while index < characters.count {
            if rows.count >= CSVTableModel.maxRows {
                isRowTruncated = true
                break
            }
            parseRecord()
        }
        return CSVTableResult(rows: rows, rowStartLines: rowStartLines,
                              columnCount: columnCount, isRowTruncated: isRowTruncated,
                              isColumnTruncated: isColumnTruncated,
                              isCellTruncated: isCellTruncated, isSourceTooLarge: false,
                              isQuoteUnterminated: isQuoteUnterminated)
    }

    /// Consumes one record, including its terminator when present.
    private mutating func parseRecord() {
        let startLine = line
        if characters[index] == "\n" || characters[index] == "\r\n" {
            index += 1
            line += 1
            appendRow([], startLine: startLine)
            return
        }
        var fields: [String] = []
        var field = FieldBuffer()
        var fieldIndex = 0
        var isAtFieldStart = true
        var isQuoted = false

        while index < characters.count {
            let character = characters[index]
            if isQuoted {
                consumeQuotedCharacter(&field, isQuoted: &isQuoted)
            } else if character == delimiter {
                finishField(&field, into: &fields, at: fieldIndex)
                fieldIndex += 1
                isAtFieldStart = true
                index += 1
            } else if character == "\n" || character == "\r\n" {
                endRecord(&field, fields: &fields, fieldIndex: fieldIndex,
                          startLine: startLine)
                index += 1
                line += 1
                return
            } else {
                consumeUnquotedCharacter(character, &field,
                                         isAtFieldStart: &isAtFieldStart,
                                         isQuoted: &isQuoted)
            }
        }
        if isQuoted {
            isQuoteUnterminated = true
        }
        endRecord(&field, fields: &fields, fieldIndex: fieldIndex, startLine: startLine)
    }

    /// Handles one character while inside a quoted field.
    private mutating func consumeQuotedCharacter(_ field: inout FieldBuffer,
                                                 isQuoted: inout Bool) {
        let character = characters[index]
        if character == "\"" {
            if peekNext() == "\"" {
                field.append("\"")
                index += 2
            } else {
                isQuoted = false
                index += 1
            }
            return
        }
        field.append(character)
        if character == "\n" || character == "\r\n" {
            line += 1
        }
        index += 1
    }

    /// Handles one character while outside a quoted field.
    private mutating func consumeUnquotedCharacter(_ character: Character,
                                                   _ field: inout FieldBuffer,
                                                   isAtFieldStart: inout Bool,
                                                   isQuoted: inout Bool) {
        if isAtFieldStart && character == "\"" {
            isQuoted = true
        } else {
            field.append(character)
        }
        isAtFieldStart = false
        index += 1
    }

    /// Stores the final field of a record, then records the row.
    private mutating func endRecord(_ field: inout FieldBuffer,
                                    fields: inout [String],
                                    fieldIndex: Int,
                                    startLine: Int) {
        finishField(&field, into: &fields, at: fieldIndex)
        appendRow(fields, startLine: startLine)
    }

    private mutating func appendRow(_ fields: [String], startLine: Int) {
        rows.append(fields)
        rowStartLines.append(startLine)
        columnCount = max(columnCount, fields.count)
    }

    /// Stores a field unless the column cap has been reached.
    private mutating func finishField(_ field: inout FieldBuffer,
                                      into fields: inout [String],
                                      at fieldIndex: Int) {
        if field.didOverflow {
            isCellTruncated = true
        }
        if fieldIndex < CSVTableModel.maxColumns {
            fields.append(field.value)
        } else {
            isColumnTruncated = true
        }
        field = FieldBuffer()
    }

    private func peekNext() -> Character? {
        let nextIndex = index + 1
        guard nextIndex < characters.count else {
            return nil
        }
        return characters[nextIndex]
    }
}

/// Accumulates one cell's value while enforcing the per-cell byte cap.
private struct FieldBuffer {
    private(set) var value = ""
    private(set) var didOverflow = false
    private var byteCount = 0

    mutating func append(_ character: Character) {
        let size = character.utf8.count
        guard byteCount + size <= CSVTableModel.maxCellBytes else {
            didOverflow = true
            return
        }
        value.append(character)
        byteCount += size
    }
}
