import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension TabBarCoverageTests {
    func testTabButtonsStayWithinBoundsAfterClipResize() throws {
        // After the enclosing clip shrinks, every button must still sit inside
        // the bar frame and reloadTabs()/fitWidthToClip must keep the bar wide
        // enough to contain them (the U3 harness invariant, now for tabs).
        let barFixture = makeBar(["a", "b", "c", "d", "e"])
        let bar = barFixture.bar
        bar.frame = NSRect(x: 0, y: 0, width: 300, height: 32) // shrink the clip
        bar.reloadTabs()

        for button in tabButtons(in: bar) {
            XCTAssertTrue(button.frame.maxX <= bar.frame.width + 0.5,
                          "tab at x \(button.frame.maxX) exceeds bar width \(bar.frame.width) after resize")
            XCTAssertTrue(button.frame.minY >= 0 && button.frame.maxY <= bar.frame.height,
                          "tab vertically out of bounds after resize")
        }
        XCTAssertGreaterThanOrEqual(bar.frame.width, 300,
                                    "bar narrowed below its clip after resize")
    }

    func testLockTabBarRefusesReorder() throws {
        let barFixture = makeBar(["a", "b", "c"])
        let bar = barFixture.bar
        let store = barFixture.store
        bar.lockTabBar = true
        var changes = 0
        bar.onChange = { changes += 1 }

        bar.beginDragPreview(from: 0)
        bar.previewDrag(to: 2)
        bar.commitDragPreview()

        XCTAssertEqual(store.documents.map(\.text), ["a", "b", "c"],
                       "a locked bar cannot start or commit a preview")
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(tabButtons(in: bar).map(\.frame.minX), [0, 142, 284])
    }

    /// P-05: `moveTab` is the single reorder entry point, so it owns the lock
    /// check. A direct call from a menu command must be a no-op while locked
    /// even though it never goes through the drag preview.
    func testLockedBarRefusesDirectMoveTab() throws {
        let barFixture = makeBar(["a", "b", "c"])
        let bar = barFixture.bar
        let store = barFixture.store
        let docs = barFixture.docs
        bar.lockTabBar = true
        var notifications = 0
        var changes = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil, queue: nil
        ) { _ in notifications += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        bar.onChange = { changes += 1 }

        bar.moveTab(from: 0, to: 2)

        XCTAssertEqual(store.documents.map(\.text), ["a", "b", "c"],
                       "a locked bar refuses a direct reorder")
        XCTAssertEqual(store.selectedIndex, 0)
        XCTAssertTrue(store.selectedDocument === docs[0])
        XCTAssertEqual(notifications, 0, "a refused move posts no selection notice")
        XCTAssertEqual(changes, 0, "a refused move does not rebind the editor")
    }

    func testCrossGroupTransferMovesDocumentAndRefreshesBothBars() throws {
        let sourceFixture = makeBar(["a", "b", "c"], selectedIndex: 0)
        let sourceBar = sourceFixture.bar
        let sourceStore = sourceFixture.store
        let docs = sourceFixture.docs
        let targetFixture = makeBar(["x", "y"], selectedIndex: 0)
        let targetBar = targetFixture.bar
        let targetStore = targetFixture.store
        sourceBar.siblingTabBar = targetBar
        targetBar.siblingTabBar = sourceBar

        var sourceChanges = 0
        var targetChanges = 0
        var targetFocuses = 0
        sourceBar.onChange = { sourceChanges += 1 }
        targetBar.onChange = { targetChanges += 1 }
        targetBar.onFocus = { targetFocuses += 1 }

        let moved = docs[2]
        sourceBar.transferTab(at: 2, doc: moved, to: targetBar, at: 1)

        XCTAssertEqual(sourceStore.documents.map(\.text), ["a", "b"])
        XCTAssertEqual(targetStore.documents.map(\.text), ["x", "c", "y"])
        XCTAssertTrue(targetStore.selectedDocument === moved, "the incoming tab is selected")
        XCTAssertEqual(tabButtons(in: sourceBar).count, 2)
        XCTAssertEqual(tabButtons(in: targetBar).count, 3)
        XCTAssertEqual(tabButtons(in: sourceBar).map(\.doc.text), ["a", "b"])
        XCTAssertEqual(tabButtons(in: targetBar).map(\.doc.text), ["x", "c", "y"])

        XCTAssertEqual(sourceChanges, 1, "the source pane rebinds once")
        XCTAssertEqual(targetChanges, 1, "the target pane rebinds once")
        XCTAssertEqual(targetFocuses, 1, "the drop focuses the target group")
    }

    // MARK: - 7. onChange / onFocus contract

    func testLeftClickSelectFiresFocusAndChangeExactlyOnce() throws {
        let barFixture = makeBar(["a", "b", "c"], selectedIndex: 0)
        let bar = barFixture.bar
        let store = barFixture.store
        var focuses = 0
        var changes = 0
        var notifications = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil, queue: nil
        ) { _ in notifications += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        bar.onFocus = { focuses += 1 }
        bar.onChange = { changes += 1 }

        let button = tabButtons(in: bar)[2]
        button.performClick(nil)

        XCTAssertEqual(store.selectedIndex, 2)
        XCTAssertEqual(focuses, 1, "one gesture focuses the group once")
        XCTAssertEqual(changes, 1, "one gesture rebinds once")
        XCTAssertEqual(notifications, 1)
        XCTAssertEqual(tabButtons(in: bar).map(\.isSelected), [false, false, true])
    }

    // MARK: - 8. Chrome colour refresh

    func testRefreshChromeColorsReResolvesBarAndButtonsAfterAppearanceChange() throws {
        let barFixture = makeBar(["a", "b"])
        let bar = barFixture.bar
        window.contentView?.addSubview(bar)
        bar.frame = NSRect(x: 0, y: 0, width: 400, height: 32)
        let buttons = tabButtons(in: bar)

        func expected(_ color: NSColor, _ name: NSAppearance.Name) -> CGColor? {
            guard let appearance = NSAppearance(named: name) else { return nil }
            var resolved = color.cgColor
            appearance.performAsCurrentDrawingAppearance { resolved = color.cgColor }
            return resolved
        }

        window.appearance = NSAppearance(named: .aqua)
        bar.refreshChromeColors()
        buttons.forEach { $0.refreshChromeColors() }
        let lightBar = bar.layer?.backgroundColor
        // buttons[0] is the selected tab (accent background); buttons[1] is the
        // unselected one that must track the plain control background.
        let unselected = buttons[1]
        let lightButton = unselected.layer?.backgroundColor
        XCTAssertEqual(lightBar, expected(.controlBackgroundColor, .aqua))
        XCTAssertEqual(lightButton, expected(.controlBackgroundColor, .aqua))

        window.appearance = NSAppearance(named: .darkAqua)
        // The bar propagates the appearance change to its buttons, so calling
        // only the bar's hook must re-resolve the whole strip.
        bar.viewDidChangeEffectiveAppearance()
        XCTAssertNotEqual(bar.layer?.backgroundColor, lightBar)
        XCTAssertEqual(bar.layer?.backgroundColor, expected(.controlBackgroundColor, .darkAqua))
        XCTAssertNotEqual(unselected.layer?.backgroundColor, lightButton)
        XCTAssertEqual(unselected.layer?.backgroundColor,
                       expected(.controlBackgroundColor, .darkAqua))

        // A selected tab resolves its own accent background, not the plain one.
        let selected = buttons[0]
        selected.isSelected = true
        selected.refreshChromeColors()
        XCTAssertEqual(selected.layer?.backgroundColor,
                       expected(.selectedContentBackgroundColor, .darkAqua))
    }
}
