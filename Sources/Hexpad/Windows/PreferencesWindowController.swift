import AppKit
import HexpadKit

extension Notification.Name {
    /// Posted after preferences are saved or reset. The notification object is
    /// the normalized ``Preferences`` value that was written, so observers can
    /// apply it without reading the file again.
    static let preferencesDidChange = Notification.Name("HexpadPreferencesDidChange")
}

// MARK: - Model

/// The user's syntax theme choice.
///
/// ``system`` follows the editor's effective light/dark appearance at apply
/// time, so switching macOS appearance repaints without rewriting the saved
/// preference. The other cases are explicit palettes and always win over the
/// appearance.
enum ThemePreference: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    case classic = "Classic"
    case monokai = "Monokai"

    /// The explicit built-in theme, or `nil` when this preference follows the
    /// system appearance.
    var explicitTheme: HexpadTheme? {
        guard self != .system else { return nil }
        return HexpadTheme(rawValue: rawValue)
    }

    /// Resolves the palette to paint for `appearance`. System is evaluated
    /// against the appearance captured at apply time; explicit choices ignore
    /// it.
    func resolvedTheme(for appearance: NSAppearance) -> HexpadTheme {
        explicitTheme
            ?? HexpadTheme(rawValue: HexpadTheme.forAppearance(appearance).name)
            ?? .light
    }
}

/// How the line containing the caret is marked. Global editor preference.
enum CurrentLineIndicator: String, CaseIterable {
    case none = "None"
    case highlight = "Highlight Background"
    case frame = "Frame"
}

/// Drawn caret shape. Global editor preference.
enum CaretStyle: String, CaseIterable {
    case line = "Line"
    case block = "Block"
}

/// User-facing editor preferences persisted in
/// `Application Support/Hexpad/preferences.json`.
///
/// Every key has a default, and decoding is per-key tolerant: a file that is
/// missing keys, stores the wrong type for one key, or names a theme that no
/// longer exists still yields a usable value for every other key. Out-of-range
/// numbers are clamped by ``normalized()``.
struct Preferences: Codable, Equatable {

    /// Bounds shared by the store and the Font pane controls.
    static let fontSizeRange: ClosedRange<CGFloat> = 8...72
    static let tabSizeRange: ClosedRange<Int> = 1...16
    /// Recent Files list cap; 0 disables the list.
    static let recentFilesMaxRange: ClosedRange<Int> = 0...100
    /// Tab caption truncation; 0 means unlimited.
    static let maxTabLabelLengthRange: ClosedRange<Int> = 0...200
    /// Word completion minimum prefix length.
    static let wordCompletionMinLengthRange: ClosedRange<Int> = 1...10
    /// Current-line frame and caret width (points/px). Clamped to 1...3.
    static let caretWidthRange: ClosedRange<Int> = 1...3
    static let currentLineFrameWidthRange: ClosedRange<Int> = 1...3
    /// Periodic backup interval in minutes. Clamped to 1...60.
    static let periodicBackupIntervalRange: ClosedRange<Int> = 1...60
    /// Line-ending styles a new document can be seeded with.
    static let eolOptions = ["LF", "CRLF", "CR"]

    /// Version 2 introduced the System theme and made explicit Light
    /// distinguishable from the old implicit Light default. Files written by
    /// the previous build have no version key and are migrated on read.
    static let currentVersion = 2

    var fontFamily: String
    var fontSize: CGFloat
    var wordWrap: Bool
    var autoIndent: Bool
    var autoCloseBrackets: Bool
    /// Whether typing `>` to finish an HTML/XML opening tag inserts the
    /// matching closing tag. Off by default; global to every pane.
    var autoCloseTags: Bool
    /// Optional custom single-character auto-close pairs, each stored as a
    /// two-character string (opener then closer), e.g. "«»". Empty disables.
    var customAutoClosePair1: String
    var customAutoClosePair2: String
    var customAutoClosePair3: String
    /// Whether spaces and tabs render as middle dots and arrows (View > Show
    /// Symbol > Show Space and Tab). Off by default; global to every pane.
    var showWhitespace: Bool
    /// Whether each line terminator renders as a boxed CR/LF/CRLF glyph. Off
    /// by default; global to every pane.
    var showEOL: Bool
    /// Whether dotted vertical indent guides render for indentation wider than
    /// one tab stop. Off by default; global to every pane.
    var showIndentGuide: Bool
    /// Whether the document map (minimap) is shown. Off by default, matching
    /// Notepad++'s opt-in Document Map. Global: every pane and every document
    /// follows this one value.
    var minimapVisible: Bool
    /// Highlights every other occurrence of the identifier at the caret.
    var smartHighlightEnabled: Bool
    /// Highlights the matching opening/closing tag name in HTML/XML.
    var matchTagHighlightEnabled: Bool
    var tabSize: Int
    var useTabs: Bool
    /// A ``ThemePreference`` raw value ("System", "Light", "Dark", "Classic",
    /// "Monokai").
    var theme: String
    /// Schema marker written with every save. It lets the decoder tell an
    /// explicit Light choice (version 2+) from the legacy Light default.
    var version: Int

    // MARK: Tab bar

    /// Whether the tab bar reserves layout space. False hides it; the tabs
    /// still exist and remain reachable through Window > Next/Previous Tab.
    var showTabBar: Bool
    /// Whether drag reordering is disabled. The tabs still select and close.
    var lockTabBar: Bool
    /// Whether a double-click on a tab closes it.
    var doubleClickTabCloses: Bool
    /// Maximum tab caption length; 0 is unlimited. Longer names are truncated
    /// with an ellipsis.
    var maxTabLabelLength: Int
    /// Which tabs reveal their close button. Defaults to ``CloseButtonVisibility/always``
    /// so existing users keep every × visible; ``.activeAndHover`` shows it only
    /// on the selected tab and on a hovered tab.
    var closeButtonVisibility: CloseButtonVisibility

    // MARK: New documents

    /// Encoding seeded into a new untitled tab ("UTF-8", "UTF-16LE", ...).
    var defaultEncoding: String
    /// Line ending seeded into a new untitled tab: `"LF"`, `"CRLF"` or `"CR"`.
    var defaultEOL: String

    // MARK: Backup / recents / navigation

    /// Whether quitting writes the tab session. Off means a relaunch starts
    /// with no restored tabs.
    var sessionSnapshotEnabled: Bool
    /// File > Open Recent cap; 0 disables the list. Clamped to 0...100.
    var recentFilesMax: Int
    /// Whether Cmd+Shift+] / [ walk tabs in most-recently-used order instead of
    /// positional order.
    var mruTabSwitching: Bool
    /// Whether saving copies the previous on-disk contents to a `.bak` file
    /// next to the destination before overwriting it.
    var backupOnSaveEnabled: Bool
    /// Whether unsaved buffers are periodically snapshotted to the backup
    /// directory.
    var periodicBackupEnabled: Bool
    /// Periodic backup interval in minutes. Clamped to 1...60.
    var periodicBackupIntervalMinutes: Int

    /// Unicode pattern used by Edit > Insert > Date Time (customized).
    var dateFormatString: String

    /// Whether typing shows word-completion suggestions from the document.
    var wordCompletionEnabled: Bool
    /// Minimum typed prefix length before suggestions appear. Clamped to 1...10.
    var wordCompletionMinLength: Int

    /// How the active line is marked (none / highlight / frame).
    var currentLineIndicator: String
    /// Frame stroke width in points when currentLineIndicator is .frame. 1...3.
    var currentLineFrameWidth: Int
    /// Drawn caret width in points. 1...3.
    var caretWidth: Int
    /// Drawn caret shape ("Line" or "Block").
    var caretStyle: String

