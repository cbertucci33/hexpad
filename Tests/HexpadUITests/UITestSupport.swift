import XCTest

/// Dismisses Sparkle's first-run prompt when the app has no saved answer yet.
/// That dialog is the key window and disables nil-targeted menu items
/// (Function List, Document List, Fold, Split View) until it is answered.
func dismissFirstRunPrompt(_ app: XCUIApplication) {
    let startEditing = app.buttons["Start Editing"]
    if startEditing.waitForExistence(timeout: 1) { startEditing.click() }
    let updateCheck = app.buttons["Check Automatically"]
    if updateCheck.waitForExistence(timeout: 1) { updateCheck.click() }
}
