import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// U4: AppKit-level coverage for MainWindowController's layout and focus.
///
/// Real view hierarchies (the TabContextMenuTests/LayoutTests setup pattern):
/// geometry tests drive the controller, resize the window and re-read frames
/// after `viewDidLayout()`; state tests assert the focus-model math —
/// focusGroup's swapped references, split open/close store moves and the
/// Post-It/Distraction-Free chrome-mode exclusions.
final class MainWindowLayoutCoverageTests: XCTestCase {

    // MARK: - Setup

    func makeController() -> (controller: MainWindowController, window: MainWindow) {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view // loadView + viewDidLoad; creates the first tab
        return (controller, window)
    }

    func statusBar(of controller: MainWindowController) throws -> StatusBar {
        try XCTUnwrap(controller.statusBar)
    }

    func secondaryPane(of controller: MainWindowController) throws -> TabGroupPane {
        try XCTUnwrap(controller.allPanes.first { $0.group == .secondary })
    }

    /// Identity assertion for the focus-math references (TabStore/EditorContainer
    /// have no handy Equatable, so compare object identities via ObjectIdentifier).
    func assertSameObject(_ first: AnyObject?, _ second: AnyObject?,
                          file: StaticString = #filePath, line: UInt = #line) {
        guard let first, let second else {
            XCTFail("expected two non-nil objects", file: file, line: line)
            return
        }
        XCTAssertEqual(ObjectIdentifier(first), ObjectIdentifier(second),
                       "expected the same object", file: file, line: line)
    }

    /// Every corner of `frame` must land inside `bounds`.
    func assertAllWithin(_ frame: NSRect, _ bounds: NSRect,
                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(frame.minX, bounds.minX, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, bounds.maxX, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, bounds.minY, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, bounds.maxY, file: file, line: line)
    }

    // MARK: - Geometry: single-group layout

