import Foundation

/// JSON formatting, minification, and validation helpers used by the Tools menu.
///
/// All operations parse with `JSONSerialization` and allow bare JSON fragments
/// (scalars such as strings, numbers, booleans, and null), matching the JSON
/// specification. Formatting canonically sorts object keys.
public enum JSONTools {

    /// A JSON parse failure with an optional source position.
    public struct JSONValidationError: Error, Equatable {
        public let message: String
        public let line: Int?
        public let column: Int?

        public init(message: String, line: Int?, column: Int?) {
            self.message = message
            self.line = line
            self.column = column
        }
    }

    /// Returns `nil` when `text` is valid JSON, or a parse error otherwise.
    public static func validate(_ text: String) -> JSONValidationError? {
        do {
            _ = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
            return nil
        } catch {
            return validationError(from: error)
        }
    }

    /// Returns a pretty-printed, key-sorted JSON string, or `nil` when invalid.
    public static func format(_ text: String) -> String? {
        render(text, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Returns a minified JSON string, or `nil` when invalid.
    public static func minify(_ text: String) -> String? {
        render(text, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func render(_ text: String, options: JSONSerialization.WritingOptions) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8),
                                                             options: [.fragmentsAllowed]) else {
            return nil
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: options) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func validationError(from error: Error) -> JSONValidationError {
        let nsError = error as NSError
        let raw = (nsError.userInfo["NSDebugDescription"] as? String) ?? error.localizedDescription
        let position = parsePosition(from: raw)
        let message = raw.replacingOccurrences(of: #" around line \d+, column \d+\.$"#,
                                               with: "",
                                               options: .regularExpression)
        return JSONValidationError(message: message, line: position.line, column: position.column)
    }

    /// Extracts `line N, column M` from a Foundation JSON parse error message.
    private static func parsePosition(from message: String) -> (line: Int?, column: Int?) {
        let pattern = #"line (\d+), column (\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (nil, nil)
        }
        let range = NSRange(message.startIndex..<message.endIndex, in: message)
        guard let match = regex.firstMatch(in: message, range: range),
              match.numberOfRanges == 3,
              let lineRange = Range(match.range(at: 1), in: message),
              let columnRange = Range(match.range(at: 2), in: message),
              let line = Int(message[lineRange]),
              let column = Int(message[columnRange]) else {
            return (nil, nil)
        }
        return (line, column)
    }
}
