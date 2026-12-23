import Foundation

public struct LinterIssue: Equatable {
    public let file: String?
    public let line: Int
    public let column: Int?
    public let message: String

    public init(file: String?, line: Int, column: Int?, message: String) {
        self.file = file
        self.line = line
        self.column = column
        self.message = message
    }
}

public enum LinterOutputParser {

    public static let maxIssues = 500

    public static func parse(_ output: String) -> [LinterIssue] {
        var issues: [LinterIssue] = []
        issues.reserveCapacity(min(64, maxIssues))

        let lines = output.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for rawLine in lines {
            if issues.count >= maxIssues {
                break
            }
            if rawLine.isEmpty {
                continue
            }
            guard let issue = parseLine(String(rawLine)) else { continue }
            issues.append(issue)
        }

        return issues
    }

    private static func parseLine(_ line: String) -> LinterIssue? {
        // Find a ": " separator such that the prefix ends with the last
        // colon-digit groups (line or line:column). Try separators from right
        // to left so message text containing ": " is handled safely.
        var searchEnd = line.endIndex
        while let separator = line.range(of: ": ",
                                         options: .backwards,
                                         range: line.startIndex..<searchEnd) {
            let message = String(line[separator.upperBound...])
            if !message.isEmpty {
                let beforeMessage = String(line[..<separator.lowerBound])
                if let issue = parsePrefix(beforeMessage, message: message) {
                    return issue
                }
            }
            if separator.lowerBound == line.startIndex {
                break
            }
            searchEnd = separator.lowerBound
        }
        return nil
    }

    private static func parsePrefix(_ prefix: String, message: String) -> LinterIssue? {
        guard let lastColon = prefix.lastIndex(of: ":") else {
            guard isDigits(prefix), let lineNumber = Int(prefix) else { return nil }
            return LinterIssue(file: nil, line: lineNumber, column: nil, message: message)
        }

        let lastPart = String(prefix[prefix.index(after: lastColon)...])
        guard isDigits(lastPart) else { return nil }

        let beforeLast = String(prefix[..<lastColon])
        if let issue = parseTwoGroupPrefix(beforeLast: beforeLast, columnPart: lastPart, message: message) {
            return issue
        }
        return parseOneGroupPrefix(beforeLast: beforeLast, linePart: lastPart, message: message)
    }

    private static func parseTwoGroupPrefix(beforeLast: String,
                                            columnPart: String,
                                            message: String) -> LinterIssue? {
        guard let secondLastColon = beforeLast.lastIndex(of: ":") else {
            guard isDigits(beforeLast) else { return nil }
            guard let lineNumber = Int(beforeLast), let column = Int(columnPart) else { return nil }
            return LinterIssue(file: nil, line: lineNumber, column: column, message: message)
        }

        let secondLastPart = String(beforeLast[beforeLast.index(after: secondLastColon)...])
        guard isDigits(secondLastPart) else { return nil }
        let filePart = String(beforeLast[..<secondLastColon])
        guard let lineNumber = Int(secondLastPart), let column = Int(columnPart) else { return nil }
        let file: String? = filePart.isEmpty ? nil : filePart
        return LinterIssue(file: file, line: lineNumber, column: column, message: message)
    }

    private static func parseOneGroupPrefix(beforeLast: String,
                                            linePart: String,
                                            message: String) -> LinterIssue? {
        if beforeLast.isEmpty {
            guard let lineNumber = Int(linePart) else { return nil }
            return LinterIssue(file: nil, line: lineNumber, column: nil, message: message)
        }
        if isDigits(beforeLast) {
            // Ambiguous with no-file line:col form; two-group parse handled above.
            return nil
        }
        guard let lineNumber = Int(linePart) else { return nil }
        return LinterIssue(file: beforeLast, line: lineNumber, column: nil, message: message)
    }

    private static func isDigits(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }
}
