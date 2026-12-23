import XCTest
@testable import HexpadKit

extension CommandRegistryTests {
    func testUppercaseSelection() {
        assertCommand("uppercase",
                      text: "hello world",
                      selection: NSRange(location: 0, length: 5),
                      expectedText: "HELLO world",
                      expectedSelection: NSRange(location: 0, length: 5))
    }

    func testUppercaseWithoutSelectionIsNoOp() {
        assertCommand("uppercase",
                      text: "hello",
                      selection: NSRange(location: 2, length: 0),
                      expectedText: "hello",
                      expectedSelection: NSRange(location: 2, length: 0))
    }

    func testUppercaseMultiLineSelection() {
        assertCommand("uppercase",
                      text: "abc\ndef",
                      selection: NSRange(location: 0, length: 7),
                      expectedText: "ABC\nDEF",
                      expectedSelection: NSRange(location: 0, length: 7))
    }

    func testLowercaseSelection() {
        assertCommand("lowercase",
                      text: "ABC\nDEF",
                      selection: NSRange(location: 4, length: 3),
                      expectedText: "ABC\ndef",
                      expectedSelection: NSRange(location: 4, length: 3))
    }

    func testLowercaseWithoutSelectionIsNoOp() {
        assertCommand("lowercase",
                      text: "ABC",
                      selection: NSRange(location: 1, length: 0),
                      expectedText: "ABC",
                      expectedSelection: NSRange(location: 1, length: 0))
    }

    func testUppercaseAdjustsSelectionLengthForExpandingCharacters() {
        assertCommand("uppercase",
                      text: "straße",
                      selection: NSRange(location: 0, length: 6),
                      expectedText: "STRASSE",
                      expectedSelection: NSRange(location: 0, length: 7))
    }

    func testUppercasePreservesUTF16OffsetsWithEmoji() {
        assertCommand("uppercase",
                      text: "a😀b",
                      selection: NSRange(location: 0, length: 4),
                      expectedText: "A😀B",
                      expectedSelection: NSRange(location: 0, length: 4))
    }

    func testCaseCommandsClampOutOfBoundsSelection() {
        assertCommand("uppercase",
                      text: "abc",
                      selection: NSRange(location: 1, length: 100),
                      expectedText: "aBC",
                      expectedSelection: NSRange(location: 1, length: 2))
    }

    func testCaseCommandWithNSNotFoundSelectionIsNoOp() {
        assertCommand("lowercase",
                      text: "ABC",
                      selection: NSRange(location: NSNotFound, length: 0),
                      expectedText: "ABC",
                      expectedSelection: NSRange(location: 0, length: 0))
    }

    // MARK: - LineOps parity

    func testEveryDefaultCommandMatchesItsLineOpsImplementation() {
        let text = "one\ntwo\nthree"
        let selection = NSRange(location: 4, length: 2)

        let expected: [String: (text: String, selection: NSRange)] = [
            "duplicate-line": LineOps.duplicateLine(text, selection: selection),
            "delete-line": LineOps.deleteLine(text, selection: selection),
            "move-line-up": LineOps.moveLineUp(text, selection: selection),
            "move-line-down": LineOps.moveLineDown(text, selection: selection),
            "toggle-line-comment": LineOps.toggleLineComment(text, selection: selection),
            "uppercase": LineOps.uppercase(text, selection: selection),
            "lowercase": LineOps.lowercase(text, selection: selection)
        ]

        for (identifier, expectedResult) in expected {
            let result = CommandRegistry.default.execute(identifier, text: text, selection: selection)
            XCTAssertEqual(result?.text, expectedResult.text, identifier)
            XCTAssertEqual(result?.selection, expectedResult.selection, identifier)
        }
    }

    // MARK: - Tools and view command groups

