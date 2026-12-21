import XCTest

/// End-to-end UI flows driven through the real app's accessibility tree.
/// Each test launches with HEXPAD_TEST_SUPPORT_DIR pointing at a fresh temp
/// folder so session, preferences, themes and backups never touch real data.
final class EditorFlowUITests: XCTestCase {

    private var supportDir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        supportDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("HexpadUITests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: supportDir)
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HEXPAD_TEST_SUPPORT_DIR"] = supportDir.path
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20),
                      "main window should appear")
        dismissFirstRunPrompt(app)
        return app
    }

    private func typeIntoEditor(_ app: XCUIApplication, _ text: String) {
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "editor text view should exist")
        editor.click()
        app.typeText(text)
    }

    private func tabCount(_ app: XCUIApplication) -> Int {
        app.buttons.matching(NSPredicate(format: "label == 'Untitled'")).count
    }

    func testTypingUpdatesStatusBarAndCounters() {
        let app = launchApp()
        typeIntoEditor(app, "hello world")
        XCTAssertEqual(app.staticTexts["Length"].value as? String, "length : 11")
        XCTAssertEqual(app.staticTexts["Lines"].value as? String, "lines : 1")
        XCTAssertEqual(app.staticTexts["Cursor position"].value as? String, "Ln 1, Col 12")
    }

    func testFindBarReportsMatchCount() {
        let app = launchApp()
        typeIntoEditor(app, "hello world")
        app.typeKey("f", modifierFlags: .command)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "find bar search field should open")
        field.typeText("world")
        let count = app.staticTexts["Match count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5), "match count should exist")
        XCTAssertEqual(count.value as? String, "1 of 1")
    }

    func testNewTabAddsASecondTab() {
        let app = launchApp()
        XCTAssertEqual(tabCount(app), 1)
        app.buttons["New"].click()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Untitled'")).count == 2,
                      "New should add a second Untitled tab")
    }

    func testToggleSplitViewDuplicatesTheEditor() {
        let app = launchApp()
        XCTAssertEqual(app.textViews.count, 1)
        app.menuBarItems["View"].click()
        let toggle = app.menuItems["Toggle Split View"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "View menu should have Toggle Split View")
        toggle.click()
        XCTAssertTrue(app.textViews.count == 2, "split view should show two editors")

        // Toggling again closes the second pane instead of adding a third.
        app.menuBarItems["View"].click()
        app.menuItems["Toggle Split View"].click()
        XCTAssertTrue(app.textViews.count == 1, "split view should close back to one editor")
    }

    func testFindBarNoMatchesAndClose() {
        let app = launchApp()
        typeIntoEditor(app, "foo foo bar")
        app.typeKey("f", modifierFlags: .command)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("foo")
        let count = app.staticTexts["Match count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertEqual(count.value as? String, "1 of 2")

        field.click()
        app.typeKey("a", modifierFlags: .command)
        field.typeText("zzz")
        XCTAssertEqual(count.value as? String, "No matches")

        app.buttons["×"].click()
        XCTAssertFalse(field.exists, "find bar should close")
    }

    func testNewTabThenCloseReturnsToOneTab() {
        let app = launchApp()
        app.buttons["New"].click()
        XCTAssertEqual(tabCount(app), 2)
        app.buttons["Close"].click()
        XCTAssertEqual(tabCount(app), 1)
    }
}