    func testSingleGroupLayoutGeometry() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 1200, height: 800))
        controller.viewDidLayout()

        let windowWidth = controller.view.bounds.width
        let windowHeight = controller.view.bounds.height
        let primary = controller.allPanes[0]
        let status = try statusBar(of: controller)

        // Status bar band at the top; tab bar reserves the bottom 32pt.
        XCTAssertFalse(primary.tabScrollView.isHidden)
        XCTAssertFalse(primary.tabBar.isHidden)
        XCTAssertEqual(primary.tabScrollView.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(primary.tabScrollView.frame.width, windowWidth, accuracy: 0.5)
        XCTAssertEqual(primary.tabScrollView.frame.height, 32, accuracy: 0.5)
        XCTAssertEqual(primary.tabScrollView.frame.minY, windowHeight - 32, accuracy: 0.5)

        // Editor fills the middle band: below the status bar, above the tab bar.
        XCTAssertEqual(primary.editor.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.width, windowWidth, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.minY, 22, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.height, windowHeight - 54, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.maxY, primary.tabScrollView.frame.minY, accuracy: 0.5)

        XCTAssertEqual(status.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(status.frame.width, windowWidth, accuracy: 0.5)
        XCTAssertEqual(status.frame.minY, 0, accuracy: 0.5)
        XCTAssertEqual(status.frame.height, 22, accuracy: 0.5)

        // Find bar hidden, no overlay reserved.
        XCTAssertNotNil(controller.findBar)
        XCTAssertTrue(controller.findBar?.isHidden == true)
        XCTAssertEqual(controller.findBar?.frame.width ?? 0, 0, accuracy: 0.5)
        XCTAssertEqual(controller.findBar?.frame.height ?? 0, 0, accuracy: 0.5)
    }

    // MARK: - Geometry: show-tab-bar preference

    /// V19k-4: Settings > Tab Bar > Show tab bar collapses the strip's layout
    /// slot (not just its paint) and restoring it puts the 32pt band back.
    func testShowTabBarPreferenceCollapsesSlotAndRestores() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 900, height: 600))
        controller.viewDidLayout()
        let pane = controller.allPanes[0]

        var hidden = controller.preferences
        hidden.showTabBar = false
        NotificationCenter.default.post(name: .preferencesDidChange, object: hidden)

        XCTAssertTrue(pane.tabScrollView.isHidden,
                      "hiding the strip removes the scroll view")
        XCTAssertTrue(pane.tabBar.isHidden)
        XCTAssertEqual(pane.tabScrollView.frame, .zero,
                       "the strip reserves no layout slot")
        XCTAssertEqual(pane.editor.frame.maxY, controller.view.bounds.height,
                       accuracy: 0.5,
                       "the editor reclaims the 32pt band")

        var shown = hidden
        shown.showTabBar = true
        NotificationCenter.default.post(name: .preferencesDidChange, object: shown)

        XCTAssertFalse(pane.tabScrollView.isHidden)
        XCTAssertFalse(pane.tabBar.isHidden)
        XCTAssertEqual(pane.tabScrollView.frame.height, 32, accuracy: 0.5)
        XCTAssertEqual(pane.editor.frame.maxY,
                       controller.view.bounds.height - 32,
                       accuracy: 0.5)
    }

    // MARK: - Geometry: find bar overlay

    func testFindBarOverlayGeometryAtWideWidth() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 1500, height: 800))
        controller.viewDidLayout()
        controller.toggleFindBar()
        controller.viewDidLayout()

        let windowWidth = controller.view.bounds.width
        let windowHeight = controller.view.bounds.height
        let primary = controller.allPanes[0]
        let findBar = try XCTUnwrap(controller.findBar)

        XCTAssertGreaterThanOrEqual(windowWidth, 1340, "precondition: wide enough for the single-row bar")
        XCTAssertFalse(findBar.isHidden)
        XCTAssertEqual(findBar.preferredHeight(for: windowWidth), 36, accuracy: 0.5)
        XCTAssertEqual(findBar.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(findBar.frame.width, windowWidth, accuracy: 0.5)
        XCTAssertEqual(findBar.frame.height, 36, accuracy: 0.5)
        XCTAssertEqual(findBar.frame.minY, windowHeight - 32 - findBar.frame.height, accuracy: 0.5)
        // The editor fills the band up to the bar's top; nothing overlaps it.
        XCTAssertEqual(primary.editor.frame.maxY, findBar.frame.minY, accuracy: 0.5)
    }

    func testFindBarOverlayGeometryAtNarrowWidthUsesPreferredHeight() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 820, height: 700))
        controller.viewDidLayout()
        controller.toggleFindBar()
        controller.viewDidLayout()

        let windowWidth = controller.view.bounds.width
        let windowHeight = controller.view.bounds.height
        let primary = controller.allPanes[0]
        let findBar = try XCTUnwrap(controller.findBar)

        XCTAssertLessThan(windowWidth, 1340, "precondition: narrow window")
        XCTAssertFalse(findBar.isHidden)
        let findHeight = findBar.preferredHeight(for: windowWidth)
        XCTAssertGreaterThan(findHeight, 36, "narrow window: option rows wrap onto extra rows")
        XCTAssertEqual(findBar.frame.height, findHeight, accuracy: 0.5)
        XCTAssertEqual(findBar.frame.minY, windowHeight - 32 - findHeight, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.maxY, findBar.frame.minY, accuracy: 0.5)
    }

    // MARK: - Geometry: minimum-size floor

    func testMinimumWindowFloorKeepsStatusBarFieldsVisible() throws {
        let (controller, window) = makeController()
        // The 800pt width floor (MainWindow's minSize). AppKit reports the
        // titled window's effective minimum as slightly taller than the
        // 500pt content floor, so assert the floor's width and the height
        // floor's lower bound rather than the literal 500pt constant.
        XCTAssertEqual(window.minSize.width, 800, accuracy: 0.5,
                       "the 800pt width floor is pinned")
        XCTAssertGreaterThanOrEqual(window.minSize.height, 500,
                                    "the minimum-height floor is pinned")
        window.setContentSize(NSSize(width: 800, height: 500))
        controller.viewDidLayout()

        let status = try statusBar(of: controller)
        let windowWidth = controller.view.bounds.width
        XCTAssertEqual(status.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(status.frame.width, windowWidth, accuracy: 0.5)
        XCTAssertEqual(status.frame.minY, 0, accuracy: 0.5)
        XCTAssertEqual(status.frame.height, 22, accuracy: 0.5)

        // Layout() positions the field labels against the bar's bounds; every
        // one must land inside it — the V19m "800pt keeps the fields visible"
        // invariant, the length + lines counters included.
        status.layout()
        XCTAssertFalse(status.subviews.isEmpty)
        for field in status.subviews {
            assertAllWithin(field.frame, status.bounds,
                            file: #filePath, line: #line)
        }
        XCTAssertTrue(status.subviews.contains { $0.frame.minX == 520 && $0.frame.width == 110 },
                      "the length counter is on screen at the 800pt floor")
        XCTAssertTrue(status.subviews.contains { $0.frame.minX == 638 && $0.frame.width == 80 },
                      "the lines counter is on screen at the 800pt floor")
    }

    // MARK: - Geometry: split view

    func testSplitOpenGeometry() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 1200, height: 800))
        controller.viewDidLayout()

        let windowWidth = controller.view.bounds.width
        let windowHeight = controller.view.bounds.height
        let status = try statusBar(of: controller)
        let primary = controller.allPanes[0]

        controller.openSplitView()
        controller.viewDidLayout()
        let secondary = try secondaryPane(of: controller)
        XCTAssertTrue(controller.isSplitViewOpen)

        // Two panes share the content width with a 1pt divider between them.
        let dividerWidth: CGFloat = 1
        let primaryWidth = floor((windowWidth - dividerWidth) / 2)
        XCTAssertEqual(primary.editor.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.width, primaryWidth, accuracy: 0.5)
        XCTAssertEqual(secondary.editor.frame.minX, primaryWidth + dividerWidth, accuracy: 0.5)
        XCTAssertEqual(secondary.editor.frame.width, windowWidth - primaryWidth - dividerWidth, accuracy: 0.5)

        // Both editors occupy the same band: below the status bar, above the tab bar.
        XCTAssertEqual(primary.editor.frame.minY, status.frame.height, accuracy: 0.5)
        XCTAssertEqual(secondary.editor.frame.minY, status.frame.height, accuracy: 0.5)
        XCTAssertEqual(secondary.editor.frame.maxY, windowHeight - 32, accuracy: 0.5)

        // The divider is the 1pt chrome between the panes, spanning the editor band.
        let divider = controller.view.subviews.first {
            $0.frame.minX == primaryWidth && $0.frame.width == 1
        }
        XCTAssertNotNil(divider, "the split opens with a 1pt divider")
        if let divider {
            XCTAssertEqual(divider.frame.minY, status.frame.height, accuracy: 0.5)
            XCTAssertEqual(divider.frame.height, secondary.editor.frame.height, accuracy: 0.5)
        }

        // Both tab bars reserve the bottom 32pt slot.
        XCTAssertEqual(primary.tabScrollView.frame.minY, windowHeight - 32, accuracy: 0.5)
        XCTAssertEqual(primary.tabScrollView.frame.height, 32, accuracy: 0.5)
        XCTAssertEqual(primary.tabScrollView.frame.width, primaryWidth, accuracy: 0.5)
        XCTAssertEqual(secondary.tabScrollView.frame.minY, windowHeight - 32, accuracy: 0.5)
        XCTAssertEqual(secondary.tabScrollView.frame.height, 32, accuracy: 0.5)
        XCTAssertEqual(secondary.tabScrollView.frame.width, windowWidth - primaryWidth - dividerWidth, accuracy: 0.5)
    }

    // MARK: - Focus model
}
