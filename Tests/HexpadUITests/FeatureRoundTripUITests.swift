import XCTest

/// End-to-end round trips through the real app: preferences, themes, UDL,
/// Save As, symlink save, backup guard, and window layout.
/// Every launch is isolated with HEXPAD_TEST_SUPPORT_DIR.
final class FeatureRoundTripUITests: XCTestCase {

    private var supportDir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        supportDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("HexpadRoundTrip-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: supportDir)
    }

    private func launchApp(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HEXPAD_TEST_SUPPORT_DIR"] = supportDir.path
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
        dismissFirstRunPrompt(app)
        return app
    }

    private func openSettings(_ app: XCUIApplication) -> XCUIElement {
        app.menuBarItems["Hexpad"].click()
        let settings = app.menuItems["Settings…"]
        XCTAssertTrue(settings.waitForExistence(timeout: 3))
        settings.click()
        let window = app.windows["Preferences"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        return window
    }

    private func closeWindow(_ window: XCUIElement) {
        window.buttons["_XCUI:CloseWindow"].click()
    }

    private func savedPreferences() -> String {
        let path = supportDir.appendingPathComponent("Preferences/preferences.json").path
        return (try? String(contentsOfFile: path, encoding: .utf8)) ?? "<missing>"
    }

    func testPreferencesToggleRoundTrip() {
        let app = launchApp()
        let window = openSettings(app)
        app.radioButtons["Editor"].click()
        let wrap = app.checkBoxes["Word wrap long lines"]
        XCTAssertEqual((wrap.value as? NSNumber)?.intValue, 0)
        wrap.click()
        XCTAssertTrue(savedPreferences().contains("\"wordWrap\" : true"))
        closeWindow(window)

        _ = openSettings(app)
        app.radioButtons["Editor"].click()
        let reopened = app.checkBoxes["Word wrap long lines"]
        XCTAssertEqual((reopened.value as? NSNumber)?.intValue, 1)

        // Toggle back off, close, relaunch: the off state persists too.
        reopened.click()
        XCTAssertTrue(savedPreferences().contains("\"wordWrap\" : false"))
        closeWindow(app.windows["Preferences"])
        app.terminate()
        let relaunched = launchApp()
        _ = openSettings(relaunched)
        relaunched.radioButtons["Editor"].click()
        XCTAssertEqual((relaunched.checkBoxes["Word wrap long lines"].value as? NSNumber)?.intValue, 0)
    }

    func testThemeSelectionPersists() {
        let app = launchApp()
        let window = openSettings(app)
        app.radioButtons["Appearance"].click()
        let popup = app.popUpButtons["System"]
        XCTAssertTrue(popup.waitForExistence(timeout: 3))
        popup.click()
        let monokai = app.menuItems["Monokai"]
        XCTAssertTrue(monokai.waitForExistence(timeout: 3))
        monokai.click()
        XCTAssertTrue(savedPreferences().contains("\"theme\" : \"Monokai\""))
        closeWindow(window)

        _ = openSettings(app)
        app.radioButtons["Appearance"].click()
        XCTAssertTrue(app.popUpButtons["Monokai"].exists)

        // Switching back to System also persists.
        app.popUpButtons["Monokai"].click()
        app.menuItems["System"].click()
        XCTAssertTrue(savedPreferences().contains("\"theme\" : \"System\""))
    }

    func testPreferencesWindowFitsScreenAndScrolls() {
        let app = launchApp()
        let window = openSettings(app)
        XCTAssertLessThanOrEqual(window.frame.maxY, 1080, "window should fit the 1080 screen")
        XCTAssertGreaterThanOrEqual(window.frame.minY, 0)

        app.radioButtons["Editor"].click()
        let scroll = window.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)
        let tabBar = window.checkBoxes["Show tab bar"]
        XCTAssertTrue(tabBar.exists)
        XCTAssertFalse(tabBar.isHittable, "bottom control starts below the scroll viewport")
        scroll.swipeUp()
        XCTAssertTrue(tabBar.isHittable, "bottom control should be reachable after scrolling")
    }

    func testUDLCreateWithWhitespaceCommentRoundTrips() {
        let app = launchApp()
        app.menuBarItems["Language"].click()
        let define = app.menuItems["Define Your Language…"]
        XCTAssertTrue(define.waitForExistence(timeout: 3))
        define.click()
        let dialog = app.windows["Define Your Language"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        dialog.buttons["New"].click()

        let nameField = app.textFields.matching(
            NSPredicate(format: "placeholderValue == 'My Language'")).firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.click()
        nameField.typeText("Manual Lang")
        let extField = app.textFields.matching(
            NSPredicate(format: "placeholderValue == 'txt, md'")).firstMatch
        extField.click()
        extField.typeText("xyz")

        app.tabs["Comments"].click()
        let lineField = app.textFields.matching(
            NSPredicate(format: "placeholderValue == '//, #'")).firstMatch
        XCTAssertTrue(lineField.waitForExistence(timeout: 3))
        lineField.click()
        lineField.typeText("// 12:34")
        dialog.buttons["Save"].click()

        let xmlPath = supportDir.appendingPathComponent("UserDefineLang/userDefineLang.xml").path
        let xml = (try? String(contentsOfFile: xmlPath, encoding: .utf8)) ?? "<missing>"
        XCTAssertTrue(xml.contains("Manual Lang"))
        XCTAssertTrue(xml.contains("&quot;// 12:34&quot;"), "whitespace comment stays quoted")

        closeWindow(dialog)
        app.menuBarItems["Language"].click()
        app.menuItems["Define Your Language…"].click()
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields.matching(
            NSPredicate(format: "value == 'Manual Lang'")).firstMatch.waitForExistence(timeout: 3))
    }

