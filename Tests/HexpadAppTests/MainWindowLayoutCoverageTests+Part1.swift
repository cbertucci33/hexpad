import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension MainWindowLayoutCoverageTests {
    func testFocusGroupSwapsFocusMathReferencesConsistently() throws {
        let (controller, _) = makeController()
        let primary = controller.allPanes[0]
        let findBar = try XCTUnwrap(controller.findBar)

        // Before the split, every focus-following reference points at group 1.
        XCTAssertEqual(controller.focusedGroup, .primary)
        assertSameObject(controller.tabStore, primary.tabStore)
        assertSameObject(findBar.tabStoreRef, primary.tabStore)
        assertSameObject(findBar.editorRef, primary.editor)
        assertSameObject(controller.incrementalSearchBar?.editorRef, primary.editor)

        controller.openSplitView()
        XCTAssertTrue(controller.isSplitViewOpen)
        let secondary = try secondaryPane(of: controller)

        // Focusing the secondary group swaps the focus-following references.
        controller.focusGroup(.secondary)
        XCTAssertEqual(controller.focusedGroup, .secondary)
        assertSameObject(controller.tabStore, secondary.tabStore)
        assertSameObject(findBar.tabStoreRef, secondary.tabStore)
        assertSameObject(findBar.editorRef, secondary.editor)
        assertSameObject(controller.incrementalSearchBar?.editorRef, secondary.editor)
        // Status bar chrome is window-level and stays visible during focus moves.
        XCTAssertNotNil(controller.statusBar)

        // Focusing back swaps them all back.
        controller.focusGroup(.primary)
        XCTAssertEqual(controller.focusedGroup, .primary)
        assertSameObject(controller.tabStore, primary.tabStore)
        assertSameObject(findBar.editorRef, primary.editor)
        assertSameObject(controller.incrementalSearchBar?.editorRef, primary.editor)
    }

    func testClickingTabInUnfocusedGroupFocusesThatGroup() throws {
        let (controller, _) = makeController()
        controller.openSplitView()
        let secondary = try secondaryPane(of: controller)
        XCTAssertEqual(controller.focusedGroup, .primary)

        // The TabBarView seam a tab click funnels through (selectTab calls
        // onFocus?() first): clicking a tab in the unfocused group focuses it.
        secondary.tabBar.onFocus?()
        XCTAssertEqual(controller.focusedGroup, .secondary)
        assertSameObject(controller.tabStore, secondary.tabStore)
        assertSameObject(controller.findBar?.tabStoreRef, secondary.tabStore)
        assertSameObject(controller.findBar?.editorRef, secondary.editor)
    }

    func testAddNewTabLandsInFocusedGroup() throws {
        let (controller, _) = makeController()
        controller.openSplitView()
        let primary = controller.allPanes[0]
        let secondary = try secondaryPane(of: controller)
        XCTAssertEqual(primary.tabStore.count, 1)
        XCTAssertEqual(secondary.tabStore.count, 0)

        controller.focusGroup(.secondary)
        controller.addNewTab()
        XCTAssertEqual(secondary.tabStore.count, 1)
        XCTAssertEqual(primary.tabStore.count, 1, "the new tab must not leak into group 1")
        assertSameObject(controller.tabStore, secondary.tabStore)
        XCTAssertEqual(secondary.tabStore.selectedIndex, 0)
    }

    func testMoveToOtherViewFocusesReceivingGroup() throws {
        let (controller, _) = makeController()
        controller.openSplitView()
        XCTAssertTrue(controller.canMoveToOtherView())
        let primary = controller.allPanes[0]
        let secondary = try secondaryPane(of: controller)
        XCTAssertEqual(primary.tabStore.count, 1)

        controller.moveToOtherView(nil)
        XCTAssertEqual(controller.focusedGroup, .secondary)
        XCTAssertEqual(primary.tabStore.count, 0)
        XCTAssertEqual(secondary.tabStore.count, 1)
        assertSameObject(controller.tabStore, secondary.tabStore)
        XCTAssertNotNil(controller.tabStore.selectedDocument)
    }

    // MARK: - Split open/close state

    func testOpenSplitViewStartsGroup2Empty() throws {
        let (controller, _) = makeController()
        controller.openSplitView()
        XCTAssertTrue(controller.isSplitViewOpen)
        XCTAssertEqual(controller.allPanes.count, 2)
        let secondary = try secondaryPane(of: controller)
        XCTAssertTrue(secondary.tabStore.isEmpty)
        XCTAssertEqual(controller.allPanes[0].tabStore.count, 1,
                       "opening the split leaves group 1 untouched")
    }

    func testCloseSplitViewReturnsTabsToGroup1AndPreservesSelection() throws {
        let (controller, _) = makeController()
        // Build three tabs in group 1 and select the middle one.
        controller.addNewTab()
        controller.addNewTab()
        XCTAssertEqual(controller.allPanes[0].tabStore.count, 3)
        controller.tabStore.selectDocument(at: 1)
        let selectedBefore = try XCTUnwrap(controller.tabStore.selectedDocument)

        controller.openSplitView()
        controller.focusGroup(.secondary)
        controller.addNewTab() // a tab lands in group 2 before the close

        controller.closeSplitView()
        XCTAssertFalse(controller.isSplitViewOpen)
        XCTAssertEqual(controller.allPanes.count, 1)
        XCTAssertEqual(controller.focusedGroup, .primary)

        let primary = controller.allPanes[0]
        XCTAssertEqual(primary.tabStore.count, 4, "group 2's tabs come back to group 1")
        XCTAssertEqual(primary.tabStore.selectedIndex, 1,
                       "the primary selection is preserved (min(previous, count-1) clamp)")
        assertSameObject(primary.tabStore.documents[1], selectedBefore)
    }

    func testToggleSplitViewIsIdempotent() {
        let (controller, _) = makeController()
        XCTAssertFalse(controller.isSplitViewOpen)
        controller.toggleSplitView(nil)
        XCTAssertTrue(controller.isSplitViewOpen)
        controller.toggleSplitView(nil)
        XCTAssertFalse(controller.isSplitViewOpen)
        controller.toggleSplitView(nil)
        XCTAssertTrue(controller.isSplitViewOpen)
    }

    // MARK: - Window chrome (Post-It / Distraction Free)

    func testPostItHidesSlotsAndRestoresToolbarRoundTrip() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 1200, height: 800))
        controller.viewDidLayout()
        let primary = controller.allPanes[0]
        let status = try statusBar(of: controller)
        let originalToolbar = try XCTUnwrap(window.toolbar)

        controller.togglePostIt(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .postIt)
        XCTAssertNil(window.toolbar, "the toolbar is saved and removed while in Post-It")

        // Both chrome slots collapse to zero-height reservations.
        XCTAssertTrue(primary.tabScrollView.isHidden)
        XCTAssertEqual(primary.tabScrollView.frame, .zero)
        XCTAssertTrue(status.isHidden)
        XCTAssertEqual(status.frame, .zero)

        // The editor fills the whole view.
        let bounds = controller.view.bounds
        XCTAssertEqual(primary.editor.frame.minY, 0, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.maxY, bounds.height, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.width, bounds.width, accuracy: 0.5)

        // Round trip: the same toolbar object comes back (the V19t interaction).
        controller.togglePostIt(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .normal)
        assertSameObject(window.toolbar, originalToolbar)
        XCTAssertFalse(primary.tabScrollView.isHidden)
        XCTAssertFalse(status.isHidden)
        XCTAssertEqual(status.frame.height, 22, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.minY, 22, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.maxY, controller.view.bounds.height - 32, accuracy: 0.5)
    }

    func testDistractionFreeGeometry() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 1200, height: 800))
        controller.viewDidLayout()
        let primary = controller.allPanes[0]
        let status = try statusBar(of: controller)

        controller.toggleDistractionFreeMode(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .distractionFree)

        let windowWidth = controller.view.bounds.width
        let windowHeight = controller.view.bounds.height
        let inset = floor(windowWidth * 0.15)

        // Editor-only: the chrome slots collapse to zero height.
        XCTAssertTrue(primary.tabScrollView.isHidden)
        XCTAssertEqual(primary.tabScrollView.frame, .zero)
        XCTAssertTrue(status.isHidden)
        XCTAssertEqual(status.frame, .zero)

        // The text column is inset ~15% on each side.
        XCTAssertEqual(primary.editor.frame.minX, inset, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.maxX, windowWidth - inset, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.width, windowWidth - inset * 2, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.minY, 0, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.maxY, windowHeight, accuracy: 0.5)

        // Leaving restores the normal layout.
        controller.toggleDistractionFreeMode(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .normal)
        XCTAssertFalse(primary.tabScrollView.isHidden)
        XCTAssertFalse(status.isHidden)
        XCTAssertEqual(primary.editor.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(primary.editor.frame.width, controller.view.bounds.width, accuracy: 0.5)
    }

    func testPostItAndDistractionFreeMutuallyExclude() throws {
        let (controller, window) = makeController()
        window.setContentSize(NSSize(width: 1200, height: 800))
        controller.viewDidLayout()
        let originalToolbar = try XCTUnwrap(window.toolbar)

        controller.togglePostIt(nil)
        XCTAssertEqual(controller.chromeMode, .postIt)
        XCTAssertNil(window.toolbar)

        // Entering Distraction Free first restores the outgoing Post-It chrome (V19e).
        controller.toggleDistractionFreeMode(nil)
        controller.viewDidLayout()
        XCTAssertEqual(controller.chromeMode, .distractionFree)
        assertSameObject(window.toolbar, originalToolbar)

        // Re-entering Post-It exits Distraction Free first.
        controller.togglePostIt(nil)
        XCTAssertEqual(controller.chromeMode, .postIt)
        XCTAssertNil(window.toolbar)

        // Leaving Post-It returns to normal chrome.
        controller.togglePostIt(nil)
        XCTAssertEqual(controller.chromeMode, .normal)
        assertSameObject(window.toolbar, originalToolbar)
    }
}
