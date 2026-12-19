import XCTest
@testable import HexpadKit

extension BookmarkModelTests {
    func testRemapDeletionOfBookmarkedLineRemovesBookmark() {
        var model = makeModel(bookmarked: [3])
        let span = lineSpan(3, in: fixture)
        let edit = FoldTextEdit.deletion(span)
        let newText = (fixture as NSString).replacingCharacters(in: span, with: "")

        model.remap(for: edit, in: newText)

        XCTAssertTrue(model.isEmpty)
        XCTAssertEqual(model.lineCount, 4)
    }

    func testRemapDeletionOfSeveralLinesDropsBookmarksAndShiftsSurvivors() {
        var model = makeModel(bookmarked: [2, 3, 4, 5])
        let span = NSRange(
            location: GutterGeometry.firstCharIndex(of: 2, in: fixture),
            length: GutterGeometry.firstCharIndex(of: 5, in: fixture)
                - GutterGeometry.firstCharIndex(of: 2, in: fixture)
        )
        let edit = FoldTextEdit.deletion(span)
        let newText = (fixture as NSString).replacingCharacters(in: span, with: "")

        model.remap(for: edit, in: newText)

        XCTAssertEqual(newText, "one\nfive")
        XCTAssertEqual(model.bookmarks.map(\.line), [2], "only the former line 5 survives, now line 2")
    }

    func testRemapDeletionOfWholeDocumentClearsBookmarks() {
        var model = makeModel(bookmarked: [1, 3, 5])
        let span = NSRange(location: 0, length: (fixture as NSString).length)
        let edit = FoldTextEdit.deletion(span)

        model.remap(for: edit, in: "")

        XCTAssertTrue(model.isEmpty)
    }

    // MARK: - Remapping: replacements and purity

