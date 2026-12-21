import XCTest

final class DebugJSONAutoInsertUITests: XCTestCase {

    private let base = "/tmp/hexpad-manual-tests"
    private var supportDir: URL!
    private var failures: [String] = []
    override func setUpWithError() throws {
        continueAfterFailure = true
        supportDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("HexpadJSON-\(UUID().uuidString)", isDirectory: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: supportDir) }

    private func note(_ passed: Bool, _ label: String, _ detail: String = "") {
        if !passed { failures.append("\(label) \(detail)") }
        print("CHECK \(passed ? "PASS" : "FAIL"): \(label) \(detail)")
    }

    private func tail(_ app: XCUIApplication) -> String {
        String(((app.textViews.firstMatch.value as? String) ?? "").suffix(60))
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private func typeAtEnd(_ app: XCUIApplication, _ text: String) {
        let editor = app.textViews.firstMatch
        editor.click()
        app.typeKey(.downArrow, modifierFlags: [.command])
        app.typeText(text)
        usleep(300_000)
    }

    func testBareBracketsAndQuotesInJSONFile() {
        let app = XCUIApplication()
        app.launchArguments = ["-nosession", base + "/work/config.json"]
        app.launchEnvironment["HEXPAD_TEST_SUPPORT_DIR"] = supportDir.path
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        dismissFirstRunPrompt(app)
        app.menuBarItems["Hexpad"].click()
        app.menuItems["Settings…"].click()
        XCTAssertTrue(app.windows["Preferences"].waitForExistence(timeout: 5))
        app.radioButtons["Editor"].click()
        let checkbox = app.checkBoxes["Auto-close brackets and quotes"]
        if (checkbox.value as? NSNumber)?.intValue == 0 { checkbox.click() }
        app.windows["Preferences"].buttons["_XCUI:CloseWindow"].click()

        // New key on its own line, quote first.
        typeAtEnd(app, "\n  \"")
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\n  \"\""),
             "quote at start of new JSON line", "tail=\(tail(app))")
        app.typeText("currency")
        app.typeText("\"")
        usleep(200_000)
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\n  \"currency\""),
             "typing key through the quoted pair", "tail=\(tail(app))")
        app.typeText(": \"")
        usleep(200_000)
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\"currency\": \"\""),
             "quote after colon-space", "tail=\(tail(app))")
        app.typeText("USD")
        app.typeText("\"")
        usleep(300_000)
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\"currency\": \"USD\""),
             "typing value through the quoted pair", "tail=\(tail(app))")

        // Bare bracket at the start of a new line inside an object.
        typeAtEnd(app, "\n  \"tags\": [")
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\"tags\": []"),
             "bare [ after colon-space", "tail=\(tail(app))")
        app.typeText("\"a\"")
        usleep(300_000)
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\"tags\": [\"a\"]"),
             "quote inside bracket pair", "tail=\(tail(app))")
        typeAtEnd(app, "\n  \"flag\": {")
        note(((app.textViews.firstMatch.value as? String) ?? "").hasSuffix("\"flag\": {}"),
             "bare { after colon-space", "tail=\(tail(app))")

        // Bare quote directly before an existing closing brace.
        app.typeKey("a", modifierFlags: [.command])
        app.typeText("{\n  \"fresh\": 1\n}")
        usleep(300_000)
        let freshText = (app.textViews.firstMatch.value as? String) ?? ""
        note(freshText.contains("\"fresh\": 1"), "typing a fresh JSON object from scratch",
             "tail=\(tail(app))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }
}
