import XCTest
@testable import HexpadKit

extension CommandRegistryTests {
    func testMoveLineUpPreservesSelectionWithinFirstLine() {
        assertCommand("move-line-up",
                      text: "abc\ndef",
                      selection: NSRange(location: 1, length: 1),
                      expectedText: "abc\ndef",
                      expectedSelection: NSRange(location: 1, length: 1))
    }

    func testMoveLastLineWithoutTrailingNewlineUp() {
        assertCommand("move-line-up",
                      text: "a\nb",
                      selection: NSRange(location: 2, length: 0),
                      expectedText: "b\na",
                      expectedSelection: NSRange(location: 0, length: 0))
    }

    func testMoveLineUpWithCRLF() {
        assertCommand("move-line-up",
                      text: "a\r\nb\r\nc",
                      selection: NSRange(location: 3, length: 0),
                      expectedText: "b\r\na\r\nc",
                      expectedSelection: NSRange(location: 0, length: 0))
    }

    func testMoveLineUpSelectionEndingAtNextLineStartDoesNotIncludeThatLine() {
        assertCommand("move-line-up",
                      text: "a\nb\nc",
                      selection: NSRange(location: 2, length: 2),
                      expectedText: "b\na\nc",
                      expectedSelection: NSRange(location: 0, length: 2))
    }

    // MARK: - Move line down

    func testMoveFirstLineDown() {
        assertCommand("move-line-down",
                      text: "a\nb\nc",
                      selection: NSRange(location: 0, length: 0),
                      expectedText: "b\na\nc",
                      expectedSelection: NSRange(location: 2, length: 0))
    }

    func testMoveMultipleSelectedLinesDown() {
        assertCommand("move-line-down",
                      text: "a\nb\nc\nd",
                      selection: NSRange(location: 2, length: 3),
                      expectedText: "a\nd\nb\nc",
                      expectedSelection: NSRange(location: 4, length: 3))
    }

    func testMoveLastLineDownIsNoOp() {
        assertCommand("move-line-down",
                      text: "a\nb",
                      selection: NSRange(location: 2, length: 0),
                      expectedText: "a\nb",
                      expectedSelection: NSRange(location: 2, length: 0))
    }

    func testMoveLineDownWhenBlockReachesEndOfTextIsNoOp() {
        assertCommand("move-line-down",
                      text: "a\n",
                      selection: NSRange(location: 0, length: 0),
                      expectedText: "a\n",
                      expectedSelection: NSRange(location: 0, length: 0))
    }

    func testMoveAdjacentLastLineWithoutTrailingNewlineDown() {
        assertCommand("move-line-down",
                      text: "a\nb",
                      selection: NSRange(location: 0, length: 0),
                      expectedText: "b\na",
                      expectedSelection: NSRange(location: 2, length: 0))
    }

    func testMoveLineDownWithCRLF() {
        assertCommand("move-line-down",
                      text: "a\r\nb\r\nc",
                      selection: NSRange(location: 0, length: 0),
                      expectedText: "b\r\na\r\nc",
                      expectedSelection: NSRange(location: 3, length: 0))
    }

    func testMoveLineDownSelectionEndingAtNextLineStartDoesNotIncludeThatLine() {
        assertCommand("move-line-down",
                      text: "a\nb\nc",
                      selection: NSRange(location: 0, length: 2),
                      expectedText: "b\na\nc",
                      expectedSelection: NSRange(location: 2, length: 2))
    }

    // MARK: - Toggle line comment

    func testToggleCommentsSingleLine() {
        assertCommand("toggle-line-comment",
                      text: "abc",
                      selection: NSRange(location: 0, length: 0),
                      expectedText: "//abc",
                      expectedSelection: NSRange(location: 2, length: 0))
    }

    func testToggleCommentsIndentedLine() {
        assertCommand("toggle-line-comment",
                      text: "    abc",
                      selection: NSRange(location: 6, length: 0),
                      expectedText: "    //abc",
                      expectedSelection: NSRange(location: 8, length: 0))
    }

    func testToggleRemovesCommentFromSingleLine() {
        assertCommand("toggle-line-comment",
                      text: "//abc",
                      selection: NSRange(location: 5, length: 0),
                      expectedText: "abc",
                      expectedSelection: NSRange(location: 3, length: 0))
    }

    func testToggleRemovesCommentsFromAllSelectedLines() {
        assertCommand("toggle-line-comment",
                      text: "//a\n  //b",
                      selection: NSRange(location: 0, length: 9),
                      expectedText: "a\n  b",
                      expectedSelection: NSRange(location: 0, length: 5))
    }

    func testToggleWithMixedSelectionCommentsEveryLine() {
        assertCommand("toggle-line-comment",
                      text: "//a\nb",
                      selection: NSRange(location: 0, length: 5),
                      expectedText: "////a\n//b",
                      expectedSelection: NSRange(location: 0, length: 9))
    }

    func testToggleSkipsBlankLines() {
        assertCommand("toggle-line-comment",
                      text: "a\n\nb",
                      selection: NSRange(location: 0, length: 4),
                      expectedText: "//a\n\n//b",
                      expectedSelection: NSRange(location: 0, length: 8))
    }

