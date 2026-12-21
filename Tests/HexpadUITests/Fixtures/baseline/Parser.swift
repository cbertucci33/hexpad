import Foundation

struct Parser {
    let tokens: [String]
    var position: Int = 0

    mutating func next() -> String? {
        guard position < tokens.count else { return nil }
        defer { position += 1 }
        return tokens[position]
    }

    func peek() -> String? {
        return position < tokens.count ? tokens[position] : nil
    }
}