    func testExtraCommandGroupsAreRegisteredInMenuOrder() {
        let registry = CommandRegistry.default
        XCTAssertEqual(registry.toolCommands.map(\.identifier), [
            "hash-md5", "hash-sha1", "hash-sha256", "hash-sha512",
            "hash-md5-per-line", "hash-sha1-per-line", "hash-sha256-per-line", "hash-sha512-per-line",
            "json-format", "json-minify",
            "insert-date", "insert-time", "insert-datetime",
            "transform-base64-encode", "transform-base64-decode",
            "transform-url-encode", "transform-url-decode",
            "transform-ascii-to-hex", "transform-hex-to-ascii"
        ])
        XCTAssertEqual(registry.lineOpCommands.map(\.identifier), [
            "sort-lines-ascending", "sort-lines-descending",
            "remove-duplicate-lines", "remove-blank-lines",
            "reverse-line-order",
            "sort-lines-integer-ascending", "sort-lines-integer-descending",
            "sort-lines-decimal-ascending", "sort-lines-decimal-descending",
            "remove-consecutive-duplicate-lines", "remove-empty-lines-with-whitespace",
            "trim-trailing-space", "trim-leading-space", "trim-leading-and-trailing-space"
        ])
        XCTAssertEqual(registry.viewCommands.map(\.identifier), [
            "fold-all", "unfold-all", "fold-current-level", "unfold-current-level",
            "fold-level-1", "fold-level-2", "fold-level-3", "fold-level-4",
            "fold-level-5", "fold-level-6", "fold-level-7", "fold-level-8",
            "unfold-level-1", "unfold-level-2", "unfold-level-3", "unfold-level-4",
            "unfold-level-5", "unfold-level-6", "unfold-level-7", "unfold-level-8",
            "toggle-word-wrap"
        ])
        XCTAssertNotNil(registry.command(for: "hash-md5"))
        XCTAssertNotNil(registry.command(for: "insert-datetime"))
        XCTAssertNotNil(registry.command(for: "remove-blank-lines"))
        XCTAssertNotNil(registry.command(for: "fold-all"))
    }

    // MARK: - Hash commands

    func testHashCommandDigestsWholeBufferWhenCaretOnly() {
        let result = CommandRegistry.default.execute("hash-md5",
                                                     text: "abc",
                                                     selection: NSRange(location: 1, length: 0))
        XCTAssertEqual(result?.text, "a900150983cd24fb0d6963f7d28e17f72bc")
        XCTAssertEqual(result?.selection, NSRange(location: 33, length: 0))
    }

    func testHashCommandDigestsSelectionAndInsertsAtCaret() {
        let result = CommandRegistry.default.execute("hash-sha256",
                                                     text: "abc",
                                                     selection: NSRange(location: 0, length: 3))
        XCTAssertEqual(
            result?.text,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015adabc"
        )
        XCTAssertEqual(result?.selection, NSRange(location: 64, length: 0))
    }

    func testHashCommandsCoverEveryAlgorithm() {
        XCTAssertNotNil(CommandRegistry.default.execute("hash-md5", text: "abc",
                                                        selection: NSRange(location: 0, length: 0)))
        XCTAssertNotNil(CommandRegistry.default.execute("hash-sha1", text: "abc",
                                                        selection: NSRange(location: 0, length: 0)))
        XCTAssertNotNil(CommandRegistry.default.execute("hash-sha256", text: "abc",
                                                        selection: NSRange(location: 0, length: 0)))
    }

    func testHashCommandTreatedOutOfRangeSelectionAsWholeBuffer() {
        let result = CommandRegistry.default.execute("hash-md5",
                                                     text: "abc",
                                                     selection: NSRange(location: 2, length: 100))
        XCTAssertEqual(result?.text, "ab" + HashKit.md5("abc") + "c")
        XCTAssertEqual(result?.selection, NSRange(location: 34, length: 0))
    }

    // MARK: - Date/time commands

    /// 2021-03-04 05:06:07 UTC, matching the Tools fixtures.
    func fixedDate(second: Int = 7) throws -> Date {
        var components = DateComponents()
        components.year = 2021
        components.month = 3
        components.day = 4
        components.hour = 5
        components.minute = 6
        components.second = second

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        return try XCTUnwrap(calendar.date(from: components))
    }

