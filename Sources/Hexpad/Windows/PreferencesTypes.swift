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
    /// Spell-check scope: "off", "all", or "commentsOnly".
    var spellCheckMode: String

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
         caretStyle: String = CaretStyle.line.rawValue,
         spellCheckMode: String = "off") {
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
        self.spellCheckMode = spellCheckMode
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
}
