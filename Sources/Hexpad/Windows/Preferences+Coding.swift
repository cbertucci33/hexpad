import AppKit
import HexpadKit

extension Preferences {
    func normalized() -> Preferences {
        var result = self
        result.normalizeFontAndTabs()
        result.normalizeThemeAndGeneral()
        result.normalizeEditingBehavior()
        result.version = Preferences.currentVersion
        return result
    }

    private mutating func normalizeFontAndTabs() {
        if fontFamily.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fontFamily = Preferences.defaults.fontFamily
        }
        let size = fontSize.isFinite ? fontSize : Preferences.defaults.fontSize
        fontSize = min(max(size, Preferences.fontSizeRange.lowerBound), Preferences.fontSizeRange.upperBound)
        tabSize = min(max(tabSize, Preferences.tabSizeRange.lowerBound), Preferences.tabSizeRange.upperBound)
        maxTabLabelLength = min(
            max(maxTabLabelLength, Preferences.maxTabLabelLengthRange.lowerBound),
            Preferences.maxTabLabelLengthRange.upperBound
        )
        recentFilesMax = min(
            max(recentFilesMax, Preferences.recentFilesMaxRange.lowerBound),
            Preferences.recentFilesMaxRange.upperBound
        )
    }

    private mutating func normalizeThemeAndGeneral() {
        // Keep a user theme name so the Style Configurator's saved themes stay
        // selected across relaunches. Only unknown names fall back to System.
        if ThemePreference(rawValue: theme) == nil, ThemeStore.theme(named: theme) == nil {
            theme = ThemePreference.system.rawValue
        }
        if defaultEncoding.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            defaultEncoding = Preferences.defaults.defaultEncoding
        }
        if !Preferences.eolOptions.contains(defaultEOL) {
            defaultEOL = Preferences.defaults.defaultEOL
        }
        if dateFormatString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dateFormatString = Preferences.defaults.dateFormatString
        }
    }

    private mutating func normalizeEditingBehavior() {
        customAutoClosePair1 = Self.normalizedPair(customAutoClosePair1)
        customAutoClosePair2 = Self.normalizedPair(customAutoClosePair2)
        customAutoClosePair3 = Self.normalizedPair(customAutoClosePair3)
        wordCompletionMinLength = min(
            max(wordCompletionMinLength, Preferences.wordCompletionMinLengthRange.lowerBound),
            Preferences.wordCompletionMinLengthRange.upperBound
        )
        periodicBackupIntervalMinutes = min(
            max(periodicBackupIntervalMinutes, Preferences.periodicBackupIntervalRange.lowerBound),
            Preferences.periodicBackupIntervalRange.upperBound
        )
        if CurrentLineIndicator(rawValue: currentLineIndicator) == nil {
            currentLineIndicator = Preferences.defaults.currentLineIndicator
        }
        currentLineFrameWidth = min(
            max(currentLineFrameWidth, Preferences.currentLineFrameWidthRange.lowerBound),
            Preferences.currentLineFrameWidthRange.upperBound
        )
        caretWidth = min(
            max(caretWidth, Preferences.caretWidthRange.lowerBound),
            Preferences.caretWidthRange.upperBound
        )
        if CaretStyle(rawValue: caretStyle) == nil {
            caretStyle = Preferences.defaults.caretStyle
        }
        if !["off", "all", "commentsOnly"].contains(spellCheckMode) {
            spellCheckMode = "off"
        }
    }

    /// Trims surrounding whitespace and keeps at most two characters.
    static func normalizedPair(_ value: String) -> String {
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
        case spellCheckMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var result = Preferences.defaults
        result.decodeCore(from: container)
        result.decodeGeneral(from: container)
        result.decodeBehavior(from: container)
        self = result.normalized()
    }

    private mutating func decodeCore(from container: KeyedDecodingContainer<CodingKeys>) {
        let fallback = Preferences.defaults
        fontFamily = (try? container.decode(String.self, forKey: .fontFamily)) ?? fallback.fontFamily
        fontSize = (try? container.decode(CGFloat.self, forKey: .fontSize)) ?? fallback.fontSize
        wordWrap = (try? container.decode(Bool.self, forKey: .wordWrap)) ?? fallback.wordWrap
        autoIndent = (try? container.decode(Bool.self, forKey: .autoIndent)) ?? fallback.autoIndent
        autoCloseBrackets = (try? container.decode(Bool.self, forKey: .autoCloseBrackets)) ?? fallback.autoCloseBrackets
        autoCloseTags = (try? container.decode(Bool.self, forKey: .autoCloseTags)) ?? fallback.autoCloseTags
        customAutoClosePair1 = (try? container.decode(String.self, forKey: .customAutoClosePair1))
            ?? fallback.customAutoClosePair1
        customAutoClosePair2 = (try? container.decode(String.self, forKey: .customAutoClosePair2))
            ?? fallback.customAutoClosePair2
        customAutoClosePair3 = (try? container.decode(String.self, forKey: .customAutoClosePair3))
            ?? fallback.customAutoClosePair3
        showWhitespace = (try? container.decode(Bool.self, forKey: .showWhitespace)) ?? fallback.showWhitespace
        showEOL = (try? container.decode(Bool.self, forKey: .showEOL)) ?? fallback.showEOL
        showIndentGuide = (try? container.decode(Bool.self, forKey: .showIndentGuide)) ?? fallback.showIndentGuide
        minimapVisible = (try? container.decode(Bool.self, forKey: .minimapVisible)) ?? fallback.minimapVisible
        smartHighlightEnabled = (try? container.decode(Bool.self, forKey: .smartHighlightEnabled))
            ?? fallback.smartHighlightEnabled
        matchTagHighlightEnabled = (try? container.decode(Bool.self, forKey: .matchTagHighlightEnabled))
            ?? fallback.matchTagHighlightEnabled
        tabSize = (try? container.decode(Int.self, forKey: .tabSize)) ?? fallback.tabSize
        useTabs = (try? container.decode(Bool.self, forKey: .useTabs)) ?? fallback.useTabs
        decodeTheme(from: container, fallback: fallback)
    }

    private mutating func decodeTheme(from container: KeyedDecodingContainer<CodingKeys>, fallback: Preferences) {
        // Legacy files without version defaulted theme to Light; keep explicit
        // legacy named themes except Light, which maps to System.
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
    }

    private mutating func decodeGeneral(from container: KeyedDecodingContainer<CodingKeys>) {
        let fallback = Preferences.defaults
        showTabBar = (try? container.decode(Bool.self, forKey: .showTabBar)) ?? fallback.showTabBar
        lockTabBar = (try? container.decode(Bool.self, forKey: .lockTabBar)) ?? fallback.lockTabBar
        doubleClickTabCloses = (try? container.decode(Bool.self, forKey: .doubleClickTabCloses))
            ?? fallback.doubleClickTabCloses
        maxTabLabelLength = (try? container.decode(Int.self, forKey: .maxTabLabelLength)) ?? fallback.maxTabLabelLength
        closeButtonVisibility = (try? container.decode(CloseButtonVisibility.self, forKey: .closeButtonVisibility))
            ?? fallback.closeButtonVisibility
        defaultEncoding = (try? container.decode(String.self, forKey: .defaultEncoding)) ?? fallback.defaultEncoding
        defaultEOL = (try? container.decode(String.self, forKey: .defaultEOL)) ?? fallback.defaultEOL
        sessionSnapshotEnabled = (try? container.decode(Bool.self, forKey: .sessionSnapshotEnabled))
            ?? fallback.sessionSnapshotEnabled
        recentFilesMax = (try? container.decode(Int.self, forKey: .recentFilesMax)) ?? fallback.recentFilesMax
        mruTabSwitching = (try? container.decode(Bool.self, forKey: .mruTabSwitching)) ?? fallback.mruTabSwitching
    }

    private mutating func decodeBehavior(from container: KeyedDecodingContainer<CodingKeys>) {
        let fallback = Preferences.defaults
        backupOnSaveEnabled = (try? container.decode(Bool.self, forKey: .backupOnSaveEnabled))
            ?? fallback.backupOnSaveEnabled
        periodicBackupEnabled = (try? container.decode(Bool.self, forKey: .periodicBackupEnabled))
            ?? fallback.periodicBackupEnabled
        periodicBackupIntervalMinutes = (try? container.decode(Int.self, forKey: .periodicBackupIntervalMinutes))
            ?? fallback.periodicBackupIntervalMinutes
        dateFormatString = (try? container.decode(String.self, forKey: .dateFormatString)) ?? fallback.dateFormatString
        wordCompletionEnabled = (try? container.decode(Bool.self, forKey: .wordCompletionEnabled))
            ?? fallback.wordCompletionEnabled
        wordCompletionMinLength = (try? container.decode(Int.self, forKey: .wordCompletionMinLength))
            ?? fallback.wordCompletionMinLength
        currentLineIndicator = (try? container.decode(String.self, forKey: .currentLineIndicator))
            ?? fallback.currentLineIndicator
        currentLineFrameWidth = (try? container.decode(Int.self, forKey: .currentLineFrameWidth))
            ?? fallback.currentLineFrameWidth
        caretWidth = (try? container.decode(Int.self, forKey: .caretWidth)) ?? fallback.caretWidth
        caretStyle = (try? container.decode(String.self, forKey: .caretStyle)) ?? fallback.caretStyle
        spellCheckMode = (try? container.decode(String.self, forKey: .spellCheckMode)) ?? fallback.spellCheckMode
    }
}
