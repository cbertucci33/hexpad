import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension PreferencesTests {
    func testResetRemovesFileAndRestoresDefaults() throws {
        var preferences = Preferences.defaults
        preferences.theme = HexpadTheme.monokai.rawValue
        try PreferencesStore.save(preferences)

        try PreferencesStore.resetToDefaults()

        XCTAssertFalse(FileManager.default.fileExists(atPath: PreferencesStore.preferencesFileURL.path))
        XCTAssertEqual(PreferencesStore.load(), Preferences.defaults)
    }

    // MARK: - Live application

    func testSystemPreferenceResolvesThroughEffectiveAppearance() throws {
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        let light = try XCTUnwrap(NSAppearance(named: .aqua))

        XCTAssertEqual(ThemePreference.system.resolvedTheme(for: dark), .dark,
                       "System under a dark appearance selects the dark palette")
        XCTAssertEqual(ThemePreference.system.resolvedTheme(for: light), .light)
    }

    func testExplicitPreferenceWinsOverAppearance() throws {
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        let light = try XCTUnwrap(NSAppearance(named: .aqua))

        XCTAssertEqual(ThemePreference.monokai.resolvedTheme(for: dark), .monokai)
        XCTAssertEqual(ThemePreference.light.resolvedTheme(for: dark), .light,
                       "an explicit Light choice ignores a dark appearance")
        XCTAssertEqual(ThemePreference.classic.resolvedTheme(for: light), .classic)
    }

    func testApplyingSystemThemeUsesTextViewAppearance() throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = "let answer = 1"
        textView.appearance = try XCTUnwrap(NSAppearance(named: .darkAqua))

        // Start from an explicitly Light-painted view so the pass has to
        // resolve the appearance and remap the token color, not just flip a
        // background property.
        let light = HexpadTheme.light.theme
        textView.backgroundColor = light.background
        let keywordRange = (textView.string as NSString).range(of: "let")
        textView.textStorage?.addAttribute(.foregroundColor,
                                           value: try XCTUnwrap(light.colors[.keyword]),
                                           range: keywordRange)

        PreferencesApplier.applyTheme(.system, to: textView)

        let dark = HexpadTheme.dark.theme
        XCTAssertTrue(PreferencesApplier.colorsMatch(try XCTUnwrap(textView.backgroundColor),
                                                      dark.background),
                      "System paints the appearance-derived background")
        let keyword = try XCTUnwrap(foregroundColor(of: textView, at: keywordRange.location))
        XCTAssertTrue(PreferencesApplier.colorsMatch(keyword,
                                                      try XCTUnwrap(dark.colors[.keyword])),
                      "System paints the dark token palette")
    }

    func testThemeChangeUpdatesEditorColors() throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = "let answer = 1 // note"

        let light = HexpadTheme.light.theme
        let monokai = HexpadTheme.monokai.theme
        textView.backgroundColor = light.background

        let keywordRange = (textView.string as NSString).range(of: "let")
        let commentRange = (textView.string as NSString).range(of: "// note")
        let lightKeyword = try XCTUnwrap(light.colors[.keyword])
        let monokaiKeyword = try XCTUnwrap(monokai.colors[.keyword])
        XCTAssertFalse(PreferencesApplier.colorsMatch(lightKeyword, monokaiKeyword),
                       "test needs visibly different keyword colors")

        textView.textStorage?.addAttribute(.foregroundColor, value: lightKeyword, range: keywordRange)
        textView.textStorage?.addAttribute(.foregroundColor,
                                           value: try XCTUnwrap(light.colors[.comment]),
                                           range: commentRange)

        PreferencesApplier.applyTheme(HexpadTheme.monokai, to: textView)

        let updatedKeyword = try XCTUnwrap(foregroundColor(of: textView, at: keywordRange.location))
        XCTAssertTrue(PreferencesApplier.colorsMatch(updatedKeyword, monokaiKeyword),
                      "keyword token adopts the Monokai palette")
        let updatedComment = try XCTUnwrap(foregroundColor(of: textView, at: commentRange.location))
        XCTAssertTrue(PreferencesApplier.colorsMatch(updatedComment,
                                                      try XCTUnwrap(monokai.colors[.comment])),
                      "comment token adopts the Monokai palette")

        XCTAssertTrue(PreferencesApplier.colorsMatch(try XCTUnwrap(textView.backgroundColor),
                                                      monokai.background))
        XCTAssertEqual(PreferencesApplier.detectedTheme(of: textView), .monokai)
    }

    func testWordWrapPreferenceIsReadAndAppliedThroughTheContainer() throws {
        var preferences = Preferences.defaults
        preferences.wordWrap = true
        try PreferencesStore.save(preferences)

        XCTAssertTrue(PreferencesStore.load().wordWrap)

        // Contract change: the container is the only wrap apply path. It maps
        // wrap to `isHorizontallyResizable` and writes through to the bound
        // document, instead of the old direct text view assignment.
        let editor = EditorContainer()
        let doc = DocumentModel(text: "")
        editor.bind(to: doc)
        editor.setWordWrapEnabled(true)
        XCTAssertFalse(editor.textView.isHorizontallyResizable)
        XCTAssertTrue(doc.wordWrapEnabled, "the container write-through persists the choice")

        editor.setWordWrapEnabled(false)
        XCTAssertTrue(editor.textView.isHorizontallyResizable)
        XCTAssertFalse(doc.wordWrapEnabled)
    }

    func testFontPreferenceResolvesMonospacedFont() {
        let font = PreferencesApplier.resolvedFont(family: "Menlo", size: 18)
        XCTAssertEqual(font.pointSize, 18)

        // A missing family still yields a usable fixed-pitch font.
        let fallback = PreferencesApplier.resolvedFont(family: "Not An Installed Font", size: 11)
        XCTAssertEqual(fallback.pointSize, 11)
        XCTAssertTrue(NSFontManager.shared.traits(of: fallback).contains(.fixedPitchFontMask))
    }

    func testEditorContainerLookupFindsLiveTextView() throws {
        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view

        let editor = try XCTUnwrap(PreferencesApplier.editorContainer(in: controller.view))
        XCTAssertTrue(editor.textView === controller.editorTextView)
    }

    /// P2 contract: `.preferencesDidChange` is the single live-apply path.
    ///
    /// The notification drives font and wrap through the controller. Wrap is
    /// observable on the bound document because it can only get there via
    /// `EditorContainer.setWordWrapEnabled(_:)`, whose write-through updates
    /// `editorState`; a direct `isHorizontallyResizable` assignment (the old
    /// second path) would leave the model stale.
    func testPreferenceNotificationIsTheSingleApplyPath() throws {
        try PreferencesStore.save(.defaults)

        let window = MainWindow()
        let controller = MainWindowController(window: window)
        window.contentViewController = controller
        _ = controller.view

        let editor = try XCTUnwrap(PreferencesApplier.editorContainer(in: controller.view))
        let doc = try XCTUnwrap(controller.tabStore.selectedDocument)

        // Start from the unwrapped state the test expects to leave behind.
        editor.setWordWrapEnabled(false)
        XCTAssertTrue(editor.textView.isHorizontallyResizable)
        XCTAssertFalse(doc.wordWrapEnabled)

        var updated = Preferences.defaults
        updated.wordWrap = true
        updated.fontSize = 19
        NotificationCenter.default.post(name: .preferencesDidChange, object: updated)

        XCTAssertEqual(controller.preferences, updated,
                       "the controller adopts the normalized notification object, not the disk")
        XCTAssertEqual(editor.bodyFont.pointSize, 19)
        XCTAssertFalse(editor.textView.isHorizontallyResizable)
        XCTAssertTrue(doc.wordWrapEnabled,
                      "wrap reaches the model only through the container write-through")
        XCTAssertEqual(doc.editorState.wordWrapEnabled, true,
                       "editorState reflects the same write-through, not a second apply pass")
    }

    // MARK: - Window

    func testPreferencesWindowBuildsAndShows() throws {
        let controller = PreferencesWindowController()
        defer {
            controller.close()
        }

        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(window.title, "Preferences")
        XCTAssertFalse(window.isReleasedWhenClosed, "the delegate reuses this window")

        controller.showWindow(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertNotNil(window.contentView)
    }

    // MARK: - Menu integration

    func testPreferencesMenuItemUsesCommandComma() throws {
        let menu = HexpadAppDelegate().buildMainMenu()
        let appMenu = try XCTUnwrap(menu.items.first?.submenu)
        // AppKit renames the item to "Settings…" on macOS 13+, so locate the
        // standard slot by key equivalent rather than by localized title.
        let item = try XCTUnwrap(appMenu.items.first { $0.keyEquivalent == "," })

        XCTAssertEqual(item.keyEquivalentModifierMask, [.command])
        XCTAssertTrue(item.isEnabled, "Cmd+, must be reachable")
        XCTAssertNotNil(item.action)
        XCTAssertTrue(["Preferences…", "Settings…"].contains(item.title), item.title)
    }
}
