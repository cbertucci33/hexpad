import XCTest
@testable import HexpadKit

/// Pins every registered cheap applicability check against real execution:
/// for the corpus below, a command's applicability must equal whether its
/// transform actually changes the document. Menu validation trusts these
/// checks instead of executing whole-document commands.
final class CommandApplicabilityParityTests: XCTestCase {

    private let texts = [
        "", " ", "\n", "a", "a\n", "a\nb", "one\ntwo", "ONE\ntwo", "one\nONE",
        "b\na", "b\na\nb", "a\na", "a\nb\na", "  a\n b\t", "\ta", "a\t",
        "    a", "a  ", "a\n\nb", "\n\na", "a\n\n", "a\n\n\nb",
        "foo    bar", "foo bar", "let x = 1\nlet y = 2",
        "1\n2\n3", "3\n1\n2", "10.5\n2.25", "2.25\n10.5",
        "café", "CAFÉ", "Hello", "hello", "NASA", "123", "a b c", "foo_bar",
        "x", "x\ny\nz", "\r\n", "a\r\nb"
    ]

    private let selections = [
        NSRange(location: 0, length: 0),
        NSRange(location: 0, length: 1),
        NSRange(location: 0, length: 3),
        NSRange(location: 1, length: 0),
        NSRange(location: 2, length: 0),
        NSRange(location: 2, length: 1)
    ]

    private func commandIdentifiers() -> [String] {
        let registry = CommandRegistry.default
        return registry.commands.map(\.identifier)
            + registry.caseCommands.map(\.identifier)
            + registry.blankOpCommands.map(\.identifier)
            + registry.bookmarkLineOpCommands.map(\.identifier)
            + registry.lineOpCommands.map(\.identifier)
            + registry.toolCommands.filter { $0.identifier.hasPrefix("hash-") }.map(\.identifier)
            + registry.bookmarkCommands.map(\.identifier)
    }

    private func clamped(_ selection: NSRange, in text: String) -> NSRange {
        let location = min(selection.location, text.utf16.count)
        return NSRange(location: location,
                       length: min(selection.length, text.utf16.count - location))
    }

    private func mismatch(identifier: String, state: DocumentState) -> String? {
        let registry = CommandRegistry.default
        guard let command = registry.command(for: identifier),
              let applicability = command.applicability,
              command.viewExecute == nil,
              command.clipboardExecute == nil else { return nil }
        if identifier == "case-random" { return nil }
        let result = registry.execute(identifier, on: state)
        let actual: Bool
        if command.documentExecute != nil {
            actual = result != state
        } else {
            actual = result?.text != state.text
        }
        let expected = applicability(state)
        guard expected != actual else { return nil }
        return "\(identifier) text=\(state.text.debugDescription) sel=\(state.selection) "
            + "app=\(expected) actual=\(actual)"
    }

    func testApplicabilityMatchesExecution() {
        var mismatches: [String] = []
        for text in texts {
            for selection in selections {
                let state = DocumentState(text: text, selection: clamped(selection, in: text))
                for identifier in commandIdentifiers() {
                    if let mismatch = mismatch(identifier: identifier, state: state) {
                        mismatches.append(mismatch)
                    }
                }
            }
        }
        XCTAssertTrue(mismatches.isEmpty, mismatches.joined(separator: "\n"))
    }
}