    func testRemapReplacementInsideLineKeepsLine() {
        var model = makeModel(bookmarked: [3, 4])
        let edit = FoldTextEdit(location: 9, replacedLength: 2, insertedLength: 5)
        let newText = (fixture as NSString).replacingCharacters(
            in: NSRange(location: 9, length: 2),
            with: "ABCDE"
        )

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [3, 4])
    }

    func testRemapPreservesNotes() {
        var model = makeModel()
        model.add(line: 3, note: "keep me")
        let edit = FoldTextEdit.insertion(at: 0, length: 5)
        let newText = "zero\n" + fixture

        model.remap(for: edit, in: newText)

        XCTAssertEqual(model.bookmarks, [Bookmark(line: 4, note: "keep me")])
        XCTAssertEqual(model.note(forLine: 4), "keep me")
    }

    func testRemapIsPureUntilApplied() {
        let model = makeModel(bookmarked: [3])
        let newText = "zero\n" + fixture
        let edit = FoldTextEdit.insertion(at: 0, length: 5)

        let remapped = model.remapped(for: edit, in: newText)
        XCTAssertEqual(remapped.bookmarks.map(\.line), [4])
        XCTAssertEqual(remapped.text, newText)

        XCTAssertEqual(model.bookmarks.map(\.line), [3], "remapping must not mutate the receiver")
        XCTAssertEqual(model.text, fixture)
        XCTAssertEqual(model.remappedState(for: edit, in: newText).lines, [4])
    }

    // MARK: - Validity against the current text

    func testInitDropsBookmarksOnLinesTheTextDoesNotHave() {
        var state = BookmarkState()
        state.add(line: 1)
        state.add(line: 3)
        state.add(line: 9)

        let model = BookmarkModel(text: fixture, bookmarkState: state)

        XCTAssertEqual(model.bookmarks.map(\.line), [1, 3])
        XCTAssertEqual(model.lineCount, 5)
    }

    func testUpdateTextDropsBookmarksOnRemovedLines() {
        var model = makeModel(bookmarked: [1, 3, 5])

        model.updateText("alpha\nbeta")

        XCTAssertEqual(model.text, "alpha\nbeta")
        XCTAssertEqual(model.bookmarks.map(\.line), [1])
        XCTAssertEqual(model.revalidatedState(in: "x\ny\nz").lines, [1])
    }

    func testNewEmptyDocumentHasOneLine() {
        var model = makeModel("", bookmarked: [])

        XCTAssertEqual(model.lineCount, 1)
        XCTAssertTrue(model.add(line: 1))
        XCTAssertEqual(model.bookmarks.map(\.line), [1])
        XCTAssertFalse(model.add(line: 2))
    }

    // MARK: - Codable

    func testCodableRoundTrip() throws {
        let state = BookmarkState(bookmarks: [
            Bookmark(line: 2, note: "first"),
            Bookmark(line: 7),
            Bookmark(line: 5, note: "")
        ])

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(BookmarkState.self, from: data)

        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.bookmarks.map(\.line), [2, 5, 7])
        XCTAssertEqual(decoded.note(forLine: 2), "first")
        XCTAssertNil(decoded.note(forLine: 7))
        XCTAssertEqual(decoded.note(forLine: 5), "")
    }

    func testDecodingIgnoresOrderAndDuplicateLines() throws {
        let json = """
        {"bookmarks":[{"line":5},{"line":2,"note":"kept"},{"line":2,"note":"dropped"}]}
        """
        let decoded = try JSONDecoder().decode(BookmarkState.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.bookmarks.map(\.line), [2, 5])
        XCTAssertEqual(decoded.note(forLine: 2), "kept", "first bookmark for a line wins")
    }

    func testDecodingMissingBookmarksIsEmpty() throws {
        let decoded = try JSONDecoder().decode(BookmarkState.self, from: Data("{}".utf8))
        XCTAssertTrue(decoded.isEmpty)
    }

    // MARK: - Session projection

    func testSessionProjectionIsSortedAndOmitsMissingNotes() {
        let state = BookmarkState(bookmarks: [
            Bookmark(line: 7),
            Bookmark(line: 2, note: "first"),
            Bookmark(line: 5, note: "")
        ])

        let data = state.toSessionData()
        let entries = data["bookmarks"] as? [[String: Any]] ?? []

        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.compactMap { $0["line"] as? Int }, [2, 5, 7])
        XCTAssertEqual(entries[0]["note"] as? String, "first")
        XCTAssertEqual(entries[1]["note"] as? String, "", "an empty note is still a note")
        XCTAssertNil(entries[2]["note"], "a bookmark without a note omits the key")
    }

    func testSessionProjectionRoundTripsThroughJSONSerialization() throws {
        let state = BookmarkState(bookmarks: [
            Bookmark(line: 1, note: "with note"),
            Bookmark(line: 3)
        ])
        let data = state.toSessionData()

        // JSONSerialization turns Ints into NSNumbers; restoring must accept
        // both, exactly like the live session file does.
        let encoded = try JSONSerialization.data(withJSONObject: data)
        let decodedObject = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        let restored = BookmarkState.fromSessionData(decodedObject)

        XCTAssertEqual(restored, state)
        XCTAssertEqual(restored.note(forLine: 1), "with note")
        XCTAssertNil(restored.note(forLine: 3))
    }

    func testSessionProjectionWithoutBookmarksIsEmpty() {
        let data = BookmarkState().toSessionData()

        XCTAssertEqual((data["bookmarks"] as? [[String: Any]])?.count, 0)
        XCTAssertTrue(BookmarkState.fromSessionData(data).isEmpty)
    }

    func testSessionProjectionSkipsMalformedEntriesIndividually() {
        let data: [String: Any] = [
            "bookmarks": [
                ["line": 2, "note": "kept"],
                ["note": "missing line"],
                ["line": 0],
                ["line": -3],
                ["line": "4"],
                ["line": 5, "note": 42],
                ["line": 6, "note": "also kept"]
            ]
        ]

        let restored = BookmarkState.fromSessionData(data)

        XCTAssertEqual(restored.bookmarks.map(\.line), [2, 6])
        XCTAssertEqual(restored.note(forLine: 2), "kept")
        XCTAssertEqual(restored.note(forLine: 6), "also kept")
    }

    func testSessionProjectionWithoutKeyIsEmpty() {
        XCTAssertTrue(BookmarkState.fromSessionData(nil).isEmpty)
        XCTAssertTrue(BookmarkState.fromSessionData([:]).isEmpty)
        XCTAssertTrue(BookmarkState.fromSessionData(["bookmarks": "not an array"]).isEmpty)
    }
}
