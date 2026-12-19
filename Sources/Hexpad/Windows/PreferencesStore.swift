import AppKit
import HexpadKit

enum PreferencesStore {

    /// Test seam: when set, preferences.json lives here instead of Application
    /// Support. Production never sets this; tests point it at a temp dir.
    static var overrideDirectory: URL?

    static var appSupportDir: URL {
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

    static func postChange(_ preferences: Preferences) {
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

    static func tokenColorReplacements(
        from old: Theme,
        to new: Theme,
        in textView: NSTextView
    ) -> [(range: NSRange, color: NSColor)] {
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
        guard let leftColor = lhs.usingColorSpace(.sRGB),
              let rightColor = rhs.usingColorSpace(.sRGB) else {
            return false
        }
        return abs(leftColor.redComponent - rightColor.redComponent) < 0.01
            && abs(leftColor.greenComponent - rightColor.greenComponent) < 0.01
            && abs(leftColor.blueComponent - rightColor.blueComponent) < 0.01
            && abs(leftColor.alphaComponent - rightColor.alphaComponent) < 0.01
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
