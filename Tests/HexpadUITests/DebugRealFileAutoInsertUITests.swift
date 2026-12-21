import XCTest

/// Auto-insert fix validation on real files against the Debug build with an
/// isolated support directory so preferences are defaults at launch.
final class DebugRealFileAutoInsertUITests: XCTestCase {

    private let base = "/tmp/hexpad-manual-tests"
    private var supportDir: URL!
    private var failures: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        supportDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("HexpadAutoInsert-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: supportDir)
    }

    private func note(_ passed: Bool, _ label: String, _ detail: String = "") {
        if !passed { failures.append("\(label) \(detail)") }
        print("CHECK \(passed ? "PASS" : "FAIL"): \(label) \(detail)")
    }

    private func launch(_ path: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-nosession", path]
        app.launchEnvironment["HEXPAD_TEST_SUPPORT_DIR"] = supportDir.path
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        dismissFirstRunPrompt(app)
        return app
    }

    private func editorText(_ app: XCUIApplication) -> String {
        (app.textViews.firstMatch.value as? String) ?? ""
    }

    private func typeAtEnd(_ app: XCUIApplication, _ text: String) {
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.click()
        app.typeKey(.downArrow, modifierFlags: [.command])
        app.typeText(text)
        usleep(300_000)
    }

    private func openSettings(_ app: XCUIApplication) {
        app.menuBarItems["Hexpad"].click()
        app.menuItems["Settings…"].click()
        let window = app.windows["Preferences"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
    }

    private func setCheckbox(_ app: XCUIApplication, _ label: String, _ enabled: Bool) {
        app.radioButtons["Editor"].click()
        let checkbox = app.checkBoxes[label]
        guard checkbox.waitForExistence(timeout: 3) else { return }
        let value = (checkbox.value as? NSNumber)?.intValue ?? 0
        if (value == 1) != enabled { checkbox.click() }
    }

    private func closeSettings(_ app: XCUIApplication) {
        app.windows["Preferences"].buttons["_XCUI:CloseWindow"].click()
    }

    private func tail(_ app: XCUIApplication) -> String {
        String(editorText(app).suffix(40)).replacingOccurrences(of: "\n", with: "\\n")
    }

    func testBracketsAndQuotesInRealCode() {
        let app = launch(base + "/work/inventory.py")
        openSettings(app)
        setCheckbox(app, "Auto-close brackets and quotes", true)
        closeSettings(app)

        typeAtEnd(app, "\nif ready(")
        note(editorText(app).hasSuffix("if ready()"), "bracket after word", "tail=\(tail(app))")
        app.typeText("total")
        usleep(300_000)
        note(editorText(app).hasSuffix("if ready(total)"), "typing inside pair", "tail=\(tail(app))")
        app.typeText(")")
        usleep(300_000)
        note(editorText(app).hasSuffix("if ready(total)"), "skip-over closer", "tail=\(tail(app))")

        typeAtEnd(app, "\nvalues = [")
        note(editorText(app).hasSuffix("values = []"), "bracket after space", "tail=\(tail(app))")
        typeAtEnd(app, "\nprint(\"")
        note(editorText(app).hasSuffix("print(\"\")"), "quote after paren", "tail=\(tail(app))")
        typeAtEnd(app, "\nname = \"")
        note(editorText(app).hasSuffix("name = \"\""), "quote after equals", "tail=\(tail(app))")
        typeAtEnd(app, "\ndict = {")
        note(editorText(app).hasSuffix("dict = {}"), "brace after space", "tail=\(tail(app))")
        typeAtEnd(app, "\ndon't")
        note(editorText(app).hasSuffix("don't"), "apostrophe stays literal", "tail=\(tail(app))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testTagsAndCloseTagCompletionInRealHTML() {
        let app = launch(base + "/work/index.html")
        openSettings(app)
        setCheckbox(app, "Auto-close HTML/XML tags", true)
        closeSettings(app)
        typeAtEnd(app, "\n<section>")
        note(editorText(app).hasSuffix("<section></section>"), "open tag auto-closes",
             "tail=\(tail(app))")
        app.terminate()

        let unclosed = launch(base + "/work/unclosed.html")
        typeAtEnd(unclosed, "\n</")
        note(editorText(unclosed).hasSuffix("\n</body"), "typing </ completes open tag name",
             "tail=\(tail(unclosed))")
        unclosed.typeText(">")
        usleep(300_000)
        note(editorText(unclosed).hasSuffix("</body>"), "typing > closes the completed tag",
             "tail=\(tail(unclosed))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }
}
