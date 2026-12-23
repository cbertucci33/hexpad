import Foundation

/// The JSON value kind of a node in a parsed tree.
public enum JSONNodeKind: String {
    case object, array, string, number, bool, null
}

/// One value in a parsed JSON tree: UTF-16 `range`, raw scalar `text`, and a decoded `label`.
public struct JSONTreeNode: Equatable {
    public let kind: JSONNodeKind
    public let label: String
    public let text: String
    public let range: NSRange
    public let children: [JSONTreeNode]

    public init(kind: JSONNodeKind, label: String, text: String,
                range: NSRange, children: [JSONTreeNode]) {
        self.kind = kind
        self.label = label
        self.text = text
        self.range = range
        self.children = children
    }
}

/// Outcome of parsing a JSON source into a tree.
public enum JSONTreeStatus: Equatable {
    case valid
    case invalid(message: String, line: Int?, column: Int?)
    case tooLarge
}

/// The tree (when one could be built), its status, and the bounded counts.
public struct JSONTreeResult: Equatable {
    public let root: JSONTreeNode?
    public let status: JSONTreeStatus
    public let nodeCount: Int
    public let isTruncated: Bool

    public init(root: JSONTreeNode?, status: JSONTreeStatus, nodeCount: Int, isTruncated: Bool) {
        self.root = root
        self.status = status
        self.nodeCount = nodeCount
        self.isTruncated = isTruncated
    }
}

/// Strict, bounded RFC 8259 JSON parsing into an inspectable tree.
public enum JSONTreeModel {
    public static let maxSourceBytes = 2_000_000
    public static let maxDepth = 256
    public static let maxNodes = 200_000

    /// Parses `source` into a tree, reporting the first syntax error location.
    public static func parse(_ source: String) -> JSONTreeResult {
        guard source.utf8.count <= maxSourceBytes else {
            return JSONTreeResult(root: nil, status: .tooLarge, nodeCount: 0, isTruncated: false)
        }
        var parser = JSONTreeParser(source: source)
        return parser.run()
    }
}

/// Iterative scanner that builds a `JSONTreeNode` tree without recursion.
private struct JSONTreeParser {
    private struct Frame {
        let kind: JSONNodeKind, label: String, start: Int, isBuilding: Bool
        var children: [JSONTreeNode] = [], itemIndex = 0
    }

    private enum Expectation {
        case value(String), firstItemOrClose, keyOrClose, key, commaOrClose, done
    }

    private struct ParseError: Error {
        let message: String, offset: Int
    }

    private let units: [UInt16]
    private var index = 0, stack: [Frame] = [], root: JSONTreeNode?, nodeCount = 0, isTruncated = false

    init(source: String) { self.units = Array(source.utf16) }

    mutating func run() -> JSONTreeResult {
        do {
            try scan()
        } catch let error as ParseError {
            let location = lineAndColumn(at: error.offset)
            return JSONTreeResult(root: nil, status: .invalid(message: error.message,
                                  line: location.line, column: location.column),
                                  nodeCount: 0, isTruncated: false)
        } catch {
            return JSONTreeResult(root: nil, status: .invalid(message: "Invalid JSON", line: nil, column: nil),
                                  nodeCount: 0, isTruncated: false)
        }
        return JSONTreeResult(root: root, status: .valid, nodeCount: nodeCount, isTruncated: isTruncated)
    }