    init(fontFamily: String = "Menlo",
         fontSize: CGFloat = 13,
         wordWrap: Bool = false,
         autoIndent: Bool = true,
         autoCloseBrackets: Bool = false,
         autoCloseTags: Bool = false,
         customAutoClosePair1: String = "",
         customAutoClosePair2: String = "",
         customAutoClosePair3: String = "",
         showWhitespace: Bool = false,
         showEOL: Bool = false,
         showIndentGuide: Bool = false,
         minimapVisible: Bool = false,
         smartHighlightEnabled: Bool = false,
         matchTagHighlightEnabled: Bool = false,
         tabSize: Int = 4,
         useTabs: Bool = false,
         theme: String = ThemePreference.system.rawValue,
         version: Int = Preferences.currentVersion,
         showTabBar: Bool = true,
         lockTabBar: Bool = false,
         doubleClickTabCloses: Bool = false,
         maxTabLabelLength: Int = 0,
         closeButtonVisibility: CloseButtonVisibility = .always,
         defaultEncoding: String = "UTF-8",
         defaultEOL: String = "LF",
         sessionSnapshotEnabled: Bool = true,
         recentFilesMax: Int = 10,
         mruTabSwitching: Bool = false,
         backupOnSaveEnabled: Bool = false,
         periodicBackupEnabled: Bool = false,
         periodicBackupIntervalMinutes: Int = 5,
         dateFormatString: String = DateTimeInsert.defaultCustomPattern,
         wordCompletionEnabled: Bool = false,
         wordCompletionMinLength: Int = 2,
         currentLineIndicator: String = CurrentLineIndicator.none.rawValue,
         currentLineFrameWidth: Int = 1,
         caretWidth: Int = 1,
         caretStyle: String = CaretStyle.line.rawValue) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.wordWrap = wordWrap
        self.autoIndent = autoIndent
        self.autoCloseBrackets = autoCloseBrackets
        self.autoCloseTags = autoCloseTags
        self.customAutoClosePair1 = customAutoClosePair1
        self.customAutoClosePair2 = customAutoClosePair2
        self.customAutoClosePair3 = customAutoClosePair3
        self.showWhitespace = showWhitespace
        self.showEOL = showEOL
        self.showIndentGuide = showIndentGuide
        self.minimapVisible = minimapVisible
        self.smartHighlightEnabled = smartHighlightEnabled
        self.matchTagHighlightEnabled = matchTagHighlightEnabled
        self.tabSize = tabSize
        self.useTabs = useTabs
        self.theme = theme
        self.version = version
        self.showTabBar = showTabBar
        self.lockTabBar = lockTabBar
        self.doubleClickTabCloses = doubleClickTabCloses
        self.maxTabLabelLength = maxTabLabelLength
        self.closeButtonVisibility = closeButtonVisibility
        self.defaultEncoding = defaultEncoding
        self.defaultEOL = defaultEOL
        self.sessionSnapshotEnabled = sessionSnapshotEnabled
        self.recentFilesMax = recentFilesMax
        self.mruTabSwitching = mruTabSwitching
        self.backupOnSaveEnabled = backupOnSaveEnabled
        self.periodicBackupEnabled = periodicBackupEnabled
        self.periodicBackupIntervalMinutes = periodicBackupIntervalMinutes
        self.dateFormatString = dateFormatString
        self.wordCompletionEnabled = wordCompletionEnabled
        self.wordCompletionMinLength = wordCompletionMinLength
        self.currentLineIndicator = currentLineIndicator
        self.currentLineFrameWidth = currentLineFrameWidth
        self.caretWidth = caretWidth
        self.caretStyle = caretStyle
    }

    /// The values a fresh install starts with. Tests compare against this, so
    /// it is the single source of truth for every key.
    static let defaults = Preferences()

    /// The theme preference, falling back to System for an unknown raw value.
    var themePreference: ThemePreference {
        ThemePreference(rawValue: theme) ?? .system
    }

    /// The explicitly selected built-in theme, or `nil` when the preference is
    /// System. Painting should resolve `themePreference` against the editor's
    /// effective appearance instead of calling this directly.
    var selectedTheme: HexpadTheme? {
        themePreference.explicitTheme
    }

    /// Clamps ranges and replaces unrepresentable values, so the store never
    /// persists a size the controls cannot show.
    func normalized() -> Preferences {
        var result = self

        if result.fontFamily.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.fontFamily = Preferences.defaults.fontFamily
        }

        let size = result.fontSize.isFinite ? result.fontSize : Preferences.defaults.fontSize
        result.fontSize = min(max(size, Preferences.fontSizeRange.lowerBound),
                              Preferences.fontSizeRange.upperBound)
        result.tabSize = min(max(result.tabSize, Preferences.tabSizeRange.lowerBound),
                             Preferences.tabSizeRange.upperBound)

        // Keep a user theme name so the Style Configurator's saved themes stay
        // selected across relaunches. Only names that are neither built-in nor
        // present on disk fall back to System.
        if ThemePreference(rawValue: result.theme) == nil,
           ThemeStore.theme(named: result.theme) == nil {
            result.theme = ThemePreference.system.rawValue
        }

        let maxLabel = min(max(result.maxTabLabelLength,
                               Preferences.maxTabLabelLengthRange.lowerBound),
                           Preferences.maxTabLabelLengthRange.upperBound)
        result.maxTabLabelLength = maxLabel
        result.recentFilesMax = min(max(result.recentFilesMax,
                                        Preferences.recentFilesMaxRange.lowerBound),
                                    Preferences.recentFilesMaxRange.upperBound)

        if result.defaultEncoding.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.defaultEncoding = Preferences.defaults.defaultEncoding
        }
        if !Preferences.eolOptions.contains(result.defaultEOL) {
            result.defaultEOL = Preferences.defaults.defaultEOL
        }
        if result.dateFormatString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.dateFormatString = Preferences.defaults.dateFormatString
        }
        result.customAutoClosePair1 = Self.normalizedPair(result.customAutoClosePair1)
        result.customAutoClosePair2 = Self.normalizedPair(result.customAutoClosePair2)
        result.customAutoClosePair3 = Self.normalizedPair(result.customAutoClosePair3)
        result.wordCompletionMinLength = min(max(result.wordCompletionMinLength,
                                                 Preferences.wordCompletionMinLengthRange.lowerBound),
                                             Preferences.wordCompletionMinLengthRange.upperBound)
        result.periodicBackupIntervalMinutes = min(max(result.periodicBackupIntervalMinutes,
                                                       Preferences.periodicBackupIntervalRange.lowerBound),
                                                   Preferences.periodicBackupIntervalRange.upperBound)
        if CurrentLineIndicator(rawValue: result.currentLineIndicator) == nil {
            result.currentLineIndicator = Preferences.defaults.currentLineIndicator
        }
        result.currentLineFrameWidth = min(max(result.currentLineFrameWidth,
                                               Preferences.currentLineFrameWidthRange.lowerBound),
                                           Preferences.currentLineFrameWidthRange.upperBound)
        result.caretWidth = min(max(result.caretWidth,
                                    Preferences.caretWidthRange.lowerBound),
                                Preferences.caretWidthRange.upperBound)
        if CaretStyle(rawValue: result.caretStyle) == nil {
            result.caretStyle = Preferences.defaults.caretStyle
        }
        result.version = Preferences.currentVersion

        return result
    }

    /// Trims surrounding whitespace and keeps at most two characters.
    private static func normalizedPair(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2))
    }

    // Per-key decoding: a type mismatch on one key must not discard the rest.
    // The synthesized decoder would throw for the whole object instead.

    enum CodingKeys: String, CodingKey {
        case fontFamily, fontSize, wordWrap, autoIndent, autoCloseBrackets
        case autoCloseTags, customAutoClosePair1, customAutoClosePair2, customAutoClosePair3
        case showWhitespace, showEOL, showIndentGuide
        case minimapVisible
        case smartHighlightEnabled, matchTagHighlightEnabled
        case tabSize, useTabs, theme, version
        case showTabBar, lockTabBar, doubleClickTabCloses, maxTabLabelLength
        case closeButtonVisibility
        case defaultEncoding, defaultEOL
        case sessionSnapshotEnabled, recentFilesMax, mruTabSwitching
        case backupOnSaveEnabled, periodicBackupEnabled, periodicBackupIntervalMinutes
        case dateFormatString
        case wordCompletionEnabled, wordCompletionMinLength
        case currentLineIndicator, currentLineFrameWidth, caretWidth, caretStyle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Preferences.defaults

        fontFamily = (try? container.decode(String.self, forKey: .fontFamily)) ?? fallback.fontFamily
        fontSize = (try? container.decode(CGFloat.self, forKey: .fontSize)) ?? fallback.fontSize
        wordWrap = (try? container.decode(Bool.self, forKey: .wordWrap)) ?? fallback.wordWrap
        autoIndent = (try? container.decode(Bool.self, forKey: .autoIndent)) ?? fallback.autoIndent
        autoCloseBrackets = (try? container.decode(Bool.self, forKey: .autoCloseBrackets))
            ?? fallback.autoCloseBrackets
        autoCloseTags = (try? container.decode(Bool.self, forKey: .autoCloseTags))
            ?? fallback.autoCloseTags
        customAutoClosePair1 = (try? container.decode(String.self, forKey: .customAutoClosePair1))
            ?? fallback.customAutoClosePair1
        customAutoClosePair2 = (try? container.decode(String.self, forKey: .customAutoClosePair2))
            ?? fallback.customAutoClosePair2
        customAutoClosePair3 = (try? container.decode(String.self, forKey: .customAutoClosePair3))
            ?? fallback.customAutoClosePair3
        showWhitespace = (try? container.decode(Bool.self, forKey: .showWhitespace))
            ?? fallback.showWhitespace
        showEOL = (try? container.decode(Bool.self, forKey: .showEOL))
            ?? fallback.showEOL
        showIndentGuide = (try? container.decode(Bool.self, forKey: .showIndentGuide))
            ?? fallback.showIndentGuide
        minimapVisible = (try? container.decode(Bool.self, forKey: .minimapVisible))
            ?? fallback.minimapVisible
        smartHighlightEnabled = (try? container.decode(Bool.self, forKey: .smartHighlightEnabled))
            ?? fallback.smartHighlightEnabled
        matchTagHighlightEnabled = (try? container.decode(Bool.self, forKey: .matchTagHighlightEnabled))
            ?? fallback.matchTagHighlightEnabled
        tabSize = (try? container.decode(Int.self, forKey: .tabSize)) ?? fallback.tabSize
        useTabs = (try? container.decode(Bool.self, forKey: .useTabs)) ?? fallback.useTabs

        // Files from before the System theme had no version key and defaulted
        // the theme to Light. Without that marker an explicit Light and the
        // implicit default are indistinguishable, so legacy Light resolves to
        // System (which paints identically in light mode) while every legacy
        // named theme other than Light is preserved exactly. New saves carry
        // version 2, so choosing Light explicitly from here on survives.
        let savedVersion = (try? container.decode(Int.self, forKey: .version)) ?? 1
        if savedVersion >= Preferences.currentVersion {
            theme = (try? container.decode(String.self, forKey: .theme)) ?? fallback.theme
        } else if let legacy = try? container.decode(String.self, forKey: .theme),
                  let named = HexpadTheme(rawValue: legacy),
                  named != .light {
            theme = named.rawValue
        } else {
            theme = ThemePreference.system.rawValue
        }
        version = Preferences.currentVersion

        showTabBar = (try? container.decode(Bool.self, forKey: .showTabBar)) ?? fallback.showTabBar
        lockTabBar = (try? container.decode(Bool.self, forKey: .lockTabBar)) ?? fallback.lockTabBar
        doubleClickTabCloses = (try? container.decode(Bool.self, forKey: .doubleClickTabCloses))
            ?? fallback.doubleClickTabCloses
        maxTabLabelLength = (try? container.decode(Int.self, forKey: .maxTabLabelLength))
            ?? fallback.maxTabLabelLength
        closeButtonVisibility = (try? container.decode(CloseButtonVisibility.self,
                                                       forKey: .closeButtonVisibility))
            ?? fallback.closeButtonVisibility
        defaultEncoding = (try? container.decode(String.self, forKey: .defaultEncoding))
            ?? fallback.defaultEncoding
        defaultEOL = (try? container.decode(String.self, forKey: .defaultEOL)) ?? fallback.defaultEOL
        sessionSnapshotEnabled = (try? container.decode(Bool.self, forKey: .sessionSnapshotEnabled))
            ?? fallback.sessionSnapshotEnabled
        recentFilesMax = (try? container.decode(Int.self, forKey: .recentFilesMax))
            ?? fallback.recentFilesMax
        mruTabSwitching = (try? container.decode(Bool.self, forKey: .mruTabSwitching))
            ?? fallback.mruTabSwitching
        backupOnSaveEnabled = (try? container.decode(Bool.self, forKey: .backupOnSaveEnabled))
            ?? fallback.backupOnSaveEnabled
        periodicBackupEnabled = (try? container.decode(Bool.self, forKey: .periodicBackupEnabled))
            ?? fallback.periodicBackupEnabled
        periodicBackupIntervalMinutes = (try? container.decode(Int.self,
                                                               forKey: .periodicBackupIntervalMinutes))
            ?? fallback.periodicBackupIntervalMinutes
        dateFormatString = (try? container.decode(String.self, forKey: .dateFormatString))
            ?? fallback.dateFormatString
        wordCompletionEnabled = (try? container.decode(Bool.self, forKey: .wordCompletionEnabled))
            ?? fallback.wordCompletionEnabled
        wordCompletionMinLength = (try? container.decode(Int.self, forKey: .wordCompletionMinLength))
            ?? fallback.wordCompletionMinLength
        currentLineIndicator = (try? container.decode(String.self, forKey: .currentLineIndicator))
            ?? fallback.currentLineIndicator
        currentLineFrameWidth = (try? container.decode(Int.self, forKey: .currentLineFrameWidth))
            ?? fallback.currentLineFrameWidth
        caretWidth = (try? container.decode(Int.self, forKey: .caretWidth))
            ?? fallback.caretWidth
        caretStyle = (try? container.decode(String.self, forKey: .caretStyle))
            ?? fallback.caretStyle

        self = normalized()
    }
}

