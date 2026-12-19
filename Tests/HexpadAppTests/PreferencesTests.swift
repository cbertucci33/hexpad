import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// Coverage for the preferences store and the live editor application layer:
/// persistence, per-key defaults, malformed-file tolerance, theme repainting,
/// and word-wrap application.
final class PreferencesTests: XCTestCase {

    var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-preferences-tests-\(UUID().uuidString)")
        PreferencesStore.overrideDirectory = directory
    }

    override func tearDownWithError() throws {
        PreferencesStore.overrideDirectory = nil
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    func writePreferences(_ json: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: PreferencesStore.preferencesFileURL)
    }

    func foregroundColor(of textView: NSTextView, at index: Int) -> NSColor? {
        textView.textStorage?.attribute(.foregroundColor,
                                        at: index,
                                        effectiveRange: nil) as? NSColor
    }

    // MARK: - Defaults

    func testDefaultsForEveryKeyWhenFileMissing() {
        XCTAssertFalse(FileManager.default.fileExists(atPath: PreferencesStore.preferencesFileURL.path))

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded, Preferences.defaults)

        // Spell every key out so a changed default is a deliberate edit.
        XCTAssertEqual(loaded.fontFamily, "Menlo")
        XCTAssertEqual(loaded.fontSize, 13)
        XCTAssertFalse(loaded.wordWrap)
        XCTAssertTrue(loaded.autoIndent)
        XCTAssertFalse(loaded.autoCloseBrackets)
        XCTAssertFalse(loaded.minimapVisible)
        XCTAssertEqual(loaded.tabSize, 4)
        XCTAssertFalse(loaded.useTabs)
        XCTAssertEqual(loaded.theme, ThemePreference.system.rawValue)
    }

    // MARK: - Round trip

    func testSaveLoadRoundTrip() throws {
        var preferences = Preferences.defaults
        preferences.fontFamily = "Monaco"
        preferences.fontSize = 17
        preferences.wordWrap = true
        preferences.autoIndent = false
        preferences.autoCloseBrackets = true
        preferences.minimapVisible = true
        preferences.tabSize = 2
        preferences.useTabs = true
        preferences.theme = HexpadTheme.monokai.rawValue

        try PreferencesStore.save(preferences)

        XCTAssertEqual(PreferencesStore.preferencesFileURL.lastPathComponent, "preferences.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: PreferencesStore.preferencesFileURL.path))

        // A fresh load stands in for a relaunch: no in-memory state is kept.
        XCTAssertEqual(PreferencesStore.load(), preferences)
        XCTAssertEqual(PreferencesStore.load().selectedTheme, .monokai)
    }

    /// V19k-4: the tab-bar hide/lock toggles persist in preferences.json and
    /// survive a relaunch like every other key.
    func testTabBarChromePreferencesRoundTrip() throws {
        XCTAssertTrue(Preferences.defaults.showTabBar,
                      "the strip is visible by default")
        XCTAssertFalse(Preferences.defaults.lockTabBar,
                       "reordering is allowed by default")

        var preferences = Preferences.defaults
        preferences.showTabBar = false
        preferences.lockTabBar = true
        try PreferencesStore.save(preferences)

        let loaded = PreferencesStore.load()
        XCTAssertFalse(loaded.showTabBar)
        XCTAssertTrue(loaded.lockTabBar)
        XCTAssertEqual(loaded, preferences)
    }

    /// A preferences.json written before the tab-bar keys existed keeps the
    /// defaults for those keys and leaves the known keys intact.
    func testLegacyFileWithoutTabBarKeysKeepsTabBarDefaults() throws {
        try writePreferences("""
        { "fontFamily": "Menlo", "fontSize": 13 }
        """)

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded.fontFamily, "Menlo")
        XCTAssertEqual(loaded.fontSize, 13)
        XCTAssertTrue(loaded.showTabBar)
        XCTAssertFalse(loaded.lockTabBar)
    }

    func testSaveNormalizesOutOfRangeValuesBeforeWriting() throws {
        var preferences = Preferences.defaults
        preferences.fontSize = 500
        preferences.tabSize = 0

        let saved = try PreferencesStore.save(preferences)
        XCTAssertEqual(saved.fontSize, Preferences.fontSizeRange.upperBound)
        XCTAssertEqual(saved.tabSize, Preferences.tabSizeRange.lowerBound)
        XCTAssertEqual(PreferencesStore.load(), saved)
    }

    // MARK: - System theme and migration

    func testDefaultThemeIsSystem() {
        XCTAssertEqual(Preferences.defaults.themePreference, .system)
        XCTAssertNil(Preferences.defaults.selectedTheme,
                     "System has no explicit palette; it resolves from appearance")
    }

    func testExplicitLightSurvivesSaveAndReload() throws {
        var preferences = Preferences.defaults
        preferences.theme = ThemePreference.light.rawValue
        try PreferencesStore.save(preferences)

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded.themePreference, .light,
                       "a versioned save keeps an explicit Light choice")
        XCTAssertEqual(loaded.selectedTheme, .light)
    }

    func testLegacyFileWithoutThemeKeyMigratesToSystem() throws {
        try writePreferences(#"{ "wordWrap": true, "fontSize": 15 }"#)

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded.themePreference, .system)
        XCTAssertTrue(loaded.wordWrap, "other legacy keys survive the migration")
    }

    func testLegacyLightDefaultMigratesToSystem() throws {
        // The previous build always wrote "Light" because that was its default
        // and had no version marker, so Light cannot be distinguished from an
        // implicit default. It upgrades to System, which paints identically in
        // light appearance and correctly follows dark appearance.
        try writePreferences(#"{ "theme": "Light", "fontSize": 15 }"#)

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded.themePreference, .system)
        XCTAssertEqual(loaded.fontSize, 15)
    }

    func testLegacyNamedThemesArePreserved() throws {
        for legacy in [HexpadTheme.dark, .classic, .monokai] {
            try writePreferences(#"{ "theme": "\#(legacy.rawValue)" }"#)

            XCTAssertEqual(PreferencesStore.load().themePreference,
                           ThemePreference(rawValue: legacy.rawValue),
                           "an existing \(legacy.rawValue) choice is not reset to System")
        }
    }

    func testLegacyUnknownThemeMigratesToSystem() throws {
        try writePreferences(#"{ "theme": "Solarized" }"#)

        XCTAssertEqual(PreferencesStore.load().themePreference, .system,
                       "contract change: unknown themes now fall back to System, not Light")
    }

    // MARK: - Malformed files

    func testMalformedFileFallsBackToDefaults() throws {
        try writePreferences("this is not json")

        XCTAssertEqual(PreferencesStore.load(), Preferences.defaults)
    }

    func testWrongTypeForOneKeyKeepsOtherKeys() throws {
        try writePreferences("""
        {
          "fontFamily": "Menlo",
          "fontSize": "huge",
          "wordWrap": true,
          "autoIndent": false,
          "tabSize": "two",
          "theme": "Solarized"
        }
        """)

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded.fontFamily, "Menlo")
        XCTAssertEqual(loaded.fontSize, Preferences.defaults.fontSize, "unreadable size falls back")
        XCTAssertTrue(loaded.wordWrap, "valid keys survive a sibling type error")
        XCTAssertFalse(loaded.autoIndent)
        XCTAssertEqual(loaded.tabSize, Preferences.defaults.tabSize, "unreadable tab size falls back")
        XCTAssertEqual(loaded.theme, Preferences.defaults.theme, "unknown theme falls back")
        XCTAssertFalse(loaded.autoCloseBrackets, "missing key falls back")
    }

    func testMissingKeysInsideValidObjectFallBackIndividually() throws {
        try writePreferences(#"{ "wordWrap": true, "fontSize": 15 }"#)

        let loaded = PreferencesStore.load()
        XCTAssertTrue(loaded.wordWrap)
        XCTAssertEqual(loaded.fontSize, 15)
        XCTAssertEqual(loaded.fontFamily, Preferences.defaults.fontFamily)
        XCTAssertEqual(loaded.autoIndent, Preferences.defaults.autoIndent)
        XCTAssertEqual(loaded.tabSize, Preferences.defaults.tabSize)
        XCTAssertEqual(loaded.theme, Preferences.defaults.theme)
    }

    func testOutOfRangeNumbersAreClamped() throws {
        try writePreferences(#"{ "fontSize": 200, "tabSize": -5 }"#)

        let loaded = PreferencesStore.load()
        XCTAssertEqual(loaded.fontSize, Preferences.fontSizeRange.upperBound)
        XCTAssertEqual(loaded.tabSize, Preferences.tabSizeRange.lowerBound)
    }

    // MARK: - Notification

    func testSavingPostsPreferencesDidChange() throws {
        var preferences = Preferences.defaults
        preferences.wordWrap = true

        let changed = expectation(description: "preferencesDidChange posted")
        let token = NotificationCenter.default.addObserver(forName: .preferencesDidChange,
                                                           object: nil,
                                                           queue: nil) { notification in
            XCTAssertEqual(notification.object as? Preferences, preferences)
            changed.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(token) }

        try PreferencesStore.save(preferences)
        wait(for: [changed], timeout: 1)
    }
}
