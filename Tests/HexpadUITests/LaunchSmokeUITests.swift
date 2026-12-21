import XCTest

final class LaunchSmokeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAppLaunchesWithAMenuBarAndWindow() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20),
                      "main window should appear")
        dismissFirstRunPrompt(app)
        XCTAssertTrue(app.menuBars.firstMatch.exists, "menu bar should exist")
    }
}