// MARK: - Store

/// Reads and writes ``Preferences`` next to the app's session and keybinding
/// files. A missing, unreadable, or malformed file always degrades to
/// ``Preferences/defaults`` rather than failing app startup.
enum PreferencesStore {

    /// Test seam: when set, preferences.json lives here instead of Application
    /// Support. Production never sets this; tests point it at a temp dir.
    static var overrideDirectory: URL?

    private static var appSupportDir: URL {
        if let override = overrideDirectory { return override }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Hexpad")
    }

    static var preferencesFileURL: URL {
        appSupportDir.appendingPathComponent("preferences.json")
    }

    // MARK: - Loading

    /// Current preferences, or the defaults when nothing usable is on disk.
    static func load() -> Preferences {
        guard let data = try? Data(contentsOf: preferencesFileURL) else {
            return .defaults
        }
        guard let decoded = try? JSONDecoder().decode(Preferences.self, from: data) else {
            return .defaults
        }
        return decoded.normalized()
    }

    // MARK: - Saving

    /// Persists `preferences` (normalized) and posts `.preferencesDidChange`.
    @discardableResult
    static func save(_ preferences: Preferences) throws -> Preferences {
        let normalized = preferences.normalized()
        try FileManager.default.createDirectory(at: appSupportDir,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(normalized)
        try data.write(to: preferencesFileURL, options: .atomic)
        postChange(normalized)
        return normalized
    }

    /// Reads the current file, applies one mutation, writes it back. Panes use
    /// this so changing one control never clobbers a concurrent change to
    /// another key.
    @discardableResult
    static func update(_ mutate: (inout Preferences) -> Void) throws -> Preferences {
        var preferences = load()
        mutate(&preferences)
        return try save(preferences)
    }

    /// Deletes the preferences file, restoring every default. Posts
    /// `.preferencesDidChange` with the default value.
    static func resetToDefaults() throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: preferencesFileURL.path) {
            try fileManager.removeItem(at: preferencesFileURL)
        }
        postChange(.defaults)
    }

    private static func postChange(_ preferences: Preferences) {
        NotificationCenter.default.post(name: .preferencesDidChange, object: preferences)
    }
}

// MARK: - Visual mapping

/// Pure mappings from ``Preferences`` values to editor visuals.
///
/// This type does not apply a whole preference set. Saving posts
/// `.preferencesDidChange` and every `MainWindowController` applies that
/// notification to its own editor (`handlePreferencesDidChange`), so the
/// notification is the single live-apply path: a change cannot be applied
/// twice, in two orders, or through two different wrap implementations.
///
/// The font resolution and theme-painting helpers stay here because the
/// Preferences preview, startup/tab-bind mapping, and palette tests all share
/// that math; live theme changes during a session go through the controller's
/// re-highlight path instead.
///
/// Deferred vs. done: theme persistence across tab switches is implemented (the
/// controller re-resolves the global preference on every bind). Word wrap,
/// auto-indent, auto-close, tab width, and spaces/tabs are applied live through
/// the preferences notification.
enum PreferencesApplier {

    // MARK: Font

    static func resolvedFont(family: String, size: CGFloat) -> NSFont {
        let clamped = min(max(size, Preferences.fontSizeRange.lowerBound),
                          Preferences.fontSizeRange.upperBound)
        return NSFontManager.shared.font(withFamily: family,
                                         traits: [],
                                         weight: 5,
                                         size: clamped)
            ?? NSFont.monospacedSystemFont(ofSize: clamped, weight: .regular)
    }

