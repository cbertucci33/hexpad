import XCTest

/// Perf guards for the 1.1.0 menu-validation blocker (workboard b94c68f4):
/// on large files, AX snapshots and menu opens used to run every command over
/// the whole document for validation (100% CPU, 5 GB RSS, minutes).
///
/// Thresholds are baseline-relative where XCUITest event synthesis dominates
/// (a 1 KB document's menu-open already costs ~1.7s in the harness), and
/// absolute for the AX snapshot itself. Every measurement is printed as
/// `PERF <label>: <seconds>`.
final class PerfUITests: XCTestCase {

    private struct Timings {
        let snapshot: Double
        let menu: Double
        let type: Double
        let save: Double
        let find: Double
    }

    private static var baseline: Timings?

    private var supportDir: URL!
    private var fixtureDir: URL!
    private var failures: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        supportDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("HexpadPerf-\(UUID().uuidString)", isDirectory: true)
        fixtureDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("HexpadPerfFixtures-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: supportDir)
        try? FileManager.default.removeItem(at: fixtureDir)
    }

    private func measure(_ label: String, _ body: () -> Void) -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        body()
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        print(String(format: "PERF %@: %.3fs", label, elapsed))
        return elapsed
    }

    private func note(_ passed: Bool, _ label: String, _ detail: String = "") {
        if !passed { failures.append("\(label) \(detail)") }
        print("CHECK \(passed ? "PASS" : "FAIL"): \(label) \(detail)")
    }

    /// Builds a file of roughly `bytes` from repeated Swift-ish lines with one
    /// unique marker on the first line for the find test.
    private func makeFixture(bytes: Int) throws -> (url: URL, text: String) {
        let line = "let value = computeSomething(alpha: 1, beta: 2, gamma: 3) // padding text here\n"
        let count = max(1, (bytes - 11) / line.utf8.count)
        let text = "PERFMARKER\n" + String(repeating: line, count: count)
        let url = fixtureDir.appendingPathComponent("perf-\(bytes).txt")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return (url, text)
    }

    private func launch(url: URL, size: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-nosession", url.path]
        app.launchEnvironment["HEXPAD_TEST_SUPPORT_DIR"] = supportDir.appendingPathComponent("\(size)").path
        app.launch()
        return app
    }

    private func measureAll(size: Int) throws -> Timings {
        let (url, original) = try makeFixture(bytes: size)
        let app = launch(url: url, size: size)
        guard app.windows.firstMatch.waitForExistence(timeout: 30) else {
            note(false, "window-\(size)")
            app.terminate()
            return Timings(snapshot: .infinity, menu: .infinity, type: .infinity, save: .infinity, find: .infinity)
        }
        dismissFirstRunPrompt(app)
        note(app.textViews.firstMatch.waitForExistence(timeout: 15), "editor-\(size)")

        // Full accessibility hierarchy fetch: this is what opened every menu
        // and ran the old per-item full-document command validation.
        let snapshot = measure("ax-snapshot-\(size)") { _ = try? app.snapshot() }

        let menu = measure("menu-open-\(size)") {
            app.menuBarItems["Text"].click()
            _ = app.menuItems["Uppercase"].waitForExistence(timeout: 5)
            app.typeKey(.escape, modifierFlags: [])
        }

        let editor = app.textViews.firstMatch
        editor.click()
        app.typeKey(.downArrow, modifierFlags: [.command])
        let type = measure("type-\(size)") { app.typeText("X") }
        let expectedLength = "length : \(original.utf16.count + 1)"
        let lengthValue = app.staticTexts["Length"].value as? String ?? "nil"
        note(lengthValue == expectedLength, "type-\(size)", "\(lengthValue) want \(expectedLength)")

        var saved = false
        let save = measure("save-\(size)") {
            app.typeKey("s", modifierFlags: .command)
            for _ in 0..<100 {
                if let disk = try? String(contentsOf: url, encoding: .utf8),
                   disk.utf16.count == original.utf16.count + 1 {
                    saved = true
                    break
                }
                usleep(50_000)
            }
        }
        note(saved, "save-\(size)")

        var found = false
        let find = measure("find-\(size)") {
            app.typeKey("f", modifierFlags: .command)
            let field = app.searchFields.firstMatch
            if field.waitForExistence(timeout: 5) {
                field.typeText("PERFMARKER")
                let count = app.staticTexts["Match count"]
                if count.waitForExistence(timeout: 10) {
                    found = (count.value as? String) == "1 of 1"
                }
            }
        }
        note(found, "find-\(size)")

        app.terminate()
        return Timings(snapshot: snapshot, menu: menu, type: type, save: save, find: find)
    }

    private func baseline() throws -> Timings {
        if let baseline = PerfUITests.baseline { return baseline }
        let measured = try measureAll(size: 1024)
        PerfUITests.baseline = measured
        return measured
    }

    private var snapshotLimit: Double {
        #if DEBUG
        return 4.0
        #else
        return 1.0
        #endif
    }

    private var menuSlack: Double {
        #if DEBUG
        return 8.0
        #else
        return 1.0
        #endif
    }

    private var actionLimit: Double {
        #if DEBUG
        return 15.0
        #else
        return 10.0
        #endif
    }

    private func check(size: Int) throws {
        let base = try baseline()
        let timings = try measureAll(size: size)

        note(timings.snapshot < snapshotLimit, "ax-snapshot-\(size)",
             String(format: "%.3fs limit %.1fs", timings.snapshot, snapshotLimit))

        let menuLimit = base.menu + menuSlack
        note(timings.menu < menuLimit, "menu-open-\(size)",
             String(format: "%.3fs limit %.2fs (tiny baseline %.2fs)", timings.menu, menuLimit, base.menu))

        let actionLimit = self.actionLimit
        note(timings.type < actionLimit, "type-\(size)",
             String(format: "%.3fs limit %.1fs", timings.type, actionLimit))
        note(timings.save < actionLimit, "save-\(size)",
             String(format: "%.3fs limit %.1fs", timings.save, actionLimit))
        note(timings.find < actionLimit, "find-\(size)",
             String(format: "%.3fs limit %.1fs", timings.find, actionLimit))
    }

    func testPerfOnOneMegabyteFile() throws {
        try check(size: 1_000_000)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testPerfOnTenMegabyteFile() throws {
        try check(size: 10_000_000)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }
}
