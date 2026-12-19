import Foundation

/// Errors raised while persisting user-defined languages.
public enum UserDefineLangStoreError: Error, Equatable {
    /// A language cannot be saved without a name.
    case emptyName
    /// `userDefineLang.xml` exists but could not be read or parsed. Saving
    /// over it would silently discard the languages already stored there.
    case unreadableExistingFile
}

/// Reads and writes user-defined languages in `Application Support/Hexpad`.
///
/// Listing reuses ``UserDefineLang/loadAll(from:)`` so languages dropped into
/// `userDefineLangs/` by Notepad++ still show up. Edits (save, remove, import)
/// are applied to the main `userDefineLang.xml` only: rewriting that file must
/// not duplicate entries that live in the subdirectory.
public enum UserDefineLangStore {

    /// Test seam: when set, UDL files live here instead of Application
    /// Support. Production never sets this.
    public static var overrideDirectory: URL?

    /// Directory holding `userDefineLang.xml` and `userDefineLangs/`.
    public static var directoryURL: URL {
        if let overrideDirectory { return overrideDirectory }
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Hexpad", isDirectory: true)
    }

    /// The main definition file edited by the dialog.
    public static var definitionFileURL: URL {
        directoryURL.appendingPathComponent("userDefineLang.xml")
    }

    // MARK: - Loading

    private static var cache: [UserDefineLang]?

    /// Discards the cached catalog so the next lookup reloads from disk.
    public static func invalidateCache() {
        cache = nil
    }

    /// Every language visible to the app: the main file plus the XML files in
    /// `userDefineLangs/`.
    public static func loadAll() -> [UserDefineLang] {
        let languages = UserDefineLang.loadAll(from: directoryURL)
        cache = languages
        return languages
    }

    /// The cached catalog, reloaded from disk when empty.
    private static func cachedLanguages() -> [UserDefineLang] {
        if let cache { return cache }
        return loadAll()
    }

    /// Names of all known user-defined languages, in catalog order.
    public static func allNames() -> [String] {
        cachedLanguages().map(\.name)
    }

    /// The user-defined language with `name`, or `nil` when none matches.
    /// Matching is case-sensitive. Reloads the catalog when it is empty.
    public static func definition(named name: String) -> UserDefineLang? {
        cachedLanguages().first { $0.name == name }
    }

    /// Name of a user-defined language whose extension list matches the file
    /// name's extension (case-insensitive; UDL extensions carry no leading dot),
    /// or `nil` when no UDL claims the extension.
    public static func languageName(forFileName name: String) -> String? {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty else { return nil }
        let lower = ext.lowercased()
        return cachedLanguages().first { lang in
            lang.extensions.contains { $0.lowercased() == lower }
        }?.name
    }

    // MARK: - Saving

    /// Replace the language with the same name in `userDefineLang.xml`, or
    /// append it when the name is new. Every other stored language is kept.
    public static func save(_ language: UserDefineLang) throws {
        guard !language.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw UserDefineLangStoreError.emptyName
        }
        var languages = try mainFileLanguages()
        if let index = languages.firstIndex(where: { $0.name == language.name }) {
            languages[index] = language
        } else {
            languages.append(language)
        }
        try write(languages)
        SyntaxTokenizer.invalidateUserDefineLangCache(named: language.name)
    }

    /// Delete the language with `name` from `userDefineLang.xml`, leaving the
    /// rest untouched. Removing a name that is not stored is a no-op.
    public static func remove(name: String) throws {
        var languages = try mainFileLanguages()
        languages.removeAll { $0.name == name }
        try write(languages)
        SyntaxTokenizer.invalidateUserDefineLangCache(named: name)
    }

    /// Rewrite `userDefineLang.xml` with exactly `languages`.
    public static func write(_ languages: [UserDefineLang]) throws {
        try FileManager.default.createDirectory(at: directoryURL,
                                                withIntermediateDirectories: true)
        let body = languages.map { $0.xmlEntry() }.joined(separator: "\n")
        let xml = "<NotepadPlus>\n" + (body.isEmpty ? "" : body + "\n") + "</NotepadPlus>\n"
        try xml.write(to: definitionFileURL, atomically: true, encoding: .utf8)
        invalidateCache()
        SyntaxTokenizer.invalidateUserDefineLangCache()
    }

    // MARK: - Import / export

    /// Parse a UDL XML file and merge every language it contains into the
    /// store, replacing same-named entries. Returns what was parsed.
    public static func importXML(from url: URL) throws -> [UserDefineLang] {
        let data = try Data(contentsOf: url)
        guard let xml = String(data: data, encoding: .utf8) else {
            throw UserDefineLangError.invalidXML
        }
        let languages = try UserDefineLang.parse(xml: xml)
        for language in languages {
            try save(language)
        }
        // save() invalidates per-name and write() invalidates all, but keep an
        // explicit post-import invalidation so imported UDLs recompile on next use.
        SyntaxTokenizer.invalidateUserDefineLangCache()
        return languages
    }

    /// Write one language as a standalone, re-importable UDL document.
    public static func exportXML(_ language: UserDefineLang, to url: URL) throws {
        let xml = "<NotepadPlus>\n\(language.xmlEntry())\n</NotepadPlus>\n"
        try xml.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Helpers

    /// Languages stored in the main file only. A missing file is empty; an
    /// unreadable one throws so a save never overwrites it with partial data.
    private static func mainFileLanguages() throws -> [UserDefineLang] {
        guard FileManager.default.fileExists(atPath: definitionFileURL.path) else {
            return []
        }
        guard let xml = try? String(contentsOf: definitionFileURL, encoding: .utf8),
              let languages = try? UserDefineLang.parse(xml: xml) else {
            throw UserDefineLangStoreError.unreadableExistingFile
        }
        return languages
    }
}
