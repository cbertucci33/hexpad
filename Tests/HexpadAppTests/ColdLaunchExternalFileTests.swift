import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// Spy window that records front-order requests so the cold-launch drain can be
/// pinned to bringing the launch window forward without relying on window-server
/// visibility in a headless test host.
final class MakeKeySpyWindow: MainWindow {
    var makeKeyCalls = 0
    override func makeKeyAndOrderFront(_ sender: Any?) {
        makeKeyCalls += 1
        super.makeKeyAndOrderFront(sender)
    }
}

/// Cold-launch external-file coverage: Launch Services (`application(_:open:)`),
/// the legacy `application(_:openFile:)` door (also used for command-line file
/// arguments), and the Services pasteboard entry point all funnel through the
/// delegate's pending queue until `applicationDidFinishLaunching` drains it.
final class ColdLaunchExternalFileTests: XCTestCase {

    private var testDir: URL!
    private var fixtureURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        testDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-cold-launch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)
        fixtureURL = testDir.appendingPathComponent("fixture-\(UUID().uuidString).txt")
        try "hello cold launch\n".write(to: fixtureURL, atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        if let testDir {
            try? FileManager.default.removeItem(at: testDir)
        }
        try super.tearDownWithError()
    }

    private func makeController() -> (window: MainWindow, controller: MainWindowController) {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view
        return (window, controller)
    }

    private func makeSpyController() -> (window: MakeKeySpyWindow, controller: MainWindowController) {
        let window = MakeKeySpyWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view
        return (window, controller)
    }

    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("hexpad-test-\(UUID().uuidString)"))
    }

    // MARK: - Early delivery queues

    func testLegacyOpenFileQueuesBeforeLaunch() {
        let delegate = HexpadAppDelegate()

        XCTAssertTrue(delegate.application(NSApp, openFile: fixtureURL.path))

        XCTAssertEqual(delegate.pendingExternalURLsForTest, [fixtureURL])
        XCTAssertEqual(delegate.numberOfWindows, 0)
    }

    func testOpenURLsQueuesBeforeLaunch() {
        let delegate = HexpadAppDelegate()
        let url = URL(fileURLWithPath: fixtureURL.path)

        delegate.application(NSApp, open: [url])

        XCTAssertEqual(delegate.pendingExternalURLsForTest, [url])
    }

    func testEarlyQueueDoesNotOpenBeforeLaunch() {
        let delegate = HexpadAppDelegate()

        XCTAssertTrue(delegate.application(NSApp, openFile: fixtureURL.path))
        delegate.application(NSApp, open: [fixtureURL])

        XCTAssertEqual(delegate.numberOfWindows, 0, "no window is created before launch completes")
        XCTAssertTrue(delegate.additionalWindowControllersForTest.isEmpty)
    }

    // MARK: - Launch drain

    func testBothDoorsSameFileDrainToOneTab() {
        let delegate = HexpadAppDelegate()
        XCTAssertTrue(delegate.application(NSApp, openFile: fixtureURL.path))
        delegate.application(NSApp, open: [fixtureURL])
        XCTAssertEqual(delegate.pendingExternalURLsForTest.count, 2)

        let (_, controller) = makeController()
        // viewDidLoad seeds one untitled tab; clear it so only externally
        // opened tabs are counted.
        controller.tabStore.documents = []
        delegate.activeControllerOverride = controller
        delegate.completeLaunchForTest(into: controller)

        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertEqual(controller.tabStore.selectedDocument?.filePath?.path, fixtureURL.path)
    }

    func testDrainIsOneShot() {
        let delegate = HexpadAppDelegate()
        XCTAssertTrue(delegate.application(NSApp, openFile: fixtureURL.path))

        let (_, controller) = makeController()
        // Drop the fresh controller's untitled placeholder tab.
        controller.tabStore.documents = []
        delegate.activeControllerOverride = controller
        delegate.completeLaunchForTest(into: controller)

        XCTAssertTrue(delegate.pendingExternalURLsForTest.isEmpty)
        let countAfterLaunch = controller.tabStore.count
        XCTAssertEqual(countAfterLaunch, 1)

        delegate.drainPendingExternalURLsForTest()

        XCTAssertEqual(controller.tabStore.count, countAfterLaunch,
                       "a second drain must not open anything again")
    }

    func testDrainBeforeLaunchKeepsQueue() {
        let delegate = HexpadAppDelegate()
        let url = URL(fileURLWithPath: fixtureURL.path)
        delegate.application(NSApp, open: [url])

        delegate.drainPendingExternalURLsForTest()

        XCTAssertEqual(delegate.pendingExternalURLsForTest, [url],
                       "draining before launch must leave the queue intact")
        XCTAssertEqual(delegate.numberOfWindows, 0)
    }

    // MARK: - Services pasteboard

    func testServicesPasteboardOpensFileAfterLaunch() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        pasteboard.writeObjects([fixtureURL as NSURL])

        let delegate = HexpadAppDelegate()
        let (_, controller) = makeController()
        // Drop the fresh controller's untitled placeholder tab.
        controller.tabStore.documents = []
        delegate.activeControllerOverride = controller
        delegate.completeLaunchForTest(into: controller)

        delegate.openInHexpad(pasteboard, userData: "", error: nil)

        XCTAssertEqual(controller.tabStore.count, 1)
        XCTAssertEqual(controller.tabStore.selectedDocument?.filePath?.path, fixtureURL.path)
    }

    func testServicesLegacyPathPasteboard() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        pasteboard.setPropertyList([fixtureURL.path],
                                   forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))

        let urls = HexpadAppDelegate.fileURLs(fromServicePasteboard: pasteboard)

        XCTAssertEqual(urls, [fixtureURL])
    }

    func testServicesEmptyPasteboardSetsError() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()

        let delegate = HexpadAppDelegate()
        var error: NSString = ""
        delegate.openInHexpad(pasteboard, userData: "", error: &error)

        XCTAssertEqual(error as String, "No files to open.")
    }

    func testServicesBeforeLaunchIsQueued() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        pasteboard.writeObjects([fixtureURL as NSURL])

        let delegate = HexpadAppDelegate()
        delegate.openInHexpad(pasteboard, userData: "", error: nil)

        XCTAssertEqual(delegate.pendingExternalURLsForTest.count, 1)
        XCTAssertEqual(delegate.pendingExternalURLsForTest.first?.path, fixtureURL.path)
        XCTAssertEqual(delegate.numberOfWindows, 0)
    }

    // MARK: - Command-line / window ordering

    func testCommandLineFileUsesLegacyOpenFileDoor() {
        // AppKit delivers command-line file arguments through
        // application(_:openFile:), so exercise that door before launch.
        let delegate = HexpadAppDelegate()
        XCTAssertTrue(delegate.application(NSApp, openFile: fixtureURL.path))

        let (_, controller) = makeController()
        delegate.activeControllerOverride = controller
        delegate.completeLaunchForTest(into: controller)

        XCTAssertTrue(controller.tabStore.documents.contains { $0.filePath?.path == fixtureURL.path },
                      "the command-line file opened after drain")
    }

    func testDrainBringsLaunchWindowFront() {
        let delegate = HexpadAppDelegate()
        delegate.application(NSApp, open: [fixtureURL])

        let (window, controller) = makeSpyController()
        delegate.activeControllerOverride = controller
        delegate.completeLaunchForTest(into: controller)

        XCTAssertGreaterThanOrEqual(window.makeKeyCalls, 1,
                                    "drain must order the launch window front")
    }
}