    func testToggleOnBlankLinesIsNoOp() {
        assertCommand("toggle-line-comment",
                      text: "  \n\t",
                      selection: NSRange(location: 0, length: 4),
                      expectedText: "  \n\t",
                      expectedSelection: NSRange(location: 0, length: 4))
    }

    func testToggleSelectionEndingAtNextLineStartDoesNotCommentThatLine() {
        assertCommand("toggle-line-comment",
                      text: "a\nb\nc",
                      selection: NSRange(location: 0, length: 2),
                      expectedText: "//a\nb\nc",
                      expectedSelection: NSRange(location: 0, length: 4))
    }

    func testToggleCommentsLastLineWithoutTrailingNewline() {
        assertCommand("toggle-line-comment",
                      text: "a\nb",
                      selection: NSRange(location: 2, length: 1),
                      expectedText: "a\n//b",
                      expectedSelection: NSRange(location: 2, length: 3))
    }

    func testToggleTwiceRestoresOriginalText() {
        let first = assertCommand("toggle-line-comment",
                                  text: "  abc",
                                  selection: NSRange(location: 2, length: 0),
                                  expectedText: "  //abc",
                                  expectedSelection: NSRange(location: 4, length: 0))
        guard let first else { return }
        assertCommand("toggle-line-comment",
                      text: first.text,
                      selection: first.selection,
                      expectedText: "  abc",
                      expectedSelection: NSRange(location: 2, length: 0))
    }

    func testToggleWithCustomPrefixWithIndentation() {
        let result = LineOps.toggleLineComment("  # x", selection: NSRange(location: 2, length: 0), prefix: "# ")
        XCTAssertEqual(result.text, "  x")
        XCTAssertEqual(result.selection, NSRange(location: 2, length: 0))
    }

    func testToggleWithEmptyPrefixIsNoOp() {
        let selection = NSRange(location: 1, length: 0)
        let result = LineOps.toggleLineComment("abc", selection: selection, prefix: "")
        XCTAssertEqual(result.text, "abc")
        XCTAssertEqual(result.selection, selection)
    }

    /// Macro-style parameters override the registry's construction-time
    /// prefix, so replaying a step recorded in another language stays correct.
    func testToggleLineCommentAcceptsPrefixAsParameter() {
        let registry = CommandRegistry.default
        let result = registry.execute("toggle-line-comment",
                                      parameter: "# ",
                                      text: "  abc",
                                      selection: NSRange(location: 2, length: 0))
        XCTAssertEqual(result?.text, "  # abc")
        XCTAssertEqual(result?.selection, NSRange(location: 4, length: 0))
    }

    func testToggleLineCommentParameterOverridesRegisteredPrefix() {
        let registry = CommandRegistry(lineCommentPrefix: "--")
        let result = registry.execute("toggle-line-comment",
                                      parameter: "#",
                                      text: "abc",
                                      selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(result?.text, "#abc")
    }

    /// The app retargets its one shared registry when the focused document
    /// changes. Rebuilding must swap only the comment command; every other
    /// command's identity, title and behaviour must survive.
    func testUpdatedLineCommentPrefixRetargetsOnlyTheCommentCommand() {
        var registry = CommandRegistry.default
        let identifiers = registry.allCommands.map(\.identifier)
        let titles = registry.allCommands.map(\.title)
        let duplicateBefore = registry.execute("duplicate-line",
                                               text: "a\nb",
                                               selection: NSRange(location: 0, length: 0))

        registry.updatedLineCommentPrefix("#")

        XCTAssertEqual(registry.allCommands.map(\.identifier), identifiers)
        XCTAssertEqual(registry.allCommands.map(\.title), titles)
        XCTAssertEqual(registry.command(for: "toggle-line-comment")?.identifier, "toggle-line-comment")
        XCTAssertEqual(registry.execute("duplicate-line",
                                        text: "a\nb",
                                        selection: NSRange(location: 0, length: 0))?.text,
                       duplicateBefore?.text)
        XCTAssertEqual(registry.execute("toggle-line-comment",
                                        text: "abc",
                                        selection: NSRange(location: 0, length: 0))?.text,
                       "#abc")
        // Parameter replay still takes precedence over the retargeted prefix.
        XCTAssertEqual(registry.execute("toggle-line-comment",
                                        parameter: "--",
                                        text: "abc",
                                        selection: NSRange(location: 0, length: 0))?.text,
                       "--abc")
    }

    /// A `nil` prefix means the focused language declares no line comment.
    /// The command stays registered (stable menu/keybinding shape) but does
    /// nothing instead of falling back to a guessed `//`.
    func testUpdatedLineCommentPrefixWithNilMakesTheCommandANoOp() {
        var registry = CommandRegistry.default
        registry.updatedLineCommentPrefix(nil)

        let result = registry.execute("toggle-line-comment",
                                      text: "abc",
                                      selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(result?.text, "abc")
    }

    // MARK: - Uppercase / lowercase
}