    // MARK: Theme

    /// Applies the preference, resolving System against the text view's
    /// effective appearance at this moment. An appearance change re-enters
    /// this path, so the saved preference itself never has to change.
    static func applyTheme(_ preference: ThemePreference, to textView: NSTextView?) {
        guard let textView else { return }
        applyTheme(preference.resolvedTheme(for: textView.effectiveAppearance), to: textView)
    }

    static func applyTheme(_ theme: HexpadTheme, to textView: NSTextView?) {
        guard let textView else { return }
        let palette = theme.theme
        let previous = detectedTheme(of: textView)

        // Snapshot the token runs before `textColor` flattens the storage to the
        // new foreground. The window controller's own palette is keyed off the
        // effective appearance, so this direct pass is what makes
        // Classic/Monokai token colors visible immediately.
        let replacements: [(range: NSRange, color: NSColor)]
        if let previous, previous != theme {
            replacements = tokenColorReplacements(from: previous.theme, to: palette, in: textView)
        } else {
            replacements = []
        }

        textView.backgroundColor = palette.background
        textView.textColor = palette.foreground
        textView.insertionPointColor = palette.foreground
        textView.enclosingScrollView?.drawsBackground = true
        textView.enclosingScrollView?.backgroundColor = palette.background

        if !replacements.isEmpty, let storage = textView.textStorage {
            storage.beginEditing()
            for replacement in replacements {
                storage.addAttribute(.foregroundColor,
                                     value: replacement.color,
                                     range: replacement.range)
            }
            storage.endEditing()
        }
    }

    /// The theme whose background is currently painted. Falls back to the
    /// appearance-derived Light/Dark palette, which is what the window
    /// controller uses before a preference has been applied.
    static func detectedTheme(of textView: NSTextView) -> HexpadTheme? {
        if let background = textView.backgroundColor.usingColorSpace(.sRGB) {
            for theme in HexpadTheme.allCases {
                guard let candidate = theme.theme.background.usingColorSpace(.sRGB) else { continue }
                if colorsMatch(candidate, background) { return theme }
            }
        }
        return HexpadTheme(rawValue: HexpadTheme.forAppearance(textView.effectiveAppearance).name)
    }

    private static func tokenColorReplacements(from old: Theme,
                                               to new: Theme,
                                               in textView: NSTextView) -> [(range: NSRange, color: NSColor)] {
        guard let storage = textView.textStorage, storage.length > 0 else { return [] }

        // Old palette color -> new palette color, for every token the themes
        // share. Ambiguous duplicates inside one theme (e.g. variable/plain
        // both black in Light) resolve to the same target color by design.
        let pairs: [(NSColor, NSColor)] = old.colors.compactMap { token, color in
            guard let newColor = new.colors[token] else { return nil }
            return (color, newColor)
        }
        guard !pairs.isEmpty else { return [] }

        var replacements: [(range: NSRange, color: NSColor)] = []
        storage.enumerateAttribute(.foregroundColor,
                                   in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let color = value as? NSColor,
                  let mapped = pairs.first(where: { colorsMatch($0.0, color) })?.1 else {
                return
            }
            replacements.append((range, mapped))
        }
        return replacements
    }

    static func colorsMatch(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
        guard let a = lhs.usingColorSpace(.sRGB), let b = rhs.usingColorSpace(.sRGB) else {
            return false
        }
        return abs(a.redComponent - b.redComponent) < 0.01
            && abs(a.greenComponent - b.greenComponent) < 0.01
            && abs(a.blueComponent - b.blueComponent) < 0.01
            && abs(a.alphaComponent - b.alphaComponent) < 0.01
    }

    // MARK: View lookup

    /// The editor is added as a direct subview of the controller's view today,
    /// but a recursive lookup keeps this working if the layout nests it later.
    static func editorContainer(in view: NSView) -> EditorContainer? {
        if let editor = view as? EditorContainer { return editor }
        for subview in view.subviews {
            if let editor = editorContainer(in: subview) { return editor }
        }
        return nil
    }
}

// MARK: - Window controller

/// Native Preferences window with a segmented control across the top: simpler
/// than an NSToolbar and the same one-instance/tabbed-pane shape as System
/// Settings. Four panes: Font, Editor, Appearance, Advanced.
final class PreferencesWindowController: NSWindowController {

    /// The editor window the app delegate associates with this panel. Live
    /// application does not read this: saving posts `.preferencesDidChange`,
    /// which every `MainWindowController` observes. The property stays so the
    /// delegate's handoff still compiles, but it is intentionally not an apply
    /// target.
    weak var targetController: MainWindowController?

    private var preferences = PreferencesStore.load()

    private let paneSelector = NSSegmentedControl(labels: ["Font", "Editor", "Appearance", "Advanced"],
                                                  trackingMode: .selectOne,
                                                  target: nil,
                                                  action: nil)
    private let paneContainer = NSView()
    private var panes: [NSView] = []

    // Font pane
    private let fontFamilyPopup = NSPopUpButton()
    private let fontSizeField = NSTextField()
    private let fontSizeStepper = NSStepper()
    private let fontPreview = NSTextField(labelWithString: "Aa 0123 {} [] () // comment")

    // Editor pane
    private let wordWrapCheckbox = NSButton(checkboxWithTitle: "Word wrap long lines",
                                            target: nil, action: nil)
    private let autoIndentCheckbox = NSButton(checkboxWithTitle: "Auto-indent on new lines",
                                              target: nil, action: nil)
    private let autoCloseCheckbox = NSButton(checkboxWithTitle: "Auto-close brackets and quotes",
                                             target: nil, action: nil)
    private let autoCloseTagsCheckbox = NSButton(checkboxWithTitle: "Auto-close HTML/XML tags",
                                                 target: nil, action: nil)
    private let customAutoClosePair1Field = NSTextField()
    private let customAutoClosePair2Field = NSTextField()
    private let customAutoClosePair3Field = NSTextField()
    private let whitespaceCheckbox = NSButton(checkboxWithTitle: "Show spaces and tabs",
                                              target: nil, action: nil)
    private let eolCheckbox = NSButton(checkboxWithTitle: "Show end-of-line characters",
                                       target: nil, action: nil)
    private let indentGuideCheckbox = NSButton(checkboxWithTitle: "Show indent guides",
                                               target: nil, action: nil)
    private let minimapCheckbox = NSButton(checkboxWithTitle: "Show document map",
                                           target: nil, action: nil)
    private let smartHighlightCheckbox = NSButton(checkboxWithTitle: "Smart highlighting",
                                                  target: nil, action: nil)
    private let matchTagCheckbox = NSButton(checkboxWithTitle: "Highlight matching tags",
                                            target: nil, action: nil)
    private let wordCompletionCheckbox = NSButton(checkboxWithTitle: "Word completion",
                                                  target: nil, action: nil)
    private let wordCompletionMinLengthField = NSTextField()
    private let wordCompletionMinLengthStepper = NSStepper()
    private let currentLineIndicatorPopup = NSPopUpButton()
    private let currentLineFrameWidthField = NSTextField()
    private let currentLineFrameWidthStepper = NSStepper()
    private let caretStylePopup = NSPopUpButton()
    private let caretWidthField = NSTextField()
    private let caretWidthStepper = NSStepper()
    private let tabSizeField = NSTextField()
    private let tabSizeStepper = NSStepper()
    private let useTabsPopup = NSPopUpButton()

    // Editor pane: Tab Bar group
    private let showTabBarCheckbox = NSButton(checkboxWithTitle: "Show tab bar",
                                              target: nil, action: nil)
    private let lockTabBarCheckbox = NSButton(checkboxWithTitle: "Lock tab bar (disable drag reorder)",
                                              target: nil, action: nil)
    private let doubleClickTabClosesCheckbox = NSButton(checkboxWithTitle: "Double-click a tab to close it",
                                                        target: nil, action: nil)
    private let maxTabLabelLengthField = NSTextField()
    private let maxTabLabelLengthStepper = NSStepper()
    private let mruTabSwitchingCheckbox = NSButton(checkboxWithTitle: "Most-recently-used tab switching",
                                                   target: nil, action: nil)
    private let closeButtonVisibilityCheckbox = NSButton(
        checkboxWithTitle: "Close button: active + hover only", target: nil, action: nil)

