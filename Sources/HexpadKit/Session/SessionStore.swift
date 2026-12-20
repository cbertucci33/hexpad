import Foundation

/// An explicit session file existed but was not a Snapshot this build can read.
/// `restore()` swallows this and starts empty; `loadSnapshot(from:)` throws so
/// File > Load Session… can report the failure instead of silently replacing
/// the workspace with nothing.
public enum SessionFileError: Error, Equatable {
    case invalidFormat
}

/// Manages session state persistence
public final class SessionStore {

    /// Test seam: when set, session.json lives here instead of Application Support.
    /// Production code never sets this; tests point it at a temp dir for isolation.
    public static var overrideDirectory: URL?

    /// How long a dirty session waits before the coalesced write runs.
    /// Callers that need a different cadence may pass an explicit delay to
    /// `scheduleSave`, or write immediately with `save`/`flush`.
    public static var debounceInterval: TimeInterval = 2.0

    private static var appSupportDir: URL {
        if let override = overrideDirectory { return override }
        // App-hosted XCTest runs the real app delegate, which now schedules
        // session saves from ordinary document notifications. Without an
        // explicit override those writes must not land in the developer's live
        // session, so tests get a per-process temp directory instead.
        if NSClassFromString("XCTestCase") != nil {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("HexpadSessionTestHost-\(ProcessInfo.processInfo.processIdentifier)")
        }
        return (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Hexpad")
    }

    private static var sessionFile: URL {
        appSupportDir.appendingPathComponent("session.json")
    }

    // MARK: - Snapshots

    /// A session ready to write: serialized tab dictionaries plus the selected
    /// index.
    ///
    /// Snapshots are built on the main thread from the live models (see
    /// `DocumentModel.toSessionData()`), and `SessionStore` only ever reads the
    /// finished values. The write queue therefore never touches
    /// `DocumentModel`/`NSTextStorage`, which are main-thread objects owned by
    /// the editor.
    public struct Snapshot {
        public let tabs: [[String: Any]]
        public let selectedIndex: Int
        public let secondaryTabs: [[String: Any]]
        public let secondarySelectedIndex: Int?
        /// Per-window snapshots (primary first, then extras). Each entry uses
        /// the same keys as a top-level window: tabs/selectedIndex and optional
        /// secondaryTabs/secondarySelectedIndex. Empty when only one window.
        public let windows: [[String: Any]]

        public init(tabs: [[String: Any]],
                    selectedIndex: Int,
                    secondaryTabs: [[String: Any]] = [],
                    secondarySelectedIndex: Int? = nil,
                    windows: [[String: Any]] = []) {
            self.tabs = tabs
            self.selectedIndex = selectedIndex
            self.secondaryTabs = secondaryTabs
            self.secondarySelectedIndex = secondarySelectedIndex
            self.windows = windows
        }

        /// Serializes `tabs` immediately, on the calling thread.
        ///
        /// Must be called on the main thread: it captures each document's
        /// session text. Clean tabs and not-yet-materialized restored tabs are
        /// referenced without a whole-buffer copy; only a dirty buffer is
        /// copied, because reading its `NSTextStorage` from the write queue
        /// would race the editor.
        public static func make(from tabs: TabStore) -> Snapshot {
            Snapshot(tabs: tabs.toSessionData(), selectedIndex: tabs.selectedIndex)
        }
    }

    // MARK: - Explicit Session Files (P16d-2)

    /// Writes `snapshot` to a user-chosen session file.
    ///
    /// This is the same JSON Snapshot format the auto-save workspace file uses:
    /// both paths go through ``snapshotJSONData(_:mergingInto:)``, so a saved
    /// `.session` file is byte-compatible with `session.json`. Unlike the
    /// workspace writer this does not merge a `recents` key — an explicit file
    /// is a portable workspace, not the app's global state.
    public static func saveSnapshot(_ snapshot: Snapshot, to url: URL) throws {
        let data = try snapshotJSONData(snapshot)
        try data.write(to: url, options: .atomic)
    }

    /// Reads a Snapshot from a user-chosen session file. Throws on a missing,
    /// unreadable or wrongly shaped file so the caller can keep the current
    /// workspace in place.
    public static func loadSnapshot(from url: URL) throws -> Snapshot {
        let data = try Data(contentsOf: url)
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tabs = dict["tabs"] as? [[String: Any]],
              let selectedIndex = dict["selectedIndex"] as? Int else {
            throw SessionFileError.invalidFormat
        }
        let secondaryTabs = dict["secondaryTabs"] as? [[String: Any]] ?? []
        let secondarySelectedIndex = dict["secondarySelectedIndex"] as? Int
        let windows = dict["windows"] as? [[String: Any]] ?? []
        return Snapshot(tabs: tabs,
                        selectedIndex: selectedIndex,
                        secondaryTabs: secondaryTabs,
                        secondarySelectedIndex: secondarySelectedIndex,
                        windows: windows)
    }

    /// The one encoder for both the workspace file and explicit session files.
    /// `existing` lets the workspace writer preserve unrelated keys (notably
    /// `recents`) without a second JSONSerialization call that could drift.
    private static func snapshotJSONData(_ snapshot: Snapshot,
                                         mergingInto existing: [String: Any] = [:]) throws -> Data {
        var dict = existing
        dict["tabs"] = snapshot.tabs
        dict["selectedIndex"] = snapshot.selectedIndex
        if snapshot.secondaryTabs.isEmpty {
            dict.removeValue(forKey: "secondaryTabs")
        } else {
            dict["secondaryTabs"] = snapshot.secondaryTabs
        }
        if let secondarySelectedIndex = snapshot.secondarySelectedIndex {
            dict["secondarySelectedIndex"] = secondarySelectedIndex
        } else {
            dict.removeValue(forKey: "secondarySelectedIndex")
        }
        // A primary-window-only (single-window) debounced save carries an empty
        // windows list, but the on-disk session may already contain a multi-window
        // snapshot written by the merged quit save. Removing the key in that case
        // would drop the other windows; preserve it instead. Explicit session file
        // saves pass existing = [:], so they still omit an empty windows key.
        if snapshot.windows.isEmpty {
            if existing["windows"] == nil {
                dict.removeValue(forKey: "windows")
            }
            // else: preserve existing["windows"]
        } else {
            dict["windows"] = snapshot.windows
        }
        return try JSONSerialization.data(withJSONObject: dict)
    }

    // MARK: - Write Scheduling

    /// All file mutations run on this serial queue. Serialization is what keeps
    /// a debounced write from overlapping an explicit save, and it means the
    /// read-modify-write of session.json can never lose keys to a concurrent
    /// writer.
    private static let queue = DispatchQueue(label: "com.hexpad.session-store")

    private static var pendingWorkItem: DispatchWorkItem?
    private static var pendingSnapshot: Snapshot?
    private static var pendingGeneration: UInt64 = 0
    private static var dirty = false
    private static var lastError: Error?

    /// True while a scheduled write is waiting to run.
    public static var hasPendingChanges: Bool {
        queue.sync { dirty }
    }

    /// The most recent error from a scheduled (non-throwing) flush, if any.
    public static var lastWriteError: Error? {
        queue.sync { lastError }
    }

    /// Mark the session dirty immediately, without supplying a snapshot.
    /// Callers that debounce snapshot construction use this so
    /// ``hasPendingChanges`` becomes true as soon as the edit happens; the
    /// later ``scheduleSave(_:after:)`` supplies the finished snapshot.
    public static func markPending() {
        queue.async {
            dirty = true
        }
    }

    /// Mark the session dirty and coalesce writes: rapid change events collapse
    /// into a single write once the debounce interval has elapsed. The latest
    /// snapshot wins, so the flush persists the newest state.
    public static func scheduleSave(_ snapshot: Snapshot, after delay: TimeInterval? = nil) {
        let interval = max(0, delay ?? debounceInterval)
        queue.async {
            pendingSnapshot = snapshot
            dirty = true
            pendingGeneration &+= 1
            let generation = pendingGeneration

            pendingWorkItem?.cancel()
            // The generation check makes a cancelled item a no-op even if
            // dispatch still delivers it after cancellation.
            let item = DispatchWorkItem {
                guard generation == pendingGeneration, dirty else { return }
                do {
                    try flushLocked()
                    lastError = nil
                } catch {
                    lastError = error
                }
            }
            pendingWorkItem = item
            queue.asyncAfter(deadline: .now() + interval, execute: item)
        }
    }

    /// Convenience for callers holding a `TabStore`. The store is serialized
    /// synchronously on the calling thread so the write queue never reads a
    /// live document. Main thread only.
    public static func scheduleSave(_ tabs: TabStore, after delay: TimeInterval? = nil) {
        scheduleSave(Snapshot.make(from: tabs), after: delay)
    }

    /// Write any pending dirty state now. Explicit save/close paths use this so
    /// quitting never waits for the debounce timer.
    public static func flush() throws {
        try queue.sync {
            try flushLocked()
        }
    }

    /// Drop pending dirty state without writing (e.g. the window was discarded).
    public static func cancelScheduledSave() {
        queue.sync {
            cancelPendingLocked()
        }
    }

    // MARK: - Session State

    /// Save session state immediately, superseding any scheduled write.
    public static func save(_ snapshot: Snapshot) throws {
        try queue.sync {
            cancelPendingLocked()
            try writeSessionLocked(snapshot)
        }
    }

    /// Convenience for callers holding a `TabStore`. Serialized on the calling
    /// thread, on the same main-thread contract as `scheduleSave(_ tabs:)`.
    public static func save(_ tabs: TabStore) throws {
        try save(Snapshot.make(from: tabs))
    }

    /// Restore session state. Parsing happens on the write queue (plain JSON);
    /// tab metadata is restored on the calling (main) thread. Each restored
    /// document materializes its `NSTextStorage` (and, for a dirty file-backed
    /// tab, reads its saved baseline) on first display, so startup pays for the
    /// selected tab rather than for every tab.
    public static func restore() -> (tabs: TabStore, selectedIndex: Int)? {
        guard let snapshot = restoreSnapshot() else { return nil }
        return (TabStore.fromSessionData(snapshot.tabs), snapshot.selectedIndex)
    }

    /// Restores the full workspace snapshot, including secondary-group tabs.
    /// Returns nil when no session file exists or it cannot be parsed.
    public static func restoreSnapshot() -> Snapshot? {
        // Parsing uses loadSnapshot(from:) so startup restore and explicit
        // session loading can never disagree about the file format.
        return queue.sync {
            guard FileManager.default.fileExists(atPath: sessionFile.path) else { return nil }
            do {
                return try loadSnapshot(from: sessionFile)
            } catch {
                return nil
            }
        }
    }

    /// Clear saved session
    public static func clear() throws {
        try queue.sync {
            cancelPendingLocked()
            try FileManager.default.removeItem(at: sessionFile)
        }
    }

    // MARK: - Recent Files

    /// Load recent file paths from session.json (most recent first)
    public static func loadRecents() -> [String] {
        queue.sync {
            guard FileManager.default.fileExists(atPath: sessionFile.path) else { return [] }
            do {
                let data = try Data(contentsOf: sessionFile)
                guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let recents = dict["recents"] as? [String] else {
                    return []
                }
                return recents
            } catch {
                return []
            }
        }
    }

    /// Save recent file paths to session.json (preserving existing tabs/selectedIndex)
    public static func saveRecents(_ paths: [String]) throws {
        try queue.sync {
            try FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)

            var data = readExistingLocked()
            data["recents"] = paths

            let jsonData = try JSONSerialization.data(withJSONObject: data)
            try writeAtomicallyLocked(jsonData, to: sessionFile)
        }
    }

