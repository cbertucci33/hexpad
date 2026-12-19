import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// D1: the session-snapshot preference gate in `HexpadAppDelegate.restoreSession()`.
/// With the preference off, a saved session is not restored; with it on, the
/// saved tabs are restored into the controller's tab store.
final class SessionSnapshotPreferenceTests: XCTestCase {

    private var sessionDir: URL!
    private var preferencesDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        sessionDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-session-snapshot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        preferencesDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-preferences-snapshot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: preferencesDir, withIntermediateDirectories: true)
        SessionStore.overrideDirectory = sessionDir
        PreferencesStore.overrideDirectory = preferencesDir
    }

    override func tearDownWithError() throws {
        SessionStore.cancelScheduledSave()
        SessionStore.overrideDirectory = nil
        PreferencesStore.overrideDirectory = nil
        if let sessionDir {
            try? FileManager.default.removeItem(at: sessionDir)
        }
        if let preferencesDir {
            try? FileManager.default.removeItem(at: preferencesDir)
        }
        try super.tearDownWithError()
    }

    private func makeController() -> (controller: MainWindowController, window: MainWindow) {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view // loadView + viewDidLoad; creates the first tab
        return (controller, window)
    }

    /// Saves one session with a single document named "saved.txt".
    private func saveSessionWithSavedTab() throws {
        let store = TabStore()
        let doc = DocumentModel(text: "saved session\n")
        doc.name = "saved.txt"
        store.addDocument(doc)
        try SessionStore.save(store)
    }

    /// Persists the snapshot preference without touching any other key.
    private func savePreferences(sessionSnapshotEnabled: Bool) throws {
        var preferences = Preferences.defaults
        preferences.sessionSnapshotEnabled = sessionSnapshotEnabled
        try PreferencesStore.save(preferences)
    }

    func testDisabledSessionSnapshotSkipsLaunchRestore() throws {
        try saveSessionWithSavedTab()
        try savePreferences(sessionSnapshotEnabled: false)

        let (controller, _) = makeController()
        let delegate = HexpadAppDelegate()
        delegate.restoreSessionForTest(into: controller)

        XCTAssertEqual(controller.tabStore.count, 1,
                       "the launch restore is skipped, so only the controller's initial tab remains")
        XCTAssertNotEqual(controller.tabStore.documents.first?.name, "saved.txt",
                           "the saved tab must not be restored")
    }

    func testEnabledSessionSnapshotRestoresTheSavedTab() throws {
        try saveSessionWithSavedTab()
        try savePreferences(sessionSnapshotEnabled: true)

        let (controller, _) = makeController()
        let delegate = HexpadAppDelegate()
        delegate.restoreSessionForTest(into: controller)

        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertEqual(controller.tabStore.documents.first?.name, "saved.txt",
                       "the saved tab is restored")
    }
}