    // Editor pane: New Document group
    private let defaultEncodingPopup = NSPopUpButton()
    private let defaultEOLPopup = NSPopUpButton()

    // Appearance pane
    private let themePopup = NSPopUpButton()

    // Advanced pane
    private let sessionSnapshotCheckbox = NSButton(checkboxWithTitle: "Save tab session on quit",
                                                   target: nil, action: nil)
    private let recentFilesMaxField = NSTextField()
    private let recentFilesMaxStepper = NSStepper()
    private let backupOnSaveCheckbox = NSButton(checkboxWithTitle: "Back up previous file on save",
                                                target: nil, action: nil)
    private let periodicBackupCheckbox = NSButton(checkboxWithTitle: "Periodic backup of unsaved edits",
                                                  target: nil, action: nil)
    private let periodicBackupIntervalField = NSTextField()
    private let periodicBackupIntervalStepper = NSStepper()
    private let dateFormatField = NSTextField()
    private let preferencesPathLabel = NSTextField(labelWithString: "")
    private let resetButton = NSButton(title: "Restore Defaults", target: nil, action: nil)

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 660),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Preferences"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
        refreshControls()
        window.center()
    }

    /// Re-reads the file each time the window comes forward, so a change made
    /// elsewhere is reflected before the user sees the controls.
    override func showWindow(_ sender: Any?) {
        preferences = PreferencesStore.load()
        refreshControls()
        super.showWindow(sender)
    }

    // MARK: - UI

    private func buildUI() {
        guard let content = window?.contentView else { return }

        paneSelector.selectedSegment = 0
        paneSelector.target = self
        paneSelector.action = #selector(paneChanged)
        paneSelector.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(paneSelector)

        paneContainer.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(paneContainer)

        panes = [makeFontPane(), makeEditorPane(), makeAppearancePane(), makeAdvancedPane()]
        for (index, pane) in panes.enumerated() {
            pane.translatesAutoresizingMaskIntoConstraints = false
            paneContainer.addSubview(pane)
            NSLayoutConstraint.activate([
                pane.leadingAnchor.constraint(equalTo: paneContainer.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: paneContainer.trailingAnchor),
                pane.topAnchor.constraint(equalTo: paneContainer.topAnchor),
                pane.bottomAnchor.constraint(lessThanOrEqualTo: paneContainer.bottomAnchor)
            ])
            pane.isHidden = index != 0
        }

        NSLayoutConstraint.activate([
            paneSelector.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            paneSelector.centerXAnchor.constraint(equalTo: content.centerXAnchor),

            paneContainer.topAnchor.constraint(equalTo: paneSelector.bottomAnchor, constant: 16),
            paneContainer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            paneContainer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            paneContainer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            paneContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 300)
        ])
    }

    private func makePane() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        return stack
    }

    private func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func hintLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.preferredMaxLayoutWidth = 480
        return label
    }

    private func row(_ title: String, _ control: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func makeFontPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Editor Font"))

        fontFamilyPopup.addItems(withTitles: Self.monospacedFamilies())
        fontFamilyPopup.target = self
        fontFamilyPopup.action = #selector(fontFamilyChanged)
        fontFamilyPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        pane.addArrangedSubview(row("Family:", fontFamilyPopup))

        fontSizeField.alignment = .right
        fontSizeField.target = self
        fontSizeField.action = #selector(fontSizeChanged)
        let sizeFormatter = NumberFormatter()
        sizeFormatter.allowsFloats = false
        sizeFormatter.minimum = NSNumber(value: Double(Preferences.fontSizeRange.lowerBound))
        sizeFormatter.maximum = NSNumber(value: Double(Preferences.fontSizeRange.upperBound))
        fontSizeField.formatter = sizeFormatter
        fontSizeField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        fontSizeStepper.minValue = Double(Preferences.fontSizeRange.lowerBound)
        fontSizeStepper.maxValue = Double(Preferences.fontSizeRange.upperBound)
        fontSizeStepper.increment = 1
        fontSizeStepper.target = self
        fontSizeStepper.action = #selector(fontSizeChanged)

        let sizeRow = NSStackView(views: [fontSizeField, fontSizeStepper])
        sizeRow.orientation = .horizontal
        sizeRow.spacing = 4
        pane.addArrangedSubview(row("Size:", sizeRow))

        fontPreview.maximumNumberOfLines = 1
        fontPreview.lineBreakMode = .byTruncatingTail
        fontPreview.textColor = .labelColor
        pane.addArrangedSubview(fontPreview)

        pane.addArrangedSubview(hintLabel("Family and size apply to the active editor immediately. "
            + "Files opened later inherit the same font."))
        return pane
    }

    private func makeEditorPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Editor Behavior"))

        for checkbox in [wordWrapCheckbox, autoIndentCheckbox, autoCloseCheckbox,
                         whitespaceCheckbox, eolCheckbox, indentGuideCheckbox,
                         minimapCheckbox, smartHighlightCheckbox, matchTagCheckbox,
                         wordCompletionCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(editorCheckboxChanged)
            pane.addArrangedSubview(checkbox)
        }

        autoCloseTagsCheckbox.target = self
        autoCloseTagsCheckbox.action = #selector(editorCheckboxChanged)
        pane.addArrangedSubview(autoCloseTagsCheckbox)

        for (index, field) in [customAutoClosePair1Field, customAutoClosePair2Field,
                               customAutoClosePair3Field].enumerated() {
            field.widthAnchor.constraint(equalToConstant: 52).isActive = true
            field.placeholderString = "«»"
            field.target = self
            field.action = #selector(customAutoClosePairChanged)
            pane.addArrangedSubview(row("Custom pair \(index + 1):", field))
        }
        pane.addArrangedSubview(hintLabel("Custom pairs: two characters, e.g. «» (leave empty to "
            + "disable). The first character opens and the second closes."))

        wordCompletionMinLengthField.alignment = .right
        wordCompletionMinLengthField.target = self
        wordCompletionMinLengthField.action = #selector(wordCompletionMinLengthChanged)
        let wordCompletionFormatter = NumberFormatter()
        wordCompletionFormatter.allowsFloats = false
        wordCompletionFormatter.minimum = NSNumber(value: Preferences.wordCompletionMinLengthRange.lowerBound)
        wordCompletionFormatter.maximum = NSNumber(value: Preferences.wordCompletionMinLengthRange.upperBound)
        wordCompletionMinLengthField.formatter = wordCompletionFormatter
        wordCompletionMinLengthField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        wordCompletionMinLengthStepper.minValue = Double(Preferences.wordCompletionMinLengthRange.lowerBound)
        wordCompletionMinLengthStepper.maxValue = Double(Preferences.wordCompletionMinLengthRange.upperBound)
        wordCompletionMinLengthStepper.increment = 1
        wordCompletionMinLengthStepper.target = self
        wordCompletionMinLengthStepper.action = #selector(wordCompletionMinLengthChanged)

        let wordCompletionRow = NSStackView(views: [wordCompletionMinLengthField, wordCompletionMinLengthStepper])
        wordCompletionRow.orientation = .horizontal
        wordCompletionRow.spacing = 4
        pane.addArrangedSubview(row("Min. prefix:", wordCompletionRow))

        currentLineIndicatorPopup.addItems(withTitles: CurrentLineIndicator.allCases.map(\.rawValue))
        currentLineIndicatorPopup.target = self
        currentLineIndicatorPopup.action = #selector(currentLineIndicatorChanged)
        pane.addArrangedSubview(row("Current line indicator:", currentLineIndicatorPopup))

        currentLineFrameWidthField.alignment = .right
        currentLineFrameWidthField.target = self
        currentLineFrameWidthField.action = #selector(currentLineFrameWidthChanged)
        let frameWidthFormatter = NumberFormatter()
        frameWidthFormatter.allowsFloats = false
        frameWidthFormatter.minimum = NSNumber(value: Preferences.currentLineFrameWidthRange.lowerBound)
        frameWidthFormatter.maximum = NSNumber(value: Preferences.currentLineFrameWidthRange.upperBound)
        currentLineFrameWidthField.formatter = frameWidthFormatter
        currentLineFrameWidthField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        currentLineFrameWidthStepper.minValue = Double(Preferences.currentLineFrameWidthRange.lowerBound)
        currentLineFrameWidthStepper.maxValue = Double(Preferences.currentLineFrameWidthRange.upperBound)
        currentLineFrameWidthStepper.increment = 1
        currentLineFrameWidthStepper.target = self
        currentLineFrameWidthStepper.action = #selector(currentLineFrameWidthChanged)

        let frameWidthRow = NSStackView(views: [currentLineFrameWidthField, currentLineFrameWidthStepper])
        frameWidthRow.orientation = .horizontal
        frameWidthRow.spacing = 4
        pane.addArrangedSubview(row("Frame width:", frameWidthRow))

        caretStylePopup.addItems(withTitles: CaretStyle.allCases.map(\.rawValue))
        caretStylePopup.target = self
        caretStylePopup.action = #selector(caretStyleChanged)
        pane.addArrangedSubview(row("Caret style:", caretStylePopup))

        caretWidthField.alignment = .right
        caretWidthField.target = self
        caretWidthField.action = #selector(caretWidthChanged)
        let caretWidthFormatter = NumberFormatter()
        caretWidthFormatter.allowsFloats = false
        caretWidthFormatter.minimum = NSNumber(value: Preferences.caretWidthRange.lowerBound)
        caretWidthFormatter.maximum = NSNumber(value: Preferences.caretWidthRange.upperBound)
        caretWidthField.formatter = caretWidthFormatter
        caretWidthField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        caretWidthStepper.minValue = Double(Preferences.caretWidthRange.lowerBound)
        caretWidthStepper.maxValue = Double(Preferences.caretWidthRange.upperBound)
        caretWidthStepper.increment = 1
        caretWidthStepper.target = self
        caretWidthStepper.action = #selector(caretWidthChanged)

        let caretWidthRow = NSStackView(views: [caretWidthField, caretWidthStepper])
        caretWidthRow.orientation = .horizontal
        caretWidthRow.spacing = 4
        pane.addArrangedSubview(row("Caret width:", caretWidthRow))

        tabSizeField.alignment = .right
        tabSizeField.target = self
        tabSizeField.action = #selector(tabSizeChanged)
        let tabFormatter = NumberFormatter()
        tabFormatter.allowsFloats = false
        tabFormatter.minimum = NSNumber(value: Preferences.tabSizeRange.lowerBound)
        tabFormatter.maximum = NSNumber(value: Preferences.tabSizeRange.upperBound)
        tabSizeField.formatter = tabFormatter
        tabSizeField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        tabSizeStepper.minValue = Double(Preferences.tabSizeRange.lowerBound)
        tabSizeStepper.maxValue = Double(Preferences.tabSizeRange.upperBound)
        tabSizeStepper.increment = 1
        tabSizeStepper.target = self
        tabSizeStepper.action = #selector(tabSizeChanged)

        let tabRow = NSStackView(views: [tabSizeField, tabSizeStepper])
        tabRow.orientation = .horizontal
        tabRow.spacing = 4
        pane.addArrangedSubview(row("Tab width:", tabRow))

        useTabsPopup.addItems(withTitles: ["Spaces", "Tabs"])
        useTabsPopup.target = self
        useTabsPopup.action = #selector(useTabsChanged)
        pane.addArrangedSubview(row("Indent with:", useTabsPopup))

        // Tab Bar group (P18i). The hide/lock/label options apply live through
        // the preferences notification; the MRU choice changes navigation order.
        pane.addArrangedSubview(sectionLabel("Tab Bar"))
        for checkbox in [showTabBarCheckbox, lockTabBarCheckbox,
                         doubleClickTabClosesCheckbox, mruTabSwitchingCheckbox,
                         closeButtonVisibilityCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(tabBarCheckboxChanged)
            pane.addArrangedSubview(checkbox)
        }

        maxTabLabelLengthField.alignment = .right
        maxTabLabelLengthField.target = self
        maxTabLabelLengthField.action = #selector(maxTabLabelLengthChanged)
        let labelFormatter = NumberFormatter()
        labelFormatter.allowsFloats = false
        labelFormatter.minimum = NSNumber(value: Preferences.maxTabLabelLengthRange.lowerBound)
        labelFormatter.maximum = NSNumber(value: Preferences.maxTabLabelLengthRange.upperBound)
        maxTabLabelLengthField.formatter = labelFormatter
        maxTabLabelLengthField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        maxTabLabelLengthStepper.minValue = Double(Preferences.maxTabLabelLengthRange.lowerBound)
        maxTabLabelLengthStepper.maxValue = Double(Preferences.maxTabLabelLengthRange.upperBound)
        maxTabLabelLengthStepper.increment = 1
        maxTabLabelLengthStepper.target = self
        maxTabLabelLengthStepper.action = #selector(maxTabLabelLengthChanged)

        let labelLengthRow = NSStackView(views: [maxTabLabelLengthField, maxTabLabelLengthStepper])
        labelLengthRow.orientation = .horizontal
        labelLengthRow.spacing = 4
        pane.addArrangedSubview(row("Max label:", labelLengthRow))
        pane.addArrangedSubview(hintLabel("0 means no limit; longer names end with an ellipsis."))

        // New Document group (P18i).
        pane.addArrangedSubview(sectionLabel("New Document"))
        defaultEncodingPopup.addItems(withTitles: MainWindowController.encodingOptions.map(\.title))
        defaultEncodingPopup.target = self
        defaultEncodingPopup.action = #selector(defaultEncodingChanged)
        pane.addArrangedSubview(row("Encoding:", defaultEncodingPopup))

        defaultEOLPopup.addItems(withTitles: ["LF", "CRLF", "CR"])
        defaultEOLPopup.target = self
        defaultEOLPopup.action = #selector(defaultEOLChanged)
        pane.addArrangedSubview(row("Line endings:", defaultEOLPopup))

        pane.addArrangedSubview(hintLabel("Word wrap applies to the active editor immediately and "
            + "becomes the default for new documents. Each open document keeps its own setting. "
            + "The document map and the Show Symbol options are global, off by default, and apply "
            + "to every tab. New documents are seeded with the encoding and line endings chosen "
            + "above. "
            + "Auto-indent, auto-close, tab width, and the spaces/tabs choice apply to the active "
            + "editor immediately: auto-indent and auto-close affect typing, and tab width and "
            + "the spaces/tabs choice affect indentation."))
        return pane
    }

    private func makeAppearancePane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Syntax Theme"))

        themePopup.addItems(withTitles: Self.themeTitles())
        themePopup.target = self
        themePopup.action = #selector(themeChanged)
        themePopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        pane.addArrangedSubview(row("Theme:", themePopup))

        pane.addArrangedSubview(hintLabel("System follows the macOS light or dark appearance and "
            + "repaints when it changes. An explicit theme overrides the appearance. The choice "
            + "repaints the active editor immediately and is reused for every tab, including "
            + "after a relaunch."))
        return pane
    }

    private func makeAdvancedPane() -> NSView {
        let pane = makePane()
        pane.addArrangedSubview(sectionLabel("Session & Recents"))

        sessionSnapshotCheckbox.target = self
        sessionSnapshotCheckbox.action = #selector(advancedCheckboxChanged)
        pane.addArrangedSubview(sessionSnapshotCheckbox)
        pane.addArrangedSubview(hintLabel("When off, quitting does not write the tab session; the "
            + "next launch starts with a single empty tab."))

        recentFilesMaxField.alignment = .right
        recentFilesMaxField.target = self
        recentFilesMaxField.action = #selector(recentFilesMaxChanged)
        let recentFormatter = NumberFormatter()
        recentFormatter.allowsFloats = false
        recentFormatter.minimum = NSNumber(value: Preferences.recentFilesMaxRange.lowerBound)
        recentFormatter.maximum = NSNumber(value: Preferences.recentFilesMaxRange.upperBound)
        recentFilesMaxField.formatter = recentFormatter
        recentFilesMaxField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        recentFilesMaxStepper.minValue = Double(Preferences.recentFilesMaxRange.lowerBound)
        recentFilesMaxStepper.maxValue = Double(Preferences.recentFilesMaxRange.upperBound)
        recentFilesMaxStepper.increment = 1
        recentFilesMaxStepper.target = self
        recentFilesMaxStepper.action = #selector(recentFilesMaxChanged)

        let recentRow = NSStackView(views: [recentFilesMaxField, recentFilesMaxStepper])
        recentRow.orientation = .horizontal
        recentRow.spacing = 4
        pane.addArrangedSubview(row("Recent files:", recentRow))
        pane.addArrangedSubview(hintLabel("Maximum entries in File > Open Recent; 0 disables the "
            + "list. New entries trim it immediately."))

        pane.addArrangedSubview(sectionLabel("Backups"))

        backupOnSaveCheckbox.target = self
        backupOnSaveCheckbox.action = #selector(backupCheckboxChanged)
        pane.addArrangedSubview(backupOnSaveCheckbox)

        periodicBackupCheckbox.target = self
        periodicBackupCheckbox.action = #selector(backupCheckboxChanged)
        pane.addArrangedSubview(periodicBackupCheckbox)

        periodicBackupIntervalField.alignment = .right
        periodicBackupIntervalField.target = self
        periodicBackupIntervalField.action = #selector(periodicBackupIntervalChanged)
        let backupIntervalFormatter = NumberFormatter()
        backupIntervalFormatter.allowsFloats = false
        backupIntervalFormatter.minimum = NSNumber(value: Preferences.periodicBackupIntervalRange.lowerBound)
        backupIntervalFormatter.maximum = NSNumber(value: Preferences.periodicBackupIntervalRange.upperBound)
        periodicBackupIntervalField.formatter = backupIntervalFormatter
        periodicBackupIntervalField.widthAnchor.constraint(equalToConstant: 52).isActive = true

        periodicBackupIntervalStepper.minValue = Double(Preferences.periodicBackupIntervalRange.lowerBound)
        periodicBackupIntervalStepper.maxValue = Double(Preferences.periodicBackupIntervalRange.upperBound)
        periodicBackupIntervalStepper.increment = 1
        periodicBackupIntervalStepper.target = self
        periodicBackupIntervalStepper.action = #selector(periodicBackupIntervalChanged)

        let backupIntervalRow = NSStackView(views: [periodicBackupIntervalField,
                                                    periodicBackupIntervalStepper])
        backupIntervalRow.orientation = .horizontal
        backupIntervalRow.spacing = 4
        pane.addArrangedSubview(row("Interval (minutes):", backupIntervalRow))

        pane.addArrangedSubview(sectionLabel("Date & Time"))
        dateFormatField.target = self
        dateFormatField.action = #selector(dateFormatChanged)
        dateFormatField.placeholderString = DateTimeInsert.defaultCustomPattern
        dateFormatField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        dateFormatField.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
        pane.addArrangedSubview(row("Custom format:", dateFormatField))
        pane.addArrangedSubview(hintLabel("Used by Edit > Insert > Date Time (customized). Unicode "
            + "date patterns: yyyy year, MM month, dd day, HH hour, mm minute, ss second. "
            + "An empty value falls back to \(DateTimeInsert.defaultCustomPattern)."))

        pane.addArrangedSubview(sectionLabel("Advanced"))

        let threshold = NumberFormatter.localizedString(
            from: NSNumber(value: TokenStore.largeFileThreshold), number: .decimal)
        let thresholdLabel = NSTextField(labelWithString: "Large-file threshold: \(threshold) characters")
        pane.addArrangedSubview(thresholdLabel)
        pane.addArrangedSubview(hintLabel("Files larger than this are highlighted viewport-only. "
            + "This limit is fixed in the current release; it is shown here for reference."))

        preferencesPathLabel.stringValue = PreferencesStore.preferencesFileURL.path
        preferencesPathLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        preferencesPathLabel.textColor = .secondaryLabelColor
        preferencesPathLabel.lineBreakMode = .byTruncatingMiddle
        preferencesPathLabel.maximumNumberOfLines = 1
        preferencesPathLabel.isSelectable = true
        preferencesPathLabel.toolTip = PreferencesStore.preferencesFileURL.path
        pane.addArrangedSubview(preferencesPathLabel)

        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetToDefaults)
        pane.addArrangedSubview(resetButton)

        pane.addArrangedSubview(hintLabel("Preferences are stored as JSON in Application Support."))
        return pane
    }

    // MARK: - Control state

    private func refreshControls() {
        let families = Self.monospacedFamilies()
        if !families.contains(preferences.fontFamily) {
            preferences.fontFamily = families.first ?? Preferences.defaults.fontFamily
        }
        fontFamilyPopup.selectItem(withTitle: preferences.fontFamily)

        fontSizeField.doubleValue = Double(preferences.fontSize)
        fontSizeStepper.doubleValue = Double(preferences.fontSize)
        updateFontPreview()

        wordWrapCheckbox.state = preferences.wordWrap ? .on : .off
        autoIndentCheckbox.state = preferences.autoIndent ? .on : .off
        autoCloseCheckbox.state = preferences.autoCloseBrackets ? .on : .off
        autoCloseTagsCheckbox.state = preferences.autoCloseTags ? .on : .off
        customAutoClosePair1Field.stringValue = preferences.customAutoClosePair1
        customAutoClosePair2Field.stringValue = preferences.customAutoClosePair2
        customAutoClosePair3Field.stringValue = preferences.customAutoClosePair3
        whitespaceCheckbox.state = preferences.showWhitespace ? .on : .off
        eolCheckbox.state = preferences.showEOL ? .on : .off
        indentGuideCheckbox.state = preferences.showIndentGuide ? .on : .off
        minimapCheckbox.state = preferences.minimapVisible ? .on : .off
        smartHighlightCheckbox.state = preferences.smartHighlightEnabled ? .on : .off
        matchTagCheckbox.state = preferences.matchTagHighlightEnabled ? .on : .off
        wordCompletionCheckbox.state = preferences.wordCompletionEnabled ? .on : .off
        wordCompletionMinLengthField.integerValue = preferences.wordCompletionMinLength
        wordCompletionMinLengthStepper.integerValue = preferences.wordCompletionMinLength
        let indicatorTitle = CurrentLineIndicator(rawValue: preferences.currentLineIndicator)?.rawValue
            ?? Preferences.defaults.currentLineIndicator
        currentLineIndicatorPopup.selectItem(withTitle: indicatorTitle)
        currentLineFrameWidthField.integerValue = preferences.currentLineFrameWidth
        currentLineFrameWidthStepper.integerValue = preferences.currentLineFrameWidth
        let caretStyleTitle = CaretStyle(rawValue: preferences.caretStyle)?.rawValue
            ?? Preferences.defaults.caretStyle
        caretStylePopup.selectItem(withTitle: caretStyleTitle)
        caretWidthField.integerValue = preferences.caretWidth
        caretWidthStepper.integerValue = preferences.caretWidth
        tabSizeField.integerValue = preferences.tabSize
        tabSizeStepper.integerValue = preferences.tabSize
        useTabsPopup.selectItem(at: preferences.useTabs ? 1 : 0)

        showTabBarCheckbox.state = preferences.showTabBar ? .on : .off
        lockTabBarCheckbox.state = preferences.lockTabBar ? .on : .off
        doubleClickTabClosesCheckbox.state = preferences.doubleClickTabCloses ? .on : .off
        mruTabSwitchingCheckbox.state = preferences.mruTabSwitching ? .on : .off
        closeButtonVisibilityCheckbox.state = preferences.closeButtonVisibility == .activeAndHover ? .on : .off
        maxTabLabelLengthField.integerValue = preferences.maxTabLabelLength
        maxTabLabelLengthStepper.integerValue = preferences.maxTabLabelLength

        if let encodingTitle = MainWindowController.encodingOptions
            .first(where: { $0.name == preferences.defaultEncoding })?.title {
            defaultEncodingPopup.selectItem(withTitle: encodingTitle)
        } else {
            defaultEncodingPopup.selectItem(withTitle: MainWindowController.encodingOptions[0].title)
        }
        defaultEOLPopup.selectItem(withTitle: preferences.defaultEOL)

        reloadThemePopup()
        let themeTitle = themePopup.item(withTitle: preferences.theme) != nil
            ? preferences.theme
            : preferences.themePreference.rawValue
        themePopup.selectItem(withTitle: themeTitle)
        sessionSnapshotCheckbox.state = preferences.sessionSnapshotEnabled ? .on : .off
        recentFilesMaxField.integerValue = preferences.recentFilesMax
        recentFilesMaxStepper.integerValue = preferences.recentFilesMax
        backupOnSaveCheckbox.state = preferences.backupOnSaveEnabled ? .on : .off
        periodicBackupCheckbox.state = preferences.periodicBackupEnabled ? .on : .off
        periodicBackupIntervalField.integerValue = preferences.periodicBackupIntervalMinutes
        periodicBackupIntervalStepper.integerValue = preferences.periodicBackupIntervalMinutes
        dateFormatField.stringValue = preferences.dateFormatString
        preferencesPathLabel.stringValue = PreferencesStore.preferencesFileURL.path
    }

    private func updateFontPreview() {
        fontPreview.font = PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                           size: preferences.fontSize)
    }

    @objc private func paneChanged() {
        for (index, pane) in panes.enumerated() {
            pane.isHidden = index != paneSelector.selectedSegment
        }
    }

    // MARK: - Actions

    @objc private func fontFamilyChanged() {
        guard let family = fontFamilyPopup.titleOfSelectedItem else { return }
        persist { $0.fontFamily = family }
    }

    @objc private func fontSizeChanged(_ sender: NSControl) {
        let value = sender === fontSizeStepper ? fontSizeStepper.doubleValue
                                               : fontSizeField.doubleValue
        persist { $0.fontSize = CGFloat(value) }
    }

    @objc private func editorCheckboxChanged() {
        persist {
            $0.wordWrap = wordWrapCheckbox.state == .on
            $0.autoIndent = autoIndentCheckbox.state == .on
            $0.autoCloseBrackets = autoCloseCheckbox.state == .on
            $0.autoCloseTags = autoCloseTagsCheckbox.state == .on
            $0.showWhitespace = whitespaceCheckbox.state == .on
            $0.showEOL = eolCheckbox.state == .on
            $0.showIndentGuide = indentGuideCheckbox.state == .on
            $0.minimapVisible = minimapCheckbox.state == .on
            $0.smartHighlightEnabled = smartHighlightCheckbox.state == .on
            $0.matchTagHighlightEnabled = matchTagCheckbox.state == .on
            $0.wordCompletionEnabled = wordCompletionCheckbox.state == .on
        }
    }

    @objc private func customAutoClosePairChanged() {
        persist {
            $0.customAutoClosePair1 = customAutoClosePair1Field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
            $0.customAutoClosePair2 = customAutoClosePair2Field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
            $0.customAutoClosePair3 = customAutoClosePair3Field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @objc private func wordCompletionMinLengthChanged(_ sender: NSControl) {
        let value = sender === wordCompletionMinLengthStepper ? wordCompletionMinLengthStepper.integerValue
                                                               : wordCompletionMinLengthField.integerValue
        persist { $0.wordCompletionMinLength = value }
    }

    @objc private func tabSizeChanged(_ sender: NSControl) {
        let value = sender === tabSizeStepper ? tabSizeStepper.integerValue
                                              : tabSizeField.integerValue
        persist { $0.tabSize = value }
    }

    @objc private func useTabsChanged() {
        persist { $0.useTabs = useTabsPopup.indexOfSelectedItem == 1 }
    }

    @objc private func currentLineIndicatorChanged() {
        guard let title = currentLineIndicatorPopup.titleOfSelectedItem else { return }
        persist { $0.currentLineIndicator = title }
    }

    @objc private func currentLineFrameWidthChanged(_ sender: NSControl) {
        let value = sender === currentLineFrameWidthStepper
            ? currentLineFrameWidthStepper.integerValue
            : currentLineFrameWidthField.integerValue
        persist { $0.currentLineFrameWidth = value }
    }

    @objc private func caretStyleChanged() {
        guard let title = caretStylePopup.titleOfSelectedItem else { return }
        persist { $0.caretStyle = title }
    }

    @objc private func caretWidthChanged(_ sender: NSControl) {
        let value = sender === caretWidthStepper ? caretWidthStepper.integerValue
                                                 : caretWidthField.integerValue
        persist { $0.caretWidth = value }
    }

    @objc private func tabBarCheckboxChanged() {
        persist {
            $0.showTabBar = showTabBarCheckbox.state == .on
            $0.lockTabBar = lockTabBarCheckbox.state == .on
            $0.doubleClickTabCloses = doubleClickTabClosesCheckbox.state == .on
            $0.mruTabSwitching = mruTabSwitchingCheckbox.state == .on
            $0.closeButtonVisibility = closeButtonVisibilityCheckbox.state == .on
                ? .activeAndHover : .always
        }
    }

    @objc private func maxTabLabelLengthChanged(_ sender: NSControl) {
        let value = sender === maxTabLabelLengthStepper ? maxTabLabelLengthStepper.integerValue
                                                        : maxTabLabelLengthField.integerValue
        persist { $0.maxTabLabelLength = value }
    }

    @objc private func defaultEncodingChanged() {
        let index = defaultEncodingPopup.indexOfSelectedItem
        guard index >= 0, index < MainWindowController.encodingOptions.count else { return }
        persist { $0.defaultEncoding = MainWindowController.encodingOptions[index].name }
    }

    @objc private func defaultEOLChanged() {
        guard let title = defaultEOLPopup.titleOfSelectedItem else { return }
        persist { $0.defaultEOL = title }
    }

    @objc private func advancedCheckboxChanged() {
        persist {
            $0.sessionSnapshotEnabled = sessionSnapshotCheckbox.state == .on
            $0.backupOnSaveEnabled = backupOnSaveCheckbox.state == .on
            $0.periodicBackupEnabled = periodicBackupCheckbox.state == .on
        }
    }

    @objc private func backupCheckboxChanged() {
        persist {
            $0.backupOnSaveEnabled = backupOnSaveCheckbox.state == .on
            $0.periodicBackupEnabled = periodicBackupCheckbox.state == .on
        }
    }

    @objc private func periodicBackupIntervalChanged(_ sender: NSControl) {
        let value = sender === periodicBackupIntervalStepper ? periodicBackupIntervalStepper.integerValue
                                                             : periodicBackupIntervalField.integerValue
        persist { $0.periodicBackupIntervalMinutes = value }
    }

    @objc private func recentFilesMaxChanged(_ sender: NSControl) {
        let value = sender === recentFilesMaxStepper ? recentFilesMaxStepper.integerValue
                                                     : recentFilesMaxField.integerValue
        persist { $0.recentFilesMax = value }
    }

    @objc private func dateFormatChanged() {
        persist { $0.dateFormatString = dateFormatField.stringValue }
    }

    /// Built-in preferences first, then every user theme on disk. Names that
    /// collide with a built-in are skipped so the popup never shows two
    /// identical titles.
    private static func themeTitles() -> [String] {
        let builtIns = ThemePreference.allCases.map(\.rawValue)
        var titles = builtIns
        var seen = Set(builtIns)
        for file in ThemeStore.loadUserThemes() where !seen.contains(file.name) {
            titles.append(file.name)
            seen.insert(file.name)
        }
        return titles
    }

    /// Rebuilds the theme popup from the current user theme directory, keeping
    /// the selection when it still exists.
    private func reloadThemePopup() {
        let current = themePopup.titleOfSelectedItem
        let titles = Self.themeTitles()
        themePopup.removeAllItems()
        themePopup.addItems(withTitles: titles)
        if let current, titles.contains(current) {
            themePopup.selectItem(withTitle: current)
        }
    }

    @objc private func themeChanged() {
        guard let raw = themePopup.titleOfSelectedItem else { return }
        persist { $0.theme = raw }
    }

    @objc private func resetToDefaults() {
        do {
            try PreferencesStore.resetToDefaults()
            preferences = .defaults
            refreshControls()
        } catch {
            showError(error)
        }
    }

    // MARK: - Persistence

    /// Persists one control's change. The store posts `.preferencesDidChange`
    /// with the normalized value; every `MainWindowController` observer applies
    /// it to its editor. This method intentionally applies nothing itself: the
    /// notification is the single live-apply path.
    private func persist(_ mutate: (inout Preferences) -> Void) {
        do {
            preferences = try PreferencesStore.update(mutate)
            refreshControls()
        } catch {
            showError(error)
        }
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could Not Save Preferences"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: - Font families

    /// Installed fixed-pitch families, with the defaults guaranteed present.
    /// `NSFontManager` knows which installed faces are monospaced, so the list
    /// stays useful on machines with extra coding fonts installed.
    static func monospacedFamilies() -> [String] {
        let manager = NSFontManager.shared
        var families = manager.availableFontFamilies.filter { family in
            guard let font = manager.font(withFamily: family, traits: [], weight: 5, size: 12) else {
                return false
            }
            return manager.traits(of: font).contains(.fixedPitchFontMask)
        }

        for required in ["Menlo", "Monaco", "Courier New"] where !families.contains(required) {
            if manager.availableFontFamilies.contains(required) {
                families.append(required)
            }
        }
        if families.isEmpty {
            families = [Preferences.defaults.fontFamily]
        }
        return families.sorted()
    }
}