    private mutating func scan() throws {
        var expectation = Expectation.value("root")
        while true {
            switch expectation {
            case .value(let label): expectation = try scanValue(label: label)
            case .firstItemOrClose: expectation = try scanFirstItemOrClose()
            case .keyOrClose: expectation = try scanKey(allowClose: true)
            case .key: expectation = try scanKey(allowClose: false)
            case .commaOrClose: expectation = try scanCommaOrClose()
            case .done:
                skipWhitespace()
                guard index == units.count else { throw error("Unexpected trailing content", at: index) }
                return
            }
        }
    }
    private mutating func scanValue(label: String) throws -> Expectation {
        skipWhitespace()
        guard index < units.count else { throw error("Unexpected end of input", at: index) }
        let start = index
        let unit = units[index]
        let canBuild = stack.count < JSONTreeModel.maxDepth && nodeCount < JSONTreeModel.maxNodes
        if unit == 0x7B || unit == 0x5B { // { [
            if canBuild {
                nodeCount += 1
                let kind: JSONNodeKind = unit == 0x7B ? .object : .array
                stack.append(Frame(kind: kind, label: label, start: start, isBuilding: true))
                index += 1
                return kind == .object ? .keyOrClose : .firstItemOrClose
            }
            isTruncated = true
            try skipValue()
        } else if canBuild {
            append(try scanScalar(label: label))
        } else {
            isTruncated = true
            try skipValue()
        }
        return stack.isEmpty ? .done : .commaOrClose
    }
    private mutating func scanFirstItemOrClose() throws -> Expectation {
        skipWhitespace()
        guard index < units.count else { throw error("Unexpected end of input", at: index) }
        if units[index] == 0x5D { // ]
            index += 1
            closeFrame()
            return stack.isEmpty ? .done : .commaOrClose
        }
        return .value(nextArrayLabel())
    }
    private mutating func scanKey(allowClose: Bool) throws -> Expectation {
        skipWhitespace()
        guard index < units.count else { throw error("Unexpected end of input", at: index) }
        if allowClose && units[index] == 0x7D { // }
            index += 1
            closeFrame()
            return stack.isEmpty ? .done : .commaOrClose
        }
        let key = try parseString().decoded
        skipWhitespace()
        guard index < units.count, units[index] == 0x3A else { // :
            throw error("Expected ':' after object key", at: index)
        }
        index += 1
        return .value(key)
    }
    private mutating func scanCommaOrClose() throws -> Expectation {
        skipWhitespace()
        guard index < units.count else { throw error("Unexpected end of input", at: index) }
        guard let frame = stack.last else { return .done }
        if units[index] == 0x2C { // ,
            index += 1
            return frame.kind == .object ? .key : .value(nextArrayLabel())
        }
        let closer: UInt16 = frame.kind == .object ? 0x7D : 0x5D
        guard units[index] == closer else { throw error("Expected ',' or closing bracket", at: index) }
        index += 1
        closeFrame()
        return stack.isEmpty ? .done : .commaOrClose
    }
    private mutating func scanScalar(label: String) throws -> JSONTreeNode {
        let start = index
        guard index < units.count else { throw error("Unexpected end of input", at: index) }
        let kind: JSONNodeKind
        switch units[index] {
        case 0x22: // "
            _ = try parseString()
            kind = .string
        case 0x2D, 0x30...0x39: // - 0-9
            try parseNumber()
            kind = .number
        case 0x74: // t
            try parseLiteral("true")
            kind = .bool
        case 0x66: // f
            try parseLiteral("false")
            kind = .bool
        case 0x6E: // n
            try parseLiteral("null")
            kind = .null
        default:
            throw error("Unexpected token", at: index)
        }
        nodeCount += 1
        return JSONTreeNode(kind: kind, label: label, text: text(in: start..<index),
                            range: NSRange(location: start, length: index - start), children: [])
    }
    private mutating func closeFrame() {
        let frame = stack.removeLast()
        guard frame.isBuilding else { return }
        append(JSONTreeNode(kind: frame.kind, label: frame.label, text: "",
                            range: NSRange(location: frame.start, length: index - frame.start),
                            children: frame.children))
    }
    private mutating func append(_ node: JSONTreeNode) {
        if stack.isEmpty {
            root = node
        } else {
            stack[stack.count - 1].children.append(node)
        }
    }
    private mutating func nextArrayLabel() -> String {
        let label = stack[stack.count - 1].itemIndex
        stack[stack.count - 1].itemIndex += 1
        return String(label)
    }
}
// MARK: - Token scanning
private extension JSONTreeParser {
    mutating func skipWhitespace() {
        while index < units.count {
            switch units[index] {
            case 0x20, 0x09, 0x0A, 0x0D: index += 1 // space tab LF CR
            default: return
            }
        }
    }
    mutating func parseString() throws -> (raw: String, decoded: String) {
        let start = index
        guard index < units.count, units[index] == 0x22 else { // "
            throw error("Expected string", at: index)
        }
        index += 1
        var decodedUnits: [UInt16] = []
        while index < units.count {
            let unit = units[index]
            if unit == 0x22 { // "
                index += 1
                return (text(in: start..<index), String(decoding: decodedUnits, as: UTF16.self))
            }
            if unit == 0x5C { // backslash
                index += 1
                try appendEscape(to: &decodedUnits)
            } else if unit < 0x20 {
                throw error("Unescaped control character in string", at: index)
            } else {
                decodedUnits.append(unit)
                index += 1
            }
        }
        throw error("Unterminated string", at: units.count)
    }
    mutating func appendEscape(to buffer: inout [UInt16]) throws {
        guard index < units.count else { throw error("Unterminated escape sequence", at: index) }
        let unit = units[index]
        index += 1
        switch unit {
        case 0x22, 0x5C, 0x2F: buffer.append(unit) // " \ /
        case 0x62: buffer.append(0x08) // b
        case 0x66: buffer.append(0x0C) // f
        case 0x6E: buffer.append(0x0A) // n
        case 0x72: buffer.append(0x0D) // r
        case 0x74: buffer.append(0x09) // t
        case 0x75: buffer.append(contentsOf: Array(String(try parseUnicodeEscape()).utf16)) // u
        default: throw error("Invalid escape sequence", at: index - 1)
        }
    }
    mutating func parseUnicodeEscape() throws -> Unicode.Scalar {
        let first = try parseHexQuad()
        if first >= 0xD800 && first <= 0xDBFF {
            guard index + 1 < units.count, units[index] == 0x5C, units[index + 1] == 0x75 else {
                throw error("Unpaired high surrogate", at: index)
            }
            index += 2
            let second = try parseHexQuad()
            guard second >= 0xDC00 && second <= 0xDFFF else { throw error("Invalid low surrogate", at: index) }
            let value = 0x10000 + (UInt32(first - 0xD800) << 10) + UInt32(second - 0xDC00)
            guard let scalar = Unicode.Scalar(value) else { throw error("Invalid unicode escape", at: index) }
            return scalar
        }
        if first >= 0xDC00 && first <= 0xDFFF { throw error("Unpaired low surrogate", at: index) }
        guard let scalar = Unicode.Scalar(UInt32(first)) else { throw error("Invalid unicode escape", at: index) }
        return scalar
    }
    mutating func parseHexQuad() throws -> UInt16 {
        var value: UInt16 = 0
        for _ in 0..<4 {
            guard index < units.count else { throw error("Unterminated unicode escape", at: units.count) }
            guard let digit = hexValue(units[index]) else { throw error("Invalid unicode escape", at: index) }
            value = value << 4 | digit
            index += 1
        }
        return value
    }
    mutating func parseNumber() throws {
        let start = index
        if index < units.count && units[index] == 0x2D { index += 1 } // -
        guard index < units.count else { throw error("Invalid number", at: start) }
        if units[index] == 0x30 { // 0
            index += 1
        } else if isDigit(units[index]) {
            skipDigits()
        } else {
            throw error("Invalid number", at: start)
        }
        if index < units.count && units[index] == 0x2E { // .
            index += 1
            guard index < units.count && isDigit(units[index]) else { throw error("Invalid number", at: start) }
            skipDigits()
        }
        if index < units.count && (units[index] == 0x65 || units[index] == 0x45) { // e E
            index += 1
            if index < units.count && (units[index] == 0x2B || units[index] == 0x2D) { index += 1 }
            guard index < units.count && isDigit(units[index]) else { throw error("Invalid number", at: start) }
            skipDigits()
        }
    }
    mutating func skipDigits() {
        while index < units.count && isDigit(units[index]) { index += 1 }
    }
    mutating func parseLiteral(_ literal: String) throws {
        let literalUnits = Array(literal.utf16)
        guard index + literalUnits.count <= units.count else {
            throw error("Unexpected end of input", at: units.count)
        }
        for offset in 0..<literalUnits.count where units[index + offset] != literalUnits[offset] {
            throw error("Invalid literal", at: index)
        }
        index += literalUnits.count
    }
    mutating func parsePrimitiveToken() throws {
        guard index < units.count else { throw error("Unexpected end of input", at: index) }
        switch units[index] {
        case 0x22: _ = try parseString() // "
        case 0x2D, 0x30...0x39: try parseNumber() // - 0-9
        case 0x74: try parseLiteral("true") // t
        case 0x66: try parseLiteral("false") // f
        case 0x6E: try parseLiteral("null") // n
        default: throw error("Unexpected token", at: index)
        }
    }
    /// Consumes one value without building nodes, keeping only bracket balance.
    mutating func skipValue() throws {
        var closers: [UInt16] = []
        while true {
            skipWhitespace()
            guard index < units.count else { throw error("Unexpected end of input", at: index) }
            let unit = units[index]
            switch unit {
            case 0x22: _ = try parseString() // "
            case 0x7B: closers.append(0x7D); index += 1 // {
            case 0x5B: closers.append(0x5D); index += 1 // [
            case 0x7D, 0x5D: // } ]
                guard let expected = closers.popLast(), expected == unit else {
                    throw error("Unexpected closing bracket", at: index)
                }
                index += 1
            case 0x2C, 0x3A: index += 1 // , :
            default: try parsePrimitiveToken()
            }
            if closers.isEmpty { return }
        }
    }
}
// MARK: - Small helpers
private extension JSONTreeParser {
    func text(in range: Range<Int>) -> String {
        String(decoding: units[range], as: UTF16.self)
    }
    func isDigit(_ unit: UInt16) -> Bool {
        unit >= 0x30 && unit <= 0x39
    }
    func hexValue(_ unit: UInt16) -> UInt16? {
        switch unit {
        case 0x30...0x39: return unit - 0x30 // 0-9
        case 0x41...0x46: return unit - 0x41 + 10 // A-F
        case 0x61...0x66: return unit - 0x61 + 10 // a-f
        default: return nil
        }
    }
    func lineAndColumn(at offset: Int) -> (line: Int, column: Int) {
        let prefix = units.prefix(min(max(offset, 0), units.count))
        let line = prefix.reduce(1) { $1 == 0x0A ? $0 + 1 : $0 } // LF only
        let column = prefix.lastIndex(of: 0x0A).map { prefix.count - $0 } ?? prefix.count + 1
        return (line, column)
    }
    private func error(_ message: String, at offset: Int) -> ParseError {
        ParseError(message: message, offset: offset)
    }
}
