import XCTest
import AppKit
@testable import HexpadKit

final class ThemeStoreTests: XCTestCase {

    private var testDir: URL!

    override func setUpWithError() throws {
        testDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("HexpadThemeStoreTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: testDir,
                                                withIntermediateDirectories: true)
        ThemeStore.overrideDirectory = testDir
    }

    override func tearDownWithError() throws {
        ThemeStore.overrideDirectory = nil
        try? FileManager.default.removeItem(at: testDir)
    }

    private func assertSameColor(_ lhs: NSColor?, _ rhs: NSColor?) {
        XCTAssertNotNil(lhs)
        XCTAssertNotNil(rhs)
        XCTAssertEqual(lhs!.redComponent, rhs!.redComponent, accuracy: 0.01)
        XCTAssertEqual(lhs!.greenComponent, rhs!.greenComponent, accuracy: 0.01)
        XCTAssertEqual(lhs!.blueComponent, rhs!.blueComponent, accuracy: 0.01)
        XCTAssertEqual(lhs!.alphaComponent, rhs!.alphaComponent, accuracy: 0.01)
    }

    func testThemeFileRoundTripsColors() {
        let file = ThemeFile(name: "Mine", theme: HexpadTheme.dark.theme)
        let rebuilt = file.theme()
        XCTAssertNotNil(rebuilt)
        XCTAssertEqual(rebuilt?.name, "Mine")
        guard let rebuilt = rebuilt else { return }
        assertSameColor(rebuilt.background, HexpadTheme.dark.theme.background)
        assertSameColor(rebuilt.colors[.keyword], HexpadTheme.dark.theme.colors[.keyword])
    }

    func testSaveLoadAndDeleteUserTheme() {
        let file = ThemeFile(name: "CustomTheme",
                             theme: HexpadTheme.monokai.theme)
        try? ThemeStore.save(file)
        XCTAssertTrue(ThemeStore.loadUserThemes().map(\.name).contains("CustomTheme"))
        XCTAssertNotNil(ThemeStore.theme(named: "CustomTheme"))
        XCTAssertTrue(ThemeStore.delete(name: "CustomTheme"))
        XCTAssertNil(ThemeStore.theme(named: "CustomTheme"))
    }

    func testResolvedThemePrefersUserAndFallsBack() {
        let file = ThemeFile(name: "MyPalette",
                             theme: HexpadTheme.light.theme)
        _ = try? ThemeStore.save(file)
        let appearance = NSAppearance(named: .aqua)!
        XCTAssertEqual(ThemeStore.resolvedTheme(preference: "MyPalette",
                                                appearance: appearance).name,
                       "MyPalette")
        XCTAssertEqual(ThemeStore.resolvedTheme(preference: "Dark",
                                                appearance: appearance).name,
                       "Dark")
        XCTAssertEqual(ThemeStore.resolvedTheme(preference: "NoSuchTheme",
                                                appearance: appearance).name,
                       "Light")
    }
}
