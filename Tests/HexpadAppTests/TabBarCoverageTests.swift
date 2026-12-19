import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// AppKit-level coverage for tab-bar state that the mouse/tooltip/context-menu
/// test files do not assert: `reloadTabs()` bookkeeping, the drag-reorder state
/// machine, cross-group transfer and the per-pane callback contract. Setup
/// mirrors `TabBarMouseTests` / `CloseButtonPreferenceTests`: a real `TabStore`,
/// a framed `TabBarView`, then `reloadTabs()`.
final class TabBarCoverageTests: XCTestCase {

    var window: NSWindow!

    override func setUp() {
        super.setUp()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400),
                          styleMask: [.titled],
                          backing: .buffered,
                          defer: false)
    }

    override func tearDown() {
        window = nil
        super.tearDown()
    }

    // MARK: - Fixtures

    struct BarFixture {
        let bar: TabBarView
        let store: TabStore
        let docs: [DocumentModel]
    }

    func makeBar(_ names: [String], selectedIndex: Int = 0) -> BarFixture {
        let store = TabStore()
        let docs = names.map { name -> DocumentModel in
            let doc = DocumentModel(text: name)
            doc.name = name
            store.addDocument(doc)
            return doc
        }
        store.selectedIndex = selectedIndex
        let bar = TabBarView(tabStore: store)
        bar.frame = NSRect(x: 0, y: 0, width: 800, height: 32)
        bar.reloadTabs()
        return BarFixture(bar: bar, store: store, docs: docs)
    }

    func tabButtons(in bar: TabBarView) -> [TabButton] {
        bar.subviews.compactMap { $0 as? TabButton }
    }

    func titleLabel(in button: TabButton) throws -> NSTextField {
        try XCTUnwrap(button.subviews.compactMap { $0 as? NSTextField }.first,
                      "the tab's title label is missing")
    }

    /// The dirty dot is the only plain NSView subview (title is an NSTextField,
    /// × is an NSButton), so it can be located without exposing private API.
    func dirtyIndicator(in button: TabButton) throws -> NSView {
        try XCTUnwrap(button.subviews.first {
            !($0 is NSTextField) && !($0 is NSButton)
        }, "the tab's dirty indicator is missing")
    }

    // MARK: - 5. reloadTabs() bookkeeping

    func testReloadTabsTracksStoreCountIndicesAndSelection() throws {
        let fixture = makeBar(["a", "b", "c"], selectedIndex: 1)
        let bar = fixture.bar
        let store = fixture.store
        var buttons = tabButtons(in: bar)
        XCTAssertEqual(buttons.map(\.index), [0, 1, 2])
        XCTAssertEqual(buttons.map(\.frame.minX), [0, 142, 284])
        XCTAssertEqual(buttons.map(\.isSelected), [false, true, false])

        // A fourth document adds exactly one button; removing one drops it.
        store.addDocument(DocumentModel(text: "d"))
        bar.reloadTabs()
        buttons = tabButtons(in: bar)
        XCTAssertEqual(buttons.count, 4)
        XCTAssertEqual(buttons.last?.index, 3)

        store.removeDocument(at: 0)
        bar.reloadTabs()
        buttons = tabButtons(in: bar)
        XCTAssertEqual(buttons.count, 3)
        XCTAssertEqual(buttons.map(\.doc.text), ["b", "c", "d"])
    }

    func testSelectedIndexNotificationRefreshesButtonsWithoutReload() throws {
        let fixture = makeBar(["a", "b", "c"], selectedIndex: 0)
        let bar = fixture.bar
        let store = fixture.store
        let buttons = tabButtons(in: bar)

        store.selectedIndex = 2
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"),
                                        object: nil)

        XCTAssertEqual(buttons.map(\.isSelected), [false, false, true])
        XCTAssertEqual(tabButtons(in: bar).map(\.isSelected), [false, false, true],
                       "selection follows the notification without rebuilding views")
    }

    func testDirtyIndicatorTracksUnsavedChangesPerDocument() throws {
        let fixture = makeBar(["clean", "dirty", "clean"])
        let bar = fixture.bar
        let docs = fixture.docs
        docs[1].setModified(true)
        bar.reloadTabs() // indicators are built from unsavedChanges
        let buttons = tabButtons(in: bar)
        XCTAssertTrue(try dirtyIndicator(in: buttons[0]).isHidden)
        XCTAssertFalse(try dirtyIndicator(in: buttons[1]).isHidden)
        XCTAssertTrue(try dirtyIndicator(in: buttons[2]).isHidden)

        // Live typing path: the document posts, the bar updates dots in place.
        docs[0].setModified(true)
        NotificationCenter.default.post(name: NSNotification.Name("DocumentModifiedDidChange"),
                                        object: nil)
        XCTAssertFalse(try dirtyIndicator(in: buttons[0]).isHidden)

        bar.updateDirtyIndicators()
        XCTAssertFalse(try dirtyIndicator(in: buttons[0]).isHidden,
                       "an explicit refresh agrees with the notification path")

        docs[0].setModified(false)
        bar.updateDirtyIndicators()
        XCTAssertTrue(try dirtyIndicator(in: buttons[0]).isHidden,
                      "clearing the dirty bit hides the dot")
    }

    func testMaxTabLabelLengthTruncatesAndZeroMeansUnlimited() throws {
        let fixture = makeBar(["report.txt"])
        let bar = fixture.bar
        let button = try XCTUnwrap(tabButtons(in: bar).first)

        XCTAssertEqual(try titleLabel(in: button).stringValue, "report.txt",
                       "0 is unlimited by default")

        bar.maxTabLabelLength = 5
        bar.reloadTabs()
        XCTAssertEqual(try titleLabel(in: try XCTUnwrap(tabButtons(in: bar).first)).stringValue,
                       "repo…", "the limit counts Characters and appends one ellipsis")

        bar.maxTabLabelLength = 1
        bar.reloadTabs()
        XCTAssertEqual(try titleLabel(in: try XCTUnwrap(tabButtons(in: bar).first)).stringValue, "…")

        bar.maxTabLabelLength = 10 // exact fit: no ellipsis
        bar.reloadTabs()
        XCTAssertEqual(try titleLabel(in: try XCTUnwrap(tabButtons(in: bar).first)).stringValue,
                       "report.txt")

        bar.maxTabLabelLength = 0 // back to unlimited
        bar.reloadTabs()
        XCTAssertEqual(try titleLabel(in: try XCTUnwrap(tabButtons(in: bar).first)).stringValue,
                       "report.txt")
    }

    // MARK: - 6. Drag-reorder state machine

    func testPreviewReSlotsButtonsButDoesNotMutateStoreUntilCommit() throws {
        let fixture = makeBar(["a", "b", "c"])
        let bar = fixture.bar
        let store = fixture.store
        let docs = fixture.docs
        var focusCount = 0
        var changeCount = 0
        bar.onFocus = { focusCount += 1 }
        bar.onChange = { changeCount += 1 }

        bar.beginDragPreview(from: 0)
        bar.previewDrag(to: 1)
        bar.previewDrag(to: 2)

        XCTAssertEqual(store.documents.map(\.text), ["a", "b", "c"],
                       "the preview never touches the store")
        XCTAssertTrue(store.documents[0] === docs[0])
        XCTAssertEqual(changeCount, 0, "no rebind per dragged slot")
        XCTAssertEqual(focusCount, 0, "a same-bar drag does not change the focused group")

        // Visual feedback is a frame change only; the buttons keep their
        // original indices until reloadTabs() runs on commit.
        let buttons = tabButtons(in: bar)
        XCTAssertEqual(buttons.map(\.index), [0, 1, 2])
        XCTAssertEqual(buttons[0].frame.minX, 284, "the dragged tab is previewed in slot 2")
        XCTAssertEqual(buttons[1].frame.minX, 0)
        XCTAssertEqual(buttons[2].frame.minX, 142)

        bar.commitDragPreview()
        XCTAssertEqual(store.documents.map(\.text), ["b", "c", "a"])
        XCTAssertEqual(tabButtons(in: bar).map(\.index), [0, 1, 2])
        XCTAssertEqual(tabButtons(in: bar)[2].frame.minX, 284)
    }

    func testReorderCommitKeepsTheSelectedDocumentSelected() throws {
        let fixture = makeBar(["a", "b", "c", "d"], selectedIndex: 2)
        let bar = fixture.bar
        let store = fixture.store
        let docs = fixture.docs
        XCTAssertTrue(store.selectedDocument === docs[2], "c starts selected")

        // Drag the selected tab toward the front. Reordering is window chrome:
        // it must follow the document, not leave the index pointing at a
        // different tab.
        bar.beginDragPreview(from: 2)
        bar.previewDrag(to: 0)
        bar.commitDragPreview()

        XCTAssertEqual(store.documents.map(\.text), ["c", "a", "b", "d"])
        XCTAssertTrue(store.selectedDocument === docs[2], "c is still the selected document")
        XCTAssertEqual(store.selectedIndex, 0)
        XCTAssertTrue(tabButtons(in: bar)[0].isSelected)
    }

    func testReorderCommitPostsExactlyOneNotificationAndChangeCallback() throws {
        let fixture = makeBar(["a", "b", "c"])
        let bar = fixture.bar
        var notifications = 0
        var changes = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil, queue: nil
        ) { _ in notifications += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        bar.onChange = { changes += 1 }

        bar.beginDragPreview(from: 0)
        bar.previewDrag(to: 2)
        XCTAssertEqual(notifications, 0)

        bar.commitDragPreview()
        XCTAssertEqual(notifications, 1, "one notification for the whole reorder")
        XCTAssertEqual(changes, 1, "one controller rebind for the whole reorder")
    }

    func testDragThatEndsWhereItStartedLeavesStoreAndCallbacksAlone() throws {
        let fixture = makeBar(["a", "b", "c"])
        let bar = fixture.bar
        let store = fixture.store
        var changes = 0
        bar.onChange = { changes += 1 }

        bar.beginDragPreview(from: 1)
        bar.previewDrag(to: 2)
        bar.previewDrag(to: 1) // dragged back to its original slot
        bar.commitDragPreview()

        XCTAssertEqual(store.documents.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(changes, 0, "a no-op drag does not notify")
    }

    // MARK: - 9. Width/resize invariants (U3: fitWidthToClip + post-resize bounds)

    func testFitWidthToClipNeverNarrowsBelowClipWidth() throws {
        // The bar must fill the clip even when three narrow tabs (3 × 142 - 2
        // = 424pt) are narrower than the clip (800pt): a bar narrower than its
        // clip leaves a dead zone where clicks fall through to nothing.
        let barFixture = makeBar(["a", "b", "c"])
        let bar = barFixture.bar
        bar.fitWidthToClip()
        XCTAssertGreaterThanOrEqual(bar.frame.width, 800,
                                    "bar width \(bar.frame.width) fell below the 800pt clip")

        // And when many tabs exceed the clip, the width covers all of them:
        let wideFixture = makeBar(Array(repeating: "doc", count: 10))
        let wide = wideFixture.bar
        wide.fitWidthToClip()
        XCTAssertEqual(wide.frame.width, 10 * (140 + 2) - 2,
                       "total-tabs width must be exactly 10 × 142 − 2 = 1418pt")
    }
}
