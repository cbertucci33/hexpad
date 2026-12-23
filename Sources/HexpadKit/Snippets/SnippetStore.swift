import Foundation

/// A reusable text snippet that can be inserted by trigger.
public struct Snippet: Equatable, Codable {
    public var title: String
    public var trigger: String
    public var body: String

    public init(title: String, trigger: String, body: String) {
        self.title = title
        self.trigger = trigger
        self.body = body
    }
}

/// Reads and writes the user's saved snippets.
///
/// Snippets live in `Application Support/Hexpad/snippets.json` as a JSON array.
/// A missing, unreadable, or malformed file yields no snippets, and an
/// individually malformed entry is skipped so one corrupt record cannot discard
/// the rest.
public enum SnippetStore {

    public static let maxSnippets = 500
    public static let maxTriggerLength = 32
    public static let maxBodyBytes = 4096

    /// Test seam: when set, snippets.json lives here instead of Application
    /// Support. Production never sets this; tests point it at a temp dir.
    public static var overrideDirectory: URL?

    private static var appSupportDir: URL {
        if let override = overrideDirectory { return override }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Hexpad")
    }

    public static var fileURL: URL {
        appSupportDir.appendingPathComponent("snippets.json")
    }

    // MARK: - Loading

    /// Loads every well-formed saved snippet, in file order.
    ///
    /// Entries are decoded one at a time so a single corrupt record cannot
    /// discard the rest of the file. Anything that is not a JSON array (or an
    /// entry that is not a snippet object) is ignored. Entries whose title or
    /// trigger is empty are skipped.
    public static func load() -> [Snippet] {
        guard let data = try? Data(contentsOf: fileURL),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let entries = raw as? [Any] else {
            return []
        }

        let decoder = JSONDecoder()
        var snippets: [Snippet] = []
        for entry in entries {
            // `data(withJSONObject:)` raises (not throws) on non-container
            // values such as a bare string, so screen them out first.
            guard JSONSerialization.isValidJSONObject(entry),
                  let entryData = try? JSONSerialization.data(withJSONObject: entry),
                  let snippet = try? decoder.decode(Snippet.self, from: entryData),
                  !snippet.title.isEmpty,
                  !snippet.trigger.isEmpty else {
                continue
            }
            snippets.append(snippet)
        }
        return snippets
    }

    // MARK: - Saving

    /// Replaces the whole saved list.
    ///
    /// Throws if `snippets.count > maxSnippets`.
    public static func save(_ snippets: [Snippet]) throws {
        guard snippets.count <= maxSnippets else {
            throw SnippetStoreError.tooManySnippets(count: snippets.count, max: maxSnippets)
        }
        try write(snippets)
    }

    /// Validates a snippet and returns a non-empty error message when invalid.
    public static func validate(_ snippet: Snippet) -> String? {
        if snippet.title.isEmpty {
            return "Title must not be empty."
        }
        if snippet.trigger.isEmpty {
            return "Trigger must not be empty."
        }
        if snippet.trigger.count > maxTriggerLength {
            return "Trigger must be at most \(maxTriggerLength) characters."
        }
        if snippet.body.utf8.count > maxBodyBytes {
            return "Body must be at most \(maxBodyBytes) bytes."
        }
        return nil
    }

    private static func write(_ snippets: [Snippet]) throws {
        try FileManager.default.createDirectory(at: appSupportDir,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snippets)
        try data.write(to: fileURL, options: .atomic)
    }
}

public enum SnippetStoreError: Error, Equatable {
    case tooManySnippets(count: Int, max: Int)
}
