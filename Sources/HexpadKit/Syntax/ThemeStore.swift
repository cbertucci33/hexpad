import Foundation
import AppKit

/// A user-editable syntax theme persisted as JSON.
///
/// Colors are stored as hex strings so the file is readable and hand-editable:
/// `#RRGGBB` for opaque colors and `#RRGGBBAA` when alpha matters (the built-in
/// `whitespace` token is clear). All conversion uses the sRGB color space.
public struct ThemeFile: Codable, Equatable {

    /// The token kinds a theme file can describe, in the order the Style
    /// Configurator shows them. `TokenType` itself is not `CaseIterable`.
    public static let tokenKinds: [TokenType] = [
        .keyword, .string, .comment, .number, .type, .function,
        .variable, .operator, .punctuation, .whitespace, .plain
    ]

    public var name: String
    public var foreground: String
    public var background: String
    /// `TokenType` raw value -> hex string.
    public var colors: [String: String]

    public init(name: String,
                foreground: String,
                background: String,
                colors: [String: String]) {
        self.name = name
        self.foreground = foreground
        self.background = background
        self.colors = colors
    }

    /// Captures an existing `Theme` as a serializable file.
    public init(name: String, theme: Theme) {
        self.name = name
        self.foreground = Self.hexString(theme.foreground)
        self.background = Self.hexString(theme.background)
        var encoded: [String: String] = [:]
        for (token, color) in theme.colors {
            encoded[token.rawValue] = Self.hexString(color)
        }
        self.colors = encoded
    }

    /// Rebuilds a `Theme` from the hex values, or `nil` when the foreground or
    /// background cannot be parsed. Missing token colors fall back to the
    /// foreground (and `whitespace` stays clear) so a hand-written file that
    /// lists only the colors it cares about still loads.
    public func theme() -> Theme? {
        guard let foregroundColor = Self.color(fromHex: foreground),
              let backgroundColor = Self.color(fromHex: background) else {
            return nil
        }

        var parsed: [TokenType: NSColor] = [:]
        for (rawValue, hex) in colors {
            guard let token = TokenType(rawValue: rawValue),
                  let color = Self.color(fromHex: hex) else { continue }
            parsed[token] = color
        }
        for token in Self.tokenKinds where parsed[token] == nil {
            parsed[token] = token == .whitespace ? .clear : foregroundColor
        }

        return Theme(name: name,
                     colors: parsed,
                     background: backgroundColor,
                     foreground: foregroundColor)
    }

    // MARK: - Hex conversion

    /// Parses `#RRGGBB` or `#RRGGBBAA` (the `#` is optional). Returns `nil` for
    /// any other shape or non-hex digits.
    static func color(fromHex hex: String) -> NSColor? {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6 || value.count == 8,
              let number = UInt64(value, radix: 16) else {
            return nil
        }

        let red: UInt64
        let green: UInt64
        let blue: UInt64
        let alpha: UInt64
        if value.count == 8 {
            red = (number >> 24) & 0xFF
            green = (number >> 16) & 0xFF
            blue = (number >> 8) & 0xFF
            alpha = number & 0xFF
        } else {
            red = (number >> 16) & 0xFF
            green = (number >> 8) & 0xFF
            blue = number & 0xFF
            alpha = 0xFF
        }

        return NSColor(srgbRed: CGFloat(red) / 255.0,
                       green: CGFloat(green) / 255.0,
                       blue: CGFloat(blue) / 255.0,
                       alpha: CGFloat(alpha) / 255.0)
    }

    /// Formats a color as `#RRGGBB`, or `#RRGGBBAA` when it is translucent.
    static func hexString(_ color: NSColor) -> String {
        guard let srgb = color.usingColorSpace(.sRGB) else { return "#000000" }
        let red = Int((srgb.redComponent * 255).rounded())
        let green = Int((srgb.greenComponent * 255).rounded())
        let blue = Int((srgb.blueComponent * 255).rounded())
        let alpha = Int((srgb.alphaComponent * 255).rounded())
        if alpha >= 255 {
            return String(format: "#%02X%02X%02X", red, green, blue)
        }
        return String(format: "#%02X%02X%02X%02X", red, green, blue, alpha)
    }
}

/// Errors raised while writing user themes.
public enum ThemeStoreError: LocalizedError, Equatable {
    /// The requested name belongs to a built-in palette (including System).
    /// Saving it would shadow the built-in in ``ThemeStore/resolvedTheme``
    /// while the theme popups hide it, leaving the file unmanageable.
    case reservedName(String)

