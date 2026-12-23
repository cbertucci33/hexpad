import Foundation

public enum TOMLValidator {

    public static let maxSourceBytes = 2_000_000

    public static func validate(_ source: String) -> [Diagnostic] {
        if source.utf8.count > maxSourceBytes {
            return []
        }

        let lineIndex = LineIndex(source)
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        var diagnostics: [Diagnostic] = []

        for (offset, lineSubstring) in lines.enumerated() {
            let lineNumber = offset + 1
            let line = String(lineSubstring)
            let content = line.last == "\r" ? String(line.dropLast()) : line
            let trimmed = content.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            let range = lineRange(lineNumber: lineNumber, lineIndex: lineIndex)

            if trimmed.hasPrefix("[") {
                validateTableHeader(trimmed, range: range, diagnostics: &diagnostics)
            } else {
                validateKeyValue(trimmed, range: range, diagnostics: &diagnostics)
            }

            validateString(content, range: range, diagnostics: &diagnostics)
            validateBrackets(content, range: range, diagnostics: &diagnostics)
        }

        return DiagnosticsModel.normalize(diagnostics)
    }

    private static func lineRange(lineNumber: Int, lineIndex: LineIndex) -> NSRange {
        let start = lineIndex.firstCharIndex(of: lineNumber)
        let end: Int
        if lineNumber < lineIndex.count {
            end = max(start, lineIndex.firstCharIndex(of: lineNumber + 1) - 1)
        } else {
            end = lineIndex.textLength
        }
        return NSRange(location: start, length: max(0, end - start))
    }

    private static func validateTableHeader(_ trimmed: String,
                                            range: NSRange,
                                            diagnostics: inout [Diagnostic]) {
        let withoutComment = strippingTrailingComment(trimmed)
            .trimmingCharacters(in: .whitespaces)
        if !withoutComment.hasSuffix("]") {
            diagnostics.append(Diagnostic(range: range,
                                          severity: .warning,
                                          message: "Invalid table header",
                                          source: "toml"))
        }
    }

    private static func validateKeyValue(_ trimmed: String,
                                         range: NSRange,
                                         diagnostics: inout [Diagnostic]) {
        guard let equalsIndex = trimmed.firstIndex(of: "=") else {
            diagnostics.append(Diagnostic(range: range,
                                          severity: .warning,
                                          message: "Expected '=' in key/value line",
                                          source: "toml"))
            return
        }

        let key = trimmed[..<equalsIndex].trimmingCharacters(in: .whitespaces)
        if key.isEmpty {
            diagnostics.append(Diagnostic(range: range,
                                          severity: .warning,
                                          message: "Missing key",
                                          source: "toml"))
        }
    }

    private static func validateString(_ line: String,
                                       range: NSRange,
                                       diagnostics: inout [Diagnostic]) {
        if hasUnterminatedString(line) {
            diagnostics.append(Diagnostic(range: range,
                                          severity: .warning,
                                          message: "Unterminated string",
                                          source: "toml"))
        }
    }

    private static func hasUnterminatedString(_ line: String) -> Bool {
        var count = 0
        var escaped = false
        for character in line {
            if escaped {
                escaped = false
                continue
            }
            if character == "\\" {
                escaped = true
                continue
            }
            if character == "\"" {
                count += 1
            }
        }
        return count % 2 != 0
    }

    private static func validateBrackets(_ line: String,
                                         range: NSRange,
                                         diagnostics: inout [Diagnostic]) {
        var squareOpen = 0
        var squareClose = 0
        var curlyOpen = 0
        var curlyClose = 0

        for character in line {
            switch character {
            case "[":
                squareOpen += 1
            case "]":
                squareClose += 1
            case "{":
                curlyOpen += 1
            case "}":
                curlyClose += 1
            default:
                continue
            }
        }

        if squareOpen != squareClose || curlyOpen != curlyClose {
            diagnostics.append(Diagnostic(range: range,
                                          severity: .warning,
                                          message: "Unbalanced brackets",
                                          source: "toml"))
        }
    }

    private static func strippingTrailingComment(_ line: String) -> String {
        var inString = false
        var escaped = false
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if escaped {
                escaped = false
                index = line.index(after: index)
                continue
            }
            if character == "\\", inString {
                escaped = true
                index = line.index(after: index)
                continue
            }
            if character == "\"" {
                inString.toggle()
                index = line.index(after: index)
                continue
            }
            if character == "#", !inString {
                return String(line[..<index])
            }
            index = line.index(after: index)
        }
        return line
    }
}
