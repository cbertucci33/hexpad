import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// Language menu ordering and current-language marker, plus the Show Fonts
/// move out of the removed one-item Format menu.
final class LanguageMenuOrderTests: XCTestCase {

    private func makeController() -> MainWindowController {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view
        return controller
    }

    func testLanguageMenuPlainTextFirstThenAlphabetical() throws {
        let delegate = HexpadAppDelegate()
        let menu = delegate.makeLanguageMenu()
        let titles = menu.items
            .filter { $0.action == #selector(HexpadAppDelegate.setLanguage(_:)) }
            .map(\.title)
        let expectedRest = Language.allCases
            .filter { $0 != .plain }
            .map(\.rawValue)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        XCTAssertEqual(titles, ["Plain Text"] + expectedRest)
        // Tags must keep pointing into Language.allCases so setLanguage works.
        let python = try XCTUnwrap(menu.items.first {
            $0.action == #selector(HexpadAppDelegate.setLanguage(_:)) && $0.tag == 0
        })
        XCTAssertEqual(python.title, "Plain Text")
    }

    func testCurrentLanguageGetsDotPrefix() throws {
        let delegate = HexpadAppDelegate()
        let controller = makeController()
        delegate.activeControllerOverride = controller
        let menu = delegate.makeLanguageMenu()
        delegate.menuNeedsUpdate(menu)

        XCTAssertEqual(menu.items.first { $0.tag == 0 }?.title, "• Plain Text")
        controller.setLanguage(.python)
        delegate.menuNeedsUpdate(menu)
        let python = menu.items.first { $0.title.hasSuffix("Python") }
        XCTAssertEqual(python?.title, "• Python")
        XCTAssertEqual(menu.items.first { $0.tag == 0 }?.title, "Plain Text")
    }

    func testFormatMenuGoneAndShowFontsInViewMenu() throws {
        let delegate = HexpadAppDelegate()
        let main = delegate.buildMainMenu()
        XCTAssertNil(main.item(withTitle: "Format"))
        let view = try XCTUnwrap(main.item(withTitle: "View")?.submenu)
        let fonts = try XCTUnwrap(view.item(withTitle: "Show Fonts"))
        XCTAssertEqual(fonts.action, #selector(NSFontManager.orderFrontFontPanel(_:)))
        XCTAssertTrue(fonts.target === NSFontManager.shared)
        XCTAssertEqual(fonts.keyEquivalent, "t")
        XCTAssertEqual(fonts.keyEquivalentModifierMask, [.command, .shift])
    }
}
