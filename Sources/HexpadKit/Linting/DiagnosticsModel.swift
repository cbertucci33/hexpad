import Foundation

public enum DiagnosticSeverity: String, Equatable {
    case error
    case warning
    case info
}

public struct Diagnostic: Equatable {
    public let range: NSRange
    public let severity: DiagnosticSeverity
    public let message: String
    public let source: String

    public init(range: NSRange, severity: DiagnosticSeverity, message: String, source: String) {
        self.range = range
        self.severity = severity
        self.message = message
        self.source = source
    }
}

public enum DiagnosticsModel {

    public static let maxDiagnostics = 1000

    public static func normalize(_ diagnostics: [Diagnostic]) -> [Diagnostic] {
        var seen: Set<String> = []
        var result: [Diagnostic] = []
        result.reserveCapacity(min(diagnostics.count, maxDiagnostics))

        let valid = diagnostics.filter { diagnostic in
            diagnostic.range.location >= 0 && diagnostic.range.length >= 0
        }
        let sorted = valid.sorted { lhs, rhs in
            if lhs.range.location != rhs.range.location {
                return lhs.range.location < rhs.range.location
            }
            if lhs.range.length != rhs.range.length {
                return lhs.range.length < rhs.range.length
            }
            if lhs.message != rhs.message {
                return lhs.message < rhs.message
            }
            return lhs.source < rhs.source
        }

        for diagnostic in sorted {
            let key = "\(diagnostic.range.location):\(diagnostic.range.length):\(diagnostic.message)"
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(diagnostic)
            if result.count >= maxDiagnostics {
                break
            }
        }

        return result
    }

    public static func diagnosticsForLine(_ line: Int,
                                          in diagnostics: [Diagnostic],
                                          lineIndex: LineIndex) -> [Diagnostic] {
        guard line >= 1, line <= lineIndex.count else { return [] }

        let start = min(lineIndex.firstCharIndex(of: line), lineIndex.textLength)
        let lineEnd: Int
        if line < lineIndex.count {
            lineEnd = min(lineIndex.firstCharIndex(of: line + 1), lineIndex.textLength)
        } else {
            lineEnd = lineIndex.textLength
        }
        let end = max(start, lineEnd)

        return diagnostics.filter { diagnostic in
            let location = diagnostic.range.location
            if location >= start && location < end {
                return true
            }
            // Include a diagnostic at EOF on the final empty line.
            return line == lineIndex.count && start == end && location == end
        }
    }
}
