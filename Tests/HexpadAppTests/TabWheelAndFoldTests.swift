import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

final class TabWheelAndFoldTests: XCTestCase {

    private func makeBar(tabCount: Int = 3) -> (bar: TabBarView, store: TabStore) {
        let store = TabStore()
        for index in 0..<tabCount {
            store.addDocument(DocumentModel(text: "tab\(index)"))
        }
        store.selectedIndex = 0
        let bar = TabBarView(tabStore: store)
        bar.frame = NSRect(x: 0, y: 0, width: 600, height: 32)
        bar.reloadTabs()
        return (bar, store)
    }

    private func scrollEvent(deltaY: CGFloat, modifiers: NSEvent.ModifierFlags) -> NSEvent {
        let cgEvent = CGEvent(scrollWheelEvent2Source: nil,
                         units: .pixel,
                         wheelCount: 1,
                         wheel1: Int32(deltaY > 0 ? 10 : -10),
                         wheel2: 0,
                         wheel3: 0)!
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        cgEvent.flags = flags
        return NSEvent(cgEvent: cgEvent)!
    }

    func testCmdWheelSwitchesTabWithWrap() {
        let (bar, store) = makeBar(tabCount: 3)
        XCTAssertEqual(store.selectedIndex, 0)

        bar.scrollWheel(with: scrollEvent(deltaY: 1, modifiers: .command))
        XCTAssertEqual(store.selectedIndex, 1)

        bar.scrollWheel(with: scrollEvent(deltaY: 1, modifiers: .command))
        XCTAssertEqual(store.selectedIndex, 2)

        bar.scrollWheel(with: scrollEvent(deltaY: 1, modifiers: .command))
        XCTAssertEqual(store.selectedIndex, 0)

        bar.scrollWheel(with: scrollEvent(deltaY: -1, modifiers: .command))
        XCTAssertEqual(store.selectedIndex, 2)
    }

    func testOptionWheelMovesActiveTabWithoutWrap() {
        let (bar, store) = makeBar(tabCount: 3)
        store.selectedIndex = 1
        bar.reloadTabs()

        bar.scrollWheel(with: scrollEvent(deltaY: 1, modifiers: .option))
        XCTAssertEqual(store.selectedIndex, 2)
        XCTAssertEqual(store.documents.map(\.text), ["tab0", "tab2", "tab1"])

        bar.scrollWheel(with: scrollEvent(deltaY: 1, modifiers: .option))
        XCTAssertEqual(store.selectedIndex, 2)
        XCTAssertEqual(store.documents.map(\.text), ["tab0", "tab2", "tab1"])

        bar.scrollWheel(with: scrollEvent(deltaY: -1, modifiers: .option))
        XCTAssertEqual(store.selectedIndex, 1)
        XCTAssertEqual(store.documents.map(\.text), ["tab0", "tab1", "tab2"])
    }

    func testPlainWheelDoesNotChangeSelection() {
        let (bar, store) = makeBar(tabCount: 3)
        store.selectedIndex = 1
        bar.reloadTabs()
        let before = store.selectedIndex

        bar.scrollWheel(with: scrollEvent(deltaY: 5, modifiers: []))
        XCTAssertEqual(store.selectedIndex, before)

        bar.scrollWheel(with: scrollEvent(deltaY: -5, modifiers: []))
        XCTAssertEqual(store.selectedIndex, before)
    }

    private let nestedText = "func f() {\n    if true {\n        let x = 1\n    }\n    let y = 2\n}\n"

    private func makeEditor(_ text: String) -> (editor: EditorContainer, document: DocumentModel) {
        let document = DocumentModel(text: text)
        document.setLanguage("Swift")
        let editor = EditorContainer()
        editor.bind(to: document)
        return (editor, document)
    }