    func testSaveAsWritesFileAndUpdatesTitle() {
        try? FileManager.default.removeItem(atPath: "/tmp/hexpad-roundtrip-saved.txt")
        let app = launchApp()
        app.textViews.firstMatch.click()
        app.typeText("save me")
        app.menuBarItems["File"].click()
        app.menuItems["Save As..."].click()
        XCTAssertTrue(app.textFields["saveAsNameTextField"].waitForExistence(timeout: 5),
                      "save panel should appear")
        sleep(1)

        app.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText("/tmp")
        app.typeKey(.return, modifierFlags: [])
        let nameField = app.textFields["saveAsNameTextField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.click()
        app.typeKey("a", modifierFlags: [.command])
        app.typeText("hexpad-roundtrip-saved.txt")
        app.buttons["OKButton"].click()

        let saved = "/tmp/hexpad-roundtrip-saved.txt"
        XCTAssertEqual(try? String(contentsOfFile: saved, encoding: .utf8), "save me")
        try? FileManager.default.removeItem(atPath: saved)
    }

    func testSaveThroughSymlinkKeepsLink() throws {
        let dir = supportDir.appendingPathComponent("Symlink", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("target.txt")
        let link = dir.appendingPathComponent("link.txt")
        try "old content".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let app = launchApp(arguments: ["-nosession", link.path])
        let window = app.windows.firstMatch
        let opened = NSPredicate(format: "title CONTAINS 'link.txt'")
        expectation(for: opened, evaluatedWith: window)
        waitForExpectations(timeout: 10)

        let text = app.textViews.firstMatch
        text.click()
        app.typeKey("a", modifierFlags: [.command])
        app.typeText("new content")
        app.typeKey("s", modifierFlags: [.command])
        sleep(1)

        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "new content")
        let attrs = try FileManager.default.attributesOfItem(atPath: link.path)
        XCTAssertEqual(attrs[.type] as? FileAttributeType, .typeSymbolicLink)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path),
                       target.path)
    }

    func testBackupOnSaveWritesPreviousContent() throws {
        let dir = supportDir.appendingPathComponent("BackupContent", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("notes.txt")
        try "v1".write(to: file, atomically: true, encoding: .utf8)

        let app = launchApp(arguments: ["-nosession", file.path])
        let window = openSettings(app)
        app.radioButtons["Advanced"].click()
        let backup = app.checkBoxes["Back up previous file on save"]
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
        if (backup.value as? NSNumber)?.intValue == 0 { backup.click() }
        closeWindow(window)

        let text = app.textViews.firstMatch
        text.click()
        app.typeKey("a", modifierFlags: [.command])
        app.typeText("v2")
        app.typeKey("s", modifierFlags: [.command])
        sleep(1)

        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "v2")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("notes.txt.bak"),
                                  encoding: .utf8), "v1")
    }

    func testBackupDirectoryGuardThroughSave() throws {
        let dir = supportDir.appendingPathComponent("BackupGuard", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("notes.txt")
        let bakDir = dir.appendingPathComponent("notes.txt.bak")
        try "v1".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: bakDir, withIntermediateDirectories: true)
        try "keep".write(to: bakDir.appendingPathComponent("keep.txt"),
                         atomically: true, encoding: .utf8)

        let app = launchApp(arguments: ["-nosession", file.path])
        let window = openSettings(app)
        app.radioButtons["Advanced"].click()
        let backup = app.checkBoxes["Back up previous file on save"]
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
        if (backup.value as? NSNumber)?.intValue == 0 { backup.click() }
        closeWindow(window)

        let text = app.textViews.firstMatch
        text.click()
        app.typeKey("a", modifierFlags: [.command])
        app.typeText("v2")
        app.typeKey("s", modifierFlags: [.command])
        sleep(1)

        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "v2")
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: bakDir.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue, ".bak should still be a directory")
        XCTAssertEqual(try String(contentsOf: bakDir.appendingPathComponent("keep.txt"),
                                  encoding: .utf8), "keep")
    }

    func testThemeNameCollisionThroughStyleConfigurator() {
        let app = launchApp()
        app.menuBarItems["Hexpad"].click()
        app.menuItems["Style Configurator…"].click()
        let window = app.windows["Style Configurator"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        sleep(1)

        func saveAsNew(_ name: String) {
            window.buttons["Save As New…"].click()
            let dialog = app.dialogs.firstMatch
            XCTAssertTrue(dialog.waitForExistence(timeout: 5), "name prompt should appear")
            XCTAssertTrue(dialog.textFields.firstMatch.exists)
            app.typeKey("a", modifierFlags: [.command])
            app.typeText(name)
            app.typeKey(.return, modifierFlags: [])
            sleep(2)
        }

        saveAsNew("Manual/Theme")
        saveAsNew("Manual-Theme")

        let themesDir = supportDir.appendingPathComponent("Themes")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: themesDir.path)) ?? []
        XCTAssertEqual(files.filter { $0.hasSuffix(".json") }.count, 2,
                       "both themes should exist as files")
    }
}
