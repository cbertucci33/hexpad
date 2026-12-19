import XCTest
@testable import HexpadKit

extension CommandRegistryTests {
    func testLineOpCommandsCoverEveryVariant() {
        let selection = NSRange(location: 0, length: 0)
        XCTAssertEqual(CommandRegistry.default.execute("sort-lines-descending",
                                                        text: "a\nb",
                                                        selection: selection)?.text, "b\na")
        XCTAssertEqual(CommandRegistry.default.execute("remove-duplicate-lines",
                                                        text: "a\na\nb",
                                                        selection: selection)?.text, "a\nb")
        XCTAssertEqual(CommandRegistry.default.execute("remove-blank-lines",
                                                        text: "a\n\nb",
                                                        selection: selection)?.text, "a\nb")
    }

    // MARK: - View commands

    func testViewCommandsRunThroughTheContextHooks() {
        var calls: [String] = []
        let context = EditorCommandContext(
            foldAll: { calls.append("fold"); return true },
            unfoldAll: { calls.append("unfold"); return true },
            toggleWordWrap: { calls.append("wrap"); return true }
        )

        XCTAssertEqual(CommandRegistry.default.executeView("fold-all", context: context), true)
        XCTAssertEqual(CommandRegistry.default.executeView("unfold-all", context: context), true)
        XCTAssertEqual(CommandRegistry.default.executeView("toggle-word-wrap", context: context), true)
        XCTAssertEqual(calls, ["fold", "unfold", "wrap"])
    }

    func testViewCommandWithoutHooksIsANoOp() {
        let context = EditorCommandContext()
        XCTAssertTrue(context.isEmpty)
        XCTAssertEqual(CommandRegistry.default.executeView("fold-all", context: context), false)
        XCTAssertEqual(CommandRegistry.default.executeView("fold-current-level", context: context), false)
        XCTAssertEqual(CommandRegistry.default.executeView("fold-level-1", context: context), false)
        XCTAssertEqual(CommandRegistry.default.executeView("unfold-level-8", context: context), false)
        XCTAssertNil(CommandRegistry.default.executeView("duplicate-line", context: context))
        XCTAssertNil(CommandRegistry.default.executeView("not-a-command", context: context))
    }

    func testFoldLevelCommandsForwardTheirDepthToTheHooks() {
        var calls: [String] = []
        let context = EditorCommandContext(
            foldCurrentLevel: { calls.append("fold-current"); return true },
            unfoldCurrentLevel: { calls.append("unfold-current"); return true },
            foldLevel: { calls.append("fold-\($0)"); return true },
            unfoldLevel: { calls.append("unfold-\($0)"); return true }
        )

        XCTAssertEqual(CommandRegistry.default.executeView("fold-current-level", context: context), true)
        XCTAssertEqual(CommandRegistry.default.executeView("unfold-current-level", context: context), true)
        XCTAssertEqual(CommandRegistry.default.executeView("fold-level-3", context: context), true)
        XCTAssertEqual(CommandRegistry.default.executeView("unfold-level-7", context: context), true)
        XCTAssertEqual(calls, ["fold-current", "unfold-current", "fold-3", "unfold-7"])
    }

    func testViewCommandsAreRecordedButReplaySkipsThemInPureTextReplay() {
        let macro = MacroModel(name: "Folded", steps: [
            MacroStep(identifier: "fold-all"),
            MacroStep(identifier: "duplicate-line")
        ])

        let result = macro.replay(using: CommandRegistry.default,
                                  text: "a",
                                  selection: NSRange(location: 0, length: 0))

        // fold-all is a real registered command, so it records like any other;
        // its effect is view state, which MacroModel's pure text replay cannot
        // express, so it is reported as a no-change skip rather than silently
        // pretending it ran.
        XCTAssertEqual(result.stepResults[0].outcome, .skipped(.noChange))
        XCTAssertEqual(result.stepResults[0].skipReason, .noChange)
        XCTAssertEqual(result.stepResults[1].outcome, .applied)
        XCTAssertEqual(result.text, "a\na")
        XCTAssertEqual(result.skippedCount, 1)
    }

    // MARK: - Macro round trip through the new command groups

    func testRecordedHashCommandReplaysAsTheSameDigest() {
        var macro = MacroModel()
        macro.startRecording()
        XCTAssertTrue(macro.record("hash-md5"))
        macro.stopRecording()

        let result = macro.replay(using: CommandRegistry.default,
                                  text: "abc",
                                  selection: NSRange(location: 0, length: 0))

        XCTAssertEqual(result.text, HashKit.md5("abc") + "abc")
        XCTAssertEqual(result.stepResults.map(\.outcome), [.applied])
    }
}
