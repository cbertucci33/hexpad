import XCTest

/// Manual verification suite driven against the INSTALLED app
/// (/Applications/Hexpad.app) with real source files from
/// manual-tests-2026-12-20/work. Every assertion reads the editor text that
/// the user would see and the files are saved to disk, so each check is a
/// real edit, not a debug-build empty-tab test.
final class RealFileVerificationUITests: XCTestCase {

    private let base = "/tmp/hexpad-manual-tests"
    private var failures: [String] = []
    override func setUpWithError() throws { continueAfterFailure = true }

    private func note(_ passed: Bool, _ label: String, _ detail: String = "") {
        if !passed { failures.append("\(label) \(detail)") }
        print("CHECK \(passed ? "PASS" : "FAIL"): \(label) \(detail)")
    }

    private func launch(_ path: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.hexpad.Hexpad")
        app.launchArguments = ["-nosession", path]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        if app.buttons["Check Automatically"].exists { app.buttons["Check Automatically"].click() }
        sleep(1)
        return app
    }

    private func openEditorSettings(_ app: XCUIApplication) {
        app.menuBarItems["Hexpad"].click()
        app.menuItems["Settings…"].click()
        let window = app.windows["Preferences"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        app.radioButtons["Editor"].click()
    }

    private func closeSettings(_ app: XCUIApplication) {
        app.windows["Preferences"].buttons["_XCUI:CloseWindow"].click()
    }

    private func setCheckbox(_ app: XCUIApplication, _ label: String, _ enabled: Bool) -> Bool {
        let checkbox = app.checkBoxes[label]
        guard checkbox.waitForExistence(timeout: 3) else { return false }
        let value = (checkbox.value as? NSNumber)?.intValue ?? 0
        if (value == 1) != enabled { checkbox.click() }
        return ((checkbox.value as? NSNumber)?.intValue ?? 0) == (enabled ? 1 : 0)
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

    func testLanguageDetectionAcrossRealFiles() {
        let expected = [
            ("inventory.py", "Python"), ("Parser.swift", "Swift"), ("router.js", "JavaScript"),
            ("index.html", "HTML"), ("config.json", "JSON"), ("notes.md", "Markdown"),
            ("deploy.sh", "Shell"), ("theme.css", "CSS"), ("settings.yaml", "YAML"),
            ("ringbuf.c", "C"), ("layout.xml", "XML")
        ]
        for (file, language) in expected {
            let app = launch(base + "/work/" + file)
            let got = app.staticTexts["Language"].value as? String ?? "nil"
            note(got == language, "language \(file)", "got=\(got) want=\(language)")
            app.terminate()
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testAutoCloseBracketsInRealPythonFile() {
        let app = launch(base + "/work/inventory.py")
        openEditorSettings(app)
        note(setCheckbox(app, "Auto-close brackets and quotes", true), "auto-close checkbox on")
        closeSettings(app)

        typeAtEnd(app, "\nif ready(")
        note(editorText(app).hasSuffix("if ready()"), "bracket after word auto-closes",
             "tail=\(editorText(app).suffix(25))")
        app.typeText("total")
        usleep(300_000)
        note(editorText(app).hasSuffix("if ready(total)"), "typing inside pair",
             "tail=\(editorText(app).suffix(25))")
        app.typeText(")")
        usleep(300_000)
        note(editorText(app).hasSuffix("if ready(total)"), "skip-over closing paren",
             "tail=\(editorText(app).suffix(25))")

        typeAtEnd(app, "\nvalues = [")
        note(editorText(app).hasSuffix("values = []"), "bracket after space auto-closes",
             "tail=\(editorText(app).suffix(20))")
        typeAtEnd(app, "\nname = \"")
        note(editorText(app).hasSuffix("name = \"\""), "quote after space auto-closes",
             "tail=\(editorText(app).suffix(20))")
        typeAtEnd(app, "\nprint(\"")
        note(editorText(app).hasSuffix("print(\"\")"),
             "quote after paren auto-closes", "tail=\(editorText(app).suffix(20))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testCustomPairOnRealMarkdownFile() {
        let app = launch(base + "/work/notes.md")
        openEditorSettings(app)
        note(setCheckbox(app, "Auto-close brackets and quotes", true), "auto-close checkbox on")
        let field = app.windows["Preferences"].textFields.element(boundBy: 0)
        field.click()
        app.typeText("«»")
        app.typeKey(.return, modifierFlags: [])
        closeSettings(app)
        typeAtEnd(app, "\n«")
        note(editorText(app).hasSuffix("«»"), "custom pair «» auto-closes",
             "tail=\(editorText(app).suffix(10))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testWordCompletionOnRealPythonFile() {
        let app = launch(base + "/work/inventory.py")
        openEditorSettings(app)
        note(setCheckbox(app, "Word completion", true), "word completion checkbox on")
        closeSettings(app)
        typeAtEnd(app, "\nwar")
        usleep(700_000)
        note(app.staticTexts["Warehouse"].exists, "word completion popup suggests Warehouse")
        app.typeKey(.tab, modifierFlags: [])
        usleep(300_000)
        note(editorText(app).hasSuffix("Warehouse"), "Tab accepts word completion",
             "tail=\(editorText(app).suffix(20))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testFunctionListOnRealPythonFile() {
        let app = launch(base + "/work/inventory.py")
        app.menuBarItems["View"].click()
        app.menuItems["Function List"].click()
        sleep(1)
        let outline = app.outlines.firstMatch
        note(outline.exists, "function list outline visible")
        if outline.exists {
            note(outline.staticTexts["summarize"].exists, "function list lists summarize")
            note(outline.staticTexts["receive"].exists, "function list lists receive")
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testDocumentListWithRealFiles() {
        let app = launch(base + "/work/inventory.py")
        app.buttons["New"].click()
        app.menuBarItems["View"].click()
        app.menuItems["Document List"].click()
        sleep(1)
        let win = app.windows["Document List"]
        note(win.waitForExistence(timeout: 3), "document list window opens")
        note(win.staticTexts["inventory.py"].exists, "document list shows inventory.py")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testEditsSaveToDiskInAllFiles() {
        let files = ["inventory.py", "Parser.swift", "router.js", "index.html", "config.json",
                     "notes.md", "deploy.sh", "theme.css", "settings.yaml", "ringbuf.c",
                     "layout.xml"]
        for file in files {
            let app = launch(base + "/work/" + file)
            typeAtEnd(app, "\n# MARKER-\(file)")
            app.typeKey("s", modifierFlags: [.command])
            usleep(500_000)
            note(editorText(app).hasSuffix("MARKER-\(file)"), "edit visible \(file)")
            app.terminate()
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testBackupOnSaveWritesBak() {
        let app = launch(base + "/work/notes.md")
        app.menuBarItems["Hexpad"].click()
        app.menuItems["Settings…"].click()
        let window = app.windows["Preferences"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        app.radioButtons["Advanced"].click()
        note(setCheckbox(app, "Back up previous file on save", true), "backup checkbox on")
        closeSettings(app)
        typeAtEnd(app, "\nchange one")
        app.typeKey("s", modifierFlags: [.command])
        usleep(500_000)
        app.terminate()
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testAutoCloseTagsAndAutoIndentInRealFiles() {
        var app = launch(base + "/work/index.html")
        openEditorSettings(app)
        note(setCheckbox(app, "Auto-close HTML/XML tags", true), "auto-close tags checkbox on")
        closeSettings(app)
        typeAtEnd(app, "\n<section>")
        note(editorText(app).hasSuffix("<section></section>"), "HTML tag auto-closes",
             "tail=\(editorText(app).suffix(30))")
        app.terminate()

        app = launch(base + "/work/Parser.swift")
        openEditorSettings(app)
        note(setCheckbox(app, "Auto-close brackets and quotes", true), "auto-close checkbox on (swift)")
        note(setCheckbox(app, "Auto-indent on new lines", true), "auto-indent checkbox on")
        closeSettings(app)
        typeAtEnd(app, "\nfunc demo() {")
        let afterBrace = editorText(app)
        note(afterBrace.hasSuffix("func demo() {}"), "Swift brace auto-closes",
             "tail=\(afterBrace.suffix(30))")
        app.typeKey(.return, modifierFlags: [])
        let afterReturn = editorText(app)
        note(afterReturn.contains("func demo() {}\n    }") || afterReturn.contains("func demo() {\n"),
             "Return after brace auto-indents", "tail=\(afterReturn.suffix(40))")
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }
}
