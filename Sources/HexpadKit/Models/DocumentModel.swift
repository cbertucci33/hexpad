import AppKit

/// Represents an opened document with text content, file backing, and metadata.
///
/// The document owns the one authoritative buffer (`textStorage`). The editor's
/// NSTextView is attached to this storage through its layout manager, so there
/// is no second copy to keep in sync: typing and programmatic edits (find,
/// replace, line ops, reloads) all mutate the same characters.
///
/// A document restored from a session starts with metadata only; its storage is
/// built on first access to `textStorage`/`text` (see `hydrateIfNeeded()`), so
/// restoring a large session does not block startup on every tab.
public final class DocumentModel: Identifiable, ObservableObject {
    public let id: UUID
    public internal(set) var filePath: URL?

    /// Backing storage for the buffer. `nil` only for a document restored from
    /// a session that has not been displayed yet: the session text is held as a
    /// plain `String` until the tab first needs a buffer (see
    /// ``hydrateIfNeeded()``). Everything outside this class goes through the
    /// computed ``textStorage`` below, which materializes on first access.
    private var backingTextStorage: NSTextStorage?

    /// Session text and the baseline work it still owes, for a document that
    /// was restored lazily. Cleared by ``hydrateIfNeeded()``.
    var pendingContent: PendingSessionContent?

    struct PendingSessionContent {
        let text: String
        /// UTF-16 length computed once while the session is parsed, so tab
        /// sorting never has to bridge the string to measure it.
        let length: Int
        /// A restored dirty buffer must re-read its saved baseline from disk
        /// when it materializes, exactly as `fromSessionData` used to do
        /// eagerly. A clean buffer's baseline is simply its own text.
        let restoresDiskBaseline: Bool
    }

    /// The single source of truth for this document's text.
    ///
    /// For a restored tab this constructs the `NSTextStorage` on first access,
    /// so a large session does not pay for every tab up front. Main thread only,
    /// like the rest of the model.
    public var textStorage: NSTextStorage {
        if let backingTextStorage { return backingTextStorage }
        hydrateIfNeeded()
        guard let storage = backingTextStorage else {
            preconditionFailure("DocumentModel has no backing storage")
        }
        return storage
    }

    /// The buffer if it has already been materialized, without triggering lazy
    /// restore construction. Used by identity lookups that scan every open tab:
    /// comparing a storage notification must not materialize the whole session.
    public var textStorageIfLoaded: NSTextStorage? { backingTextStorage }

    /// False for a session-restored tab whose buffer has not been built yet.
    /// The tab's metadata (name, path, dirty flag, states, order) is always
    /// available immediately; only the characters wait for first display.
    public var isContentLoaded: Bool { pendingContent == nil }

    /// Length the buffer will have once materialized. Equal to
    /// `textStorage.length` for a loaded document, and stays O(1) for a lazy
    /// one so tab sorting by length need not materialize every tab.
    var contentLength: Int {
        if let pendingContent { return pendingContent.length }
        return textStorage.length
    }

    /// Builds the `NSTextStorage` for a lazily restored document. Returns false
    /// when the content was already loaded, so callers can use it as a cheap
    /// idempotent "make sure this tab is ready" step.
    @discardableResult
    public func hydrateIfNeeded() -> Bool {
        guard let pending = pendingContent else { return false }
        pendingContent = nil
        backingTextStorage = NSTextStorage(string: pending.text)
        // Register the dirty/undo observers on the real storage, after its
        // initial fill: the fill is restoration, not a user edit.
        startDirtyObservation()
        if pending.restoresDiskBaseline {
            if let filePath, FileManager.default.fileExists(atPath: filePath.path),
               let onDisk = try? Data(contentsOf: filePath),
               // Decode with the document's own encoding (and strip its BOM):
               // reading UTF-16/CP1252 as UTF-8 used to fail, silently making
               // a restored dirty buffer look clean.
               let savedText = EncodingDetective.decodeForEditing(onDisk, as: encoding) {
                baselineText = savedText
            } else {
                // Untitled restored buffer (or a file that vanished): there is
                // no readable baseline, so treat the whole buffer as unsaved.
                baselineText = ""
            }
        } else {
            baselineText = pending.text
        }
        return true
    }

