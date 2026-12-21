import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

final class TestWindowShouldCloseTests: XCTestCase {

    private struct DelegateFixture {
        let delegate: HexpadAppDelegate
        let controller: MainWindowController
        let window: NSWindow
    }

    private func makeDelegateWithExtraWindow() -> DelegateFixture {
        let delegate = HexpadAppDelegate()
        delegate.newWindow()
        let controller = delegate.additionalWindowControllersForTest.first!
        let window = controller.mainWindow!
        return DelegateFixture(delegate: delegate, controller: controller, window: window)
    }

    // MARK: - Decision core (dialog-free)

    func testWindowShouldCloseResolutionNoDirtyProceeds() {
        XCTAssertTrue(HexpadAppDelegate.windowShouldCloseResolution(dirtyCount: 0,
                                                                   response: .alertThirdButtonReturn,
                                                                   saveSucceeded: false))
    }

    func testWindowShouldCloseResolutionSaveProceeds() {
        XCTAssertTrue(HexpadAppDelegate.windowShouldCloseResolution(dirtyCount: 2,
                                                                   response: .alertFirstButtonReturn,
                                                                   saveSucceeded: true))
    }

    func testWindowShouldCloseResolutionSaveFailureAborts() {
        XCTAssertFalse(HexpadAppDelegate.windowShouldCloseResolution(dirtyCount: 2,
                                                                    response: .alertFirstButtonReturn,
                                                                    saveSucceeded: false))
    }

    func testWindowShouldCloseResolutionDontSaveProceeds() {
        XCTAssertTrue(HexpadAppDelegate.windowShouldCloseResolution(dirtyCount: 2,
                                                                   response: .alertSecondButtonReturn,
                                                                   saveSucceeded: false))
    }

    func testWindowShouldCloseResolutionCancelAborts() {
        XCTAssertFalse(HexpadAppDelegate.windowShouldCloseResolution(dirtyCount: 2,
                                                                    response: .alertThirdButtonReturn,
                                                                    saveSucceeded: true))
    }

    // MARK: - windowShouldClose itself (clean window)

    func testWindowShouldCloseCleanExtraWindowReturnsTrue() {
        let fixture = makeDelegateWithExtraWindow()
        let delegate = fixture.delegate
        let window = fixture.window
        defer { delegate.closeAllAdditionalWindowsForTest() }
        XCTAssertTrue(delegate.windowShouldClose(window))
    }

    // MARK: - windowShouldClose itself (last primary window)

    func testWindowShouldCloseCleanLastPrimaryReturnsTrueAndMarksConfirmed() {
        let delegate = HexpadAppDelegate()
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        delegate.windowController = controller
        delegate.mainWindow = window

        XCTAssertTrue(delegate.windowShouldClose(window))
        XCTAssertTrue(delegate.closeConfirmedForLastWindow,
                      "a confirmed last-window close must suppress the terminate-time re-prompt")
    }
}