    private func markerPoint(forLine line: Int, xPosition: CGFloat, in editor: EditorContainer) -> NSPoint? {
        let length = (editor.textView.string as NSString).length
        guard let row = LineNumberGutter.rows(in: editor.textView,
                                              characterRange: NSRange(location: 0, length: length))
            .first(where: { $0.line == line }) else { return nil }
        return NSPoint(x: xPosition,
                       y: editor.ruler.bounds.height - row.topY - row.height / 2)
    }

    func testOptionClickCollapsesSubtree() {
        let (editor, _) = makeEditor(nestedText)
        guard let point = markerPoint(forLine: 1,
                                      xPosition: LineNumberGutter.markerColumnWidth / 2,
                                      in: editor) else {
            return XCTFail("no laid-out row for line 1")
        }
        XCTAssertEqual(editor.foldModel?.collapsedRanges.count, 0)

        XCTAssertTrue(editor.ruler.handleFoldMarkerClick(at: point, modifierFlags: .option))
        XCTAssertGreaterThan(editor.foldModel?.collapsedRanges.count ?? 0, 1)
    }

    func testShiftClickExpandsSubtree() {
        let (editor, _) = makeEditor(nestedText)
        guard let point = markerPoint(forLine: 1,
                                      xPosition: LineNumberGutter.markerColumnWidth / 2,
                                      in: editor) else {
            return XCTFail("no laid-out row for line 1")
        }
        _ = editor.collapseFoldSubtree(atLine: 1)
        XCTAssertGreaterThan(editor.foldModel?.collapsedRanges.count ?? 0, 0)

        XCTAssertTrue(editor.ruler.handleFoldMarkerClick(at: point, modifierFlags: .shift))
        XCTAssertEqual(editor.foldModel?.collapsedRanges.count, 0)
    }

    func testPlainClickStillTogglesSingleFold() {
        let (editor, _) = makeEditor(nestedText)
        guard let point = markerPoint(forLine: 1,
                                      xPosition: LineNumberGutter.markerColumnWidth / 2,
                                      in: editor) else {
            return XCTFail("no laid-out row for line 1")
        }
        XCTAssertTrue(editor.ruler.handleFoldMarkerClick(at: point))
        XCTAssertEqual(editor.foldModel?.collapsedRanges.count, 1)
    }

    func testNoMenuKeyEquivalentCollidesWithStandardChords() {
        let menu = HexpadAppDelegate().buildMainMenu()
        let allItems = flattenedMenuItems(in: menu)

        for item in allItems {
            assertStandardChordIfNeeded(for: item)
        }
    }

    private func flattenedMenuItems(in menu: NSMenu) -> [NSMenuItem] {
        var result: [NSMenuItem] = []
        for top in menu.items {
            guard let submenu = top.submenu else { continue }
            appendMenuItems(from: submenu, into: &result)
        }
        return result
    }

    private func appendMenuItems(from menu: NSMenu, into result: inout [NSMenuItem]) {
        for item in menu.items {
            result.append(item)
            if let submenu = item.submenu {
                appendMenuItems(from: submenu, into: &result)
            }
        }
    }

    private func assertStandardChordIfNeeded(for item: NSMenuItem) {
        let key = item.keyEquivalent.lowercased()
        guard ["h", "m", "g"].contains(key) else { return }
        let mask = item.keyEquivalentModifierMask
        guard mask.contains(.command) else { return }
        if key == "g" && mask == [.command, .shift] { return }
        guard mask == [.command] else { return }

        let actionName = (item.action?.description ?? "").lowercased()
        let allowed = isAllowedStandardAction(actionName: actionName, key: key)
        XCTAssertTrue(
            allowed,
            "menu item '\(item.title)' uses cmd+\(key) but is not the standard command"
        )
    }

    private func isAllowedStandardAction(actionName: String, key: String) -> Bool {
        switch key {
        case "h":
            return actionName.contains("hide")
        case "m":
            return actionName.contains("miniaturize")
        case "g":
            return actionName.contains("findnext")
        default:
            return false
        }
    }
}