    public var name: String

    /// Posted after a programmatic mutation of `textStorage`. Typing is
    /// reported by NSTextView through its delegate instead.
    public static let textDidChangeNotification = Notification.Name("DocumentModelTextDidChange")

    /// Posted by `setReadOnly(_:)` so window chrome (menu checkmarks) can follow
    /// the explicit read-only toggle. The notification's object is the document
    /// whose flag changed; read-only is independent of the dirty flag, so this
    /// is deliberately separate from `DocumentModifiedDidChange`.
    public static let readOnlyDidChangeNotification = Notification.Name("DocumentReadOnlyDidChange")

    /// Dirty means the in-memory text differs from what was last saved.
    /// This used to compare the file's on-disk mtime, which ordinary typing
    /// does not change, so a saved file never reported modified and quit-time
    /// autosave skipped it. The in-memory diff remains the truthful signal;
    /// the app's external-change watcher resets the baseline via
    /// `reloadText(_:)` when it replaces a clean buffer.
    public var isModified: Bool { unsavedChanges }

    /// Dirty means the buffer differs from the saved baseline, or a "Convert
    /// to" changed the save encoding or line endings without touching a single
    /// character. Backed by an explicit flag: comparing the whole buffer to the
    /// saved text here made every tab-dirty check O(document), which turned
    /// keystrokes and tab switches into hundreds of milliseconds on large files.
    public var unsavedChanges: Bool { isDirty || saveConversionPending }
    public var isUntitled: Bool { filePath == nil }

    /// Per-document undo stack. The editor swaps its undoManager to this on
    /// tab switch so switching tabs no longer wipes a tab's undo history.
    /// Not persisted: undo stacks intentionally do not survive app restarts.
    public let undoManager = UndoManager()

    /// Monotonic counter of character edits to this document's buffer. Bumped
    /// by the same storage observer that maintains the dirty flag, so typing,
    /// programmatic replacements, reloads and undo all advance it. Callers that
    /// cache work derived from the text (session snapshots, find matches, the
    /// function list) compare it instead of comparing whole strings.
    public private(set) var textRevision: Int = 0

    var baselineText: String = ""
    /// Authoritative O(1) dirty bit. Set by storage character edits (typing and
    /// programmatic replaces), cleared by save/reload. Undo/redo reconcile it
    /// against the baseline; session save gets a cheap repair check.
    var isDirty = false
    private var dirtyObservers: [NSObjectProtocol] = []
    /// Modification date of the on-disk version this buffer was last saved to
    /// (or first loaded from). Persisted with the session so a restored tab can
    /// tell whether the file moved on while the app was closed.
    public internal(set) var savedModificationDate: Date?
    var decodeEncoding: String = "UTF-8"
    /// The encoding the next save writes. `nil` means "same as `encoding`".
    /// "Convert to" sets this without changing the encoding the buffer was
    /// decoded with, so the two menu sections can mark different entries.
    var nextSaveEncoding: String?
    /// True when a "Convert to" changed how the next save serializes the
    /// buffer (encoding or line endings) without editing the text itself.
    /// Persisted with the session: a restored tab must still save with the
    /// bytes the user picked, even if the app was quit before that save.
    var saveConversionPending = false
    var lineEndingStyle: String = "LF"
    var languageName: String = "Plain Text"

    /// True when the backing file starts with a byte order mark. The buffer
    /// never contains the BOM (it is stripped when decoding), so the next save
    /// re-emits one from this flag. Persisted with the session.
    public var keepsBOM: Bool = false

    /// Set when the backing file changed on disk while this buffer held
    /// unsaved edits. The buffer is deliberately kept; this flag records the
    /// conflict so the app can surface it. `setModified(true)` cannot express
    /// this because the document is already dirty.
    public internal(set) var hasExternalChange = false

    /// True when a file-backed document was restored but its backing file no
    /// longer existed on disk. Recomputed at restore; not persisted in session
    /// JSON. Cleared after a successful save recreates the file.
    public var fileMissing: Bool = false

    /// The encoding the buffer was decoded with (shown in the status bar).
    public var encoding: String { decodeEncoding }