    // MARK: - Private

    /// Must run on `queue`.
    private static func flushLocked() throws {
        pendingWorkItem?.cancel()
        pendingWorkItem = nil

        guard dirty, let snapshot = pendingSnapshot else { return }
        try writeSessionLocked(snapshot)
        dirty = false
        pendingSnapshot = nil
        lastError = nil
    }

    /// Must run on `queue`.
    private static func cancelPendingLocked() {
        pendingGeneration &+= 1
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        pendingSnapshot = nil
        dirty = false
    }

    /// Must run on `queue`. Reads only the already-serialized snapshot.
    private static func writeSessionLocked(_ snapshot: Snapshot) throws {
        try FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)

        // Preserve keys written by other writers (e.g. "recents" from
        // saveRecents). The shared encoder keeps this byte format identical to
        // an explicit session file's.
        let jsonData = try snapshotJSONData(snapshot, mergingInto: readExistingLocked())
        try writeAtomicallyLocked(jsonData, to: sessionFile)
    }

    /// Must run on `queue`.
    private static func readExistingLocked() -> [String: Any] {
        guard FileManager.default.fileExists(atPath: sessionFile.path),
              let existing = try? Data(contentsOf: sessionFile),
              let dict = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
            return [:]
        }
        return dict
    }

    /// Writes `data` to a sibling temp file, then renames it over `url`. A
    /// failure at any point leaves the previous file (or no file) in place and
    /// never exposes a half-written session.json.
    ///
    /// Must run on `queue`.
    private static func writeAtomicallyLocked(_ data: Data, to url: URL) throws {
        let tempURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try data.write(to: tempURL)
        try beforeCommit?()

        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: url)
        }
    }

    /// Test seam: runs after the temp file is complete but before it replaces
    /// the live file. Production never sets this; tests use it for failpoints.
    internal static var beforeCommit: (() throws -> Void)?
}