    func testDateTimeCommandsUseTheInjectedClock() throws {
        let date = try fixedDate()
        let registry = CommandRegistry(now: { date })

        let expectedDate = DateTimeInsert.shortDate(date)
        let expectedTime = DateTimeInsert.shortTime(date)
        let expectedDateTime = DateTimeInsert.formatted(date, pattern: "yyyy-MM-dd HH:mm:ss")

        XCTAssertEqual(registry.execute("insert-date", text: "", selection: NSRange(location: 0, length: 0))?.text,
                       expectedDate)
        XCTAssertEqual(registry.execute("insert-time", text: "", selection: NSRange(location: 0, length: 0))?.text,
                       expectedTime)
        XCTAssertEqual(registry.execute("insert-datetime", text: "", selection: NSRange(location: 0, length: 0))?.text,
                       expectedDateTime)
    }

    func testClockIsReadAtExecutionTimeNotDefinitionTime() throws {
        var now = try fixedDate(second: 7)
        let registry = CommandRegistry(now: { now })

        let first = registry.execute("insert-datetime", text: "", selection: NSRange(location: 0, length: 0))?.text
        now = try fixedDate(second: 42)
        let second = registry.execute("insert-datetime", text: "", selection: NSRange(location: 0, length: 0))?.text

        let expectedFirst = DateTimeInsert.formatted(try fixedDate(second: 7),
                                                     pattern: "yyyy-MM-dd HH:mm:ss")
        let expectedSecond = DateTimeInsert.formatted(try fixedDate(second: 42),
                                                      pattern: "yyyy-MM-dd HH:mm:ss")
        XCTAssertEqual(first, expectedFirst)
        XCTAssertEqual(second, expectedSecond)
        XCTAssertNotEqual(first, second)
    }

    func testRecordedDateTimeReplayUsesAFreshTimestamp() throws {
        var now = try fixedDate(second: 7)
        let registry = CommandRegistry(now: { now })
        let macro = MacroModel(name: "Time", steps: [MacroStep(identifier: "insert-datetime")])

        let recorded = macro.replay(using: registry,
                                    text: "",
                                    selection: NSRange(location: 0, length: 0))
        now = try fixedDate(second: 42)
        let replayed = macro.replay(using: registry,
                                    text: "",
                                    selection: NSRange(location: 0, length: 0))

        let expectedRecorded = DateTimeInsert.formatted(try fixedDate(second: 7),
                                                        pattern: "yyyy-MM-dd HH:mm:ss")
        let expectedReplayed = DateTimeInsert.formatted(try fixedDate(second: 42),
                                                        pattern: "yyyy-MM-dd HH:mm:ss")
        XCTAssertEqual(recorded.text, expectedRecorded)
        XCTAssertEqual(replayed.text, expectedReplayed)
        XCTAssertNotEqual(recorded.text, replayed.text)
        XCTAssertEqual(replayed.stepResults.map(\.outcome), [.applied])
    }

    // MARK: - Line operation commands

    func testLineOpCommandTransformsWholeBufferWithoutSelection() {
        let result = CommandRegistry.default.execute("sort-lines-ascending",
                                                     text: "b\na",
                                                     selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(result?.text, "a\nb")
        XCTAssertEqual(result?.selection, NSRange(location: 0, length: 0))
    }

    func testLineOpCommandTransformsOnlyTheSelection() {
        let result = CommandRegistry.default.execute("remove-blank-lines",
                                                     text: "a\n\nb",
                                                     selection: NSRange(location: 0, length: 3))
        // "a\n\n" loses its blank line, leaving "a"; the untouched "b" follows.
        XCTAssertEqual(result?.text, "ab")
        XCTAssertEqual(result?.selection, NSRange(location: 0, length: 1))
    }
}