    /// The encoding `save()` will write. Usually equals `encoding`, but
    /// "Convert to" can retarget the next save without re-decoding the buffer.
    public var saveEncoding: String { nextSaveEncoding ?? decodeEncoding }

    /// True while a "Convert to" (encoding or line endings) is waiting to
    /// change the bytes the next save writes.
    public var hasPendingSaveConversion: Bool { saveConversionPending }

    /// The line-ending style used when this document is saved: `"CRLF"`,
    /// `"LF"` or `"CR"`. Detected from the initial text unless the caller
    /// declares one explicitly (a restored session or `convertEOL`).
    public var eolType: String { lineEndingStyle }

    public var language: String { languageName }
    public func setLanguage(_ language: String) { languageName = language }

    /// Edit > Read-Only. A read-only buffer rejects editing at the TextKit
    /// delegate seam and at the DocumentModel mutation seam (see
    /// `replaceCharacters`), but stays navigable and copyable. This is the
    /// explicit menu flag only: file-system locking is deliberately out of
    /// scope. Unlike `isModified`, toggling this never marks the buffer dirty.
    public internal(set) var isReadOnly: Bool = false

    /// Per-document editor state (caret, scroll, word wrap, zoom). The model
    /// only stores and persists these values: the app reads and writes them,
    /// and the editor container owns applying them to its TextKit views.
    public var editorState: DocumentEditorState

    /// The user's collapsed fold ranges for this document. Like `editorState`,
    /// the model only stores and persists this value; the app's editor
    /// container owns reading it on unbind and applying it on bind.
    ///
    /// The persisted projection is made of UTF-16 ranges plus kind strings, not
    /// text, so its shape does not change when the document text does. A range
    /// restored into a document whose text changed since the session was saved
    /// is preserved as-is: deciding whether it still refers to a sensible
    /// construct is the app layer's concern, not the model's.
    public var foldState: FoldState

    /// The user's bookmarks for this document. Like `foldState`, the model only
    /// stores and persists this value; the app's editor container owns reading
    /// it on unbind and applying it on bind.
    ///
    /// The persisted projection is made of 1-based logical line numbers plus
    /// optional notes, not text, so its shape does not change when the document
    /// text does. A line restored into a document whose text changed since the
    /// session was saved is preserved as-is: deciding whether it still refers to
    /// a sensible line is the app layer's concern, not the model's.
    public var bookmarkState: BookmarkState

    /// The tab's colour bar (View > Tab > Apply Color 1...5), or `nil` when the
    /// tab has no colour. Stored on the document rather than the tab bar so a
    /// tab dragged to the other pane keeps its colour, and persisted with the
    /// document so a restored session shows the same bars. Values outside
    /// 1...5 are ignored.
    public var tabColorIndex: Int?

    /// Sets both the decode and save encoding. "Convert to" uses
    /// `convertEncoding(to:)` instead so the two can diverge. Read-only is a
    /// no-op: a locked buffer rejects user-facing encoding changes too.
    public func setEncoding(_ encoding: String) {
        guard !isReadOnly else { return }
        decodeEncoding = encoding
        nextSaveEncoding = encoding
    }