    public var errorDescription: String? {
        switch self {
        case .reservedName(let name):
            return "“\(name)” is reserved for a built-in theme. Choose another name."
        }
    }
}

/// Reads and writes user theme files in `Application Support/Hexpad/Themes`.
///
/// A missing, unreadable, or malformed file is skipped rather than failing the
/// caller: a broken theme must never take the editor's palette down with it.
public enum ThemeStore {

    /// Test seam: when set, themes live here instead of Application Support.
    /// Production never sets this; tests point it at a temp dir.
    public static var overrideDirectory: URL?

    /// Directory holding user theme JSON files. Created lazily on access.
    public static var directoryURL: URL {
        let directory = rawDirectory
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true)
        return directory
    }

    private static var rawDirectory: URL {
        if let overrideDirectory { return overrideDirectory }
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Hexpad", isDirectory: true)
            .appendingPathComponent("Themes", isDirectory: true)
    }

    // MARK: - Loading

    /// Every decodable theme file on disk, sorted by display name.
    public static func loadUserThemes() -> [ThemeFile] {
        let directory = rawDirectory
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }

        let themes = urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url -> ThemeFile? in
                guard let data = try? Data(contentsOf: url),
                      let file = try? JSONDecoder().decode(ThemeFile.self, from: data) else {
                    return nil
                }
                return file
            }

        return themes.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// The resolved palette for a saved user theme, or `nil` when none matches
    /// `name` or its colors cannot be parsed.
    public static func theme(named name: String) -> Theme? {
        loadUserThemes().first { $0.name == name }?.theme()
    }

    // MARK: - Writing

    /// Writes (overwriting) the theme file for `file.name`. Refuses a name that
    /// belongs to a built-in palette so a user file can never shadow it.
    public static func save(_ file: ThemeFile) throws {
        guard !isReservedName(file.name) else {
            throw ThemeStoreError.reservedName(file.name)
        }
        let directory = directoryURL
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)

        let target: URL
        if let existing = existingFileURL(for: file.name) {
            target = existing
        } else {
            var candidate = fileURL(for: file.name)
            var suffix = 2
            while FileManager.default.fileExists(atPath: candidate.path) {
                let stored = (try? Data(contentsOf: candidate)).flatMap {
                    try? JSONDecoder().decode(ThemeFile.self, from: $0)
                }
                if stored?.name == file.name { break }
                let base = candidate.deletingPathExtension()
                candidate = base.deletingLastPathComponent()
                    .appendingPathComponent(base.lastPathComponent + "-\(suffix)")
                    .appendingPathExtension("json")
                suffix += 1
            }
            target = candidate
        }
        try data.write(to: target, options: .atomic)
    }

    /// Deletes the user theme named `name`. Returns whether a file was removed.
    public static func delete(name: String) -> Bool {
        guard let url = existingFileURL(for: name) else { return false }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    private static func fileURL(for name: String) -> URL {
        directoryURL
            .appendingPathComponent(fileName(for: name), isDirectory: false)
            .appendingPathExtension("json")
    }

    /// The file on disk whose stored theme name matches `name` exactly. Matching
    /// the JSON name rather than the file name keeps names that sanitize to the
    /// same file name, or differ only by case, from colliding.
    private static func existingFileURL(for name: String) -> URL? {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: rawDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return nil
        }
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(ThemeFile.self, from: data),
                  file.name == name else { continue }
            return url
        }
        return nil
    }

    /// Names owned by the built-in palettes (and the System appearance mode).
    /// Matching is case-insensitive, like the theme popups' collision filter.
    private static func isReservedName(_ name: String) -> Bool {
        let reserved = Set(HexpadTheme.allCases.map { $0.rawValue.lowercased() } + ["system"])
        return reserved.contains(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// Keeps a user-entered name usable as a file name without changing the
    /// name stored inside the JSON.
    private static func fileName(for name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:")
        let sanitized = name
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sanitized.isEmpty ? "Untitled" : sanitized
    }

    // MARK: - Resolution

    /// The palette to paint for a persisted theme preference.
    ///
    /// A user theme wins when its name matches. Otherwise System follows the
    /// supplied appearance and the built-in Light/Dark/Classic/Monokai palettes
    /// resolve exactly as before. An unknown name falls back to Light so a
    /// deleted user theme never leaves the editor unpainted.
    public static func resolvedTheme(preference: String, appearance: NSAppearance) -> Theme {
        if let user = theme(named: preference) { return user }
        if preference == "System" {
            return HexpadTheme.forAppearance(appearance)
        }
        if let builtIn = HexpadTheme(rawValue: preference) {
            return builtIn.theme
        }
        return HexpadTheme.light.theme
    }
}