    public init(text: String = "", filePath: URL? = nil, encoding: String = "UTF-8", eolType: String? = nil) {
        self.id = UUID()
        self.filePath = filePath
        self.backingTextStorage = NSTextStorage(string: text)
        self.name = filePath?.lastPathComponent ?? "Untitled"
        self.decodeEncoding = encoding
        self.nextSaveEncoding = encoding
        // Preserve the file's existing line endings on the first save. Callers
        // that know better (session restore, explicit conversion) pass a style.
        self.lineEndingStyle = eolType ?? EOLDetective.detect(text)
        self.baselineText = text  // a freshly created doc is clean, saved or not
        self.editorState = DocumentEditorState()
        self.foldState = FoldState()
        self.bookmarkState = BookmarkState()
        if let filePath {
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: filePath.path)
                self.savedModificationDate = attributes[.modificationDate] as? Date
            } catch {}
        }
        startDirtyObservation()
    }

    /// Builds a restored document without its `NSTextStorage`. The session's
    /// text is held until the tab is first displayed (or its text/history is
    /// read), which is what keeps startup restore proportional to the selected
    /// tab rather than to every open tab. `fromSessionData` fills in the
    /// remaining metadata; the dirty/baseline flags it assigns are preserved
    /// until hydration.
    init(lazySessionText text: String,
         restoringDiskBaseline: Bool,
         filePath: URL?,
         name: String,
         encoding: String,
         eolType: String) {
        self.id = UUID()
        self.filePath = filePath
        self.name = name
        self.decodeEncoding = encoding
        self.nextSaveEncoding = encoding
        self.lineEndingStyle = eolType
        self.editorState = DocumentEditorState()
        self.foldState = FoldState()
        self.bookmarkState = BookmarkState()
        self.pendingContent = PendingSessionContent(text: text,
                                                    length: text.utf16.count,
                                                    restoresDiskBaseline: restoringDiskBaseline)
        if let filePath {
            self.savedModificationDate = try? FileManager.default
                .attributesOfItem(atPath: filePath.path)[.modificationDate] as? Date
        }
    }

    /// Independent copy for View > Clone to Other View. Shares the file path and
    /// carries over the per-document state that decides how the tab looks and how
    /// its next save is serialized (language, line endings, BOM, pending
    /// conversion, read-only, tab colour, wrap, zoom, dirty). A fresh id, undo
    /// stack, caret and scroll are deliberate: a clone is a separate buffer, not
    /// a live mirror of the source editor. Keeping this list in one place means a
    /// newly added document field has one obvious spot to be carried over.
    public convenience init(cloneOf other: DocumentModel) {
        self.init(text: other.text,
                  filePath: other.filePath,
                  encoding: other.saveEncoding,
                  eolType: other.eolType)
        self.languageName = other.languageName
        self.saveConversionPending = other.saveConversionPending
        self.keepsBOM = other.keepsBOM
        self.isReadOnly = other.isReadOnly
        self.tabColorIndex = other.tabColorIndex
        self.wordWrapEnabled = other.wordWrapEnabled
        self.zoomScale = other.zoomScale
        if other.unsavedChanges {
            self.isDirty = true
        }
    }

    deinit {
        dirtyObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - Dirty state

    /// Follows the shared storage so typing (which bypasses the model's
    /// replace methods) and every programmatic mutation flip the O(1) flag.
    /// Undo/redo are the one case where the flag can become stale in the clean
    /// direction, so they reconcile against the baseline (user-paced, rare).
    private func startDirtyObservation() {
        guard let storage = backingTextStorage else { return }
        let center = NotificationCenter.default
        dirtyObservers.append(center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification,
            object: storage,
            queue: nil
        ) { [weak self] notification in
            guard let self,
                  let storage = notification.object as? NSTextStorage,
                  storage === self.backingTextStorage,
                  storage.editedMask.contains(.editedCharacters) else { return }
            self.isDirty = true
            self.textRevision &+= 1
        })
        for name in [Notification.Name("NSUndoManagerDidUndoChangeNotification"),
                     Notification.Name("NSUndoManagerDidRedoChangeNotification")] {
            dirtyObservers.append(center.addObserver(
                forName: name,
                object: undoManager,
                queue: nil
            ) { [weak self] _ in
                self?.reconcileDirtyStateFully()
            })
        }
    }

    /// Cheap on-demand repair for callers that persist state (session save):
    /// catches a missed dirty transition without ever comparing full text on a
    /// keystroke path. A length change from the saved baseline can only mean
    /// dirty, so it is safe to promote false -> true here.
    public func reconcileDirtyState() {
        guard !isDirty else { return }
        if textStorage.length != (baselineText as NSString).length {
            isDirty = true
        }
    }

    /// Full comparison, reserved for undo/redo where the text can return
    /// exactly to the saved baseline. Not on any typing path.
    private func reconcileDirtyStateFully() {
        isDirty = text != baselineText
    }

}

public enum DocumentError: Error, LocalizedError {
    case noFilePath
    case saveFailed(String)
    case fileNotFound(URL)

    public var errorDescription: String? {
        switch self {
        case .noFilePath: return "No file path available"
        case .saveFailed(let msg): return "Save failed: \(msg)"
        case .fileNotFound(let url): return "File not found: \(url.path)"
        }
    }
}
