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
    public private(set) var filePath: URL?

    /// Backing storage for the buffer. `nil` only for a document restored from
    /// a session that has not been displayed yet: the session text is held as a
    /// plain `String` until the tab first needs a buffer (see
    /// ``hydrateIfNeeded()``). Everything outside this class goes through the
    /// computed ``textStorage`` below, which materializes on first access.
    private var backingTextStorage: NSTextStorage?

    /// Session text and the baseline work it still owes, for a document that
    /// was restored lazily. Cleared by ``hydrateIfNeeded()``.
    private var pendingContent: PendingSessionContent?

    private struct PendingSessionContent {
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
                _originalText = savedText
            } else {
                // Untitled restored buffer (or a file that vanished): there is
                // no readable baseline, so treat the whole buffer as unsaved.
                _originalText = ""
            }
        } else {
            _originalText = pending.text
        }
        return true
    }

    /// Convenience view of the shared buffer. Assigning routes through
    /// `textStorage` and registers undo like any other edit.
    public var text: String {
        get { textStorage.string }
        set { replaceAllText(with: newValue) }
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
    public var unsavedChanges: Bool { _isDirty || _saveConversionPending }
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
    
    private var _originalText: String = ""
    /// Authoritative O(1) dirty bit. Set by storage character edits (typing and
    /// programmatic replaces), cleared by save/reload. Undo/redo reconcile it
    /// against the baseline; session save gets a cheap repair check.
    private var _isDirty = false
    private var dirtyObservers: [NSObjectProtocol] = []
    /// Modification date of the on-disk version this buffer was last saved to
    /// (or first loaded from). Persisted with the session so a restored tab can
    /// tell whether the file moved on while the app was closed.
    public private(set) var savedModificationDate: Date?
    private var _encoding: String = "UTF-8"
    /// The encoding the next save writes. `nil` means "same as `encoding`".
    /// "Convert to" sets this without changing the encoding the buffer was
    /// decoded with, so the two menu sections can mark different entries.
    private var _saveEncoding: String?
    /// True when a "Convert to" changed how the next save serializes the
    /// buffer (encoding or line endings) without editing the text itself.
    /// Persisted with the session: a restored tab must still save with the
    /// bytes the user picked, even if the app was quit before that save.
    private var _saveConversionPending = false
    private var _eolType: String = "LF"
    private var _language: String = "Plain Text"

    /// True when the backing file starts with a byte order mark. The buffer
    /// never contains the BOM (it is stripped when decoding), so the next save
    /// re-emits one from this flag. Persisted with the session.
    public var keepsBOM: Bool = false

    /// Set when the backing file changed on disk while this buffer held
    /// unsaved edits. The buffer is deliberately kept; this flag records the
    /// conflict so the app can surface it. `setModified(true)` cannot express
    /// this because the document is already dirty.
    public private(set) var hasExternalChange = false

    /// True when a file-backed document was restored but its backing file no
    /// longer existed on disk. Recomputed at restore; not persisted in session
    /// JSON. Cleared after a successful save recreates the file.
    public var fileMissing: Bool = false
    
    /// The encoding the buffer was decoded with (shown in the status bar).
    public var encoding: String { _encoding }

    /// The encoding `save()` will write. Usually equals `encoding`, but
    /// "Convert to" can retarget the next save without re-decoding the buffer.
    public var saveEncoding: String { _saveEncoding ?? _encoding }

    /// True while a "Convert to" (encoding or line endings) is waiting to
    /// change the bytes the next save writes.
    public var hasPendingSaveConversion: Bool { _saveConversionPending }

    /// The line-ending style used when this document is saved: `"CRLF"`,
    /// `"LF"` or `"CR"`. Detected from the initial text unless the caller
    /// declares one explicitly (a restored session or `convertEOL`).
    public var eolType: String { _eolType }

    public var language: String { _language }
    public func setLanguage(_ language: String) { _language = language }

    /// Edit > Read-Only. A read-only buffer rejects editing at the TextKit
    /// delegate seam and at the DocumentModel mutation seam (see
    /// `replaceCharacters`), but stays navigable and copyable. This is the
    /// explicit menu flag only: file-system locking is deliberately out of
    /// scope. Unlike `isModified`, toggling this never marks the buffer dirty.
    public private(set) var isReadOnly: Bool = false

    /// Flips the explicit read-only flag and publishes the change so menus can
    /// refresh their checkmarks. The editor veto reads `isReadOnly`, so no
    /// rebind is needed here.
    public func setReadOnly(_ readOnly: Bool) {
        isReadOnly = readOnly
        NotificationCenter.default.post(name: Self.readOnlyDidChangeNotification, object: self)
    }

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

    public var caretRange: NSRange {
        get { editorState.caretRange }
        set { editorState.caretRange = newValue }
    }

    public var scrollOffset: CGPoint {
        get { editorState.scrollOffset }
        set { editorState.scrollOffset = newValue }
    }

    public var wordWrapEnabled: Bool {
        get { editorState.wordWrapEnabled }
        set { editorState.wordWrapEnabled = newValue }
    }

    public var zoomScale: CGFloat {
        get { editorState.zoomScale }
        set { editorState.zoomScale = newValue }
    }

    /// Sets both the decode and save encoding. "Convert to" uses
    /// `convertEncoding(to:)` instead so the two can diverge. Read-only is a
    /// no-op: a locked buffer rejects user-facing encoding changes too.
    public func setEncoding(_ encoding: String) {
        guard !isReadOnly else { return }
        _encoding = encoding
        _saveEncoding = encoding
    }
    
    public init(text: String = "", filePath: URL? = nil, encoding: String = "UTF-8", eolType: String? = nil) {
        self.id = UUID()
        self.filePath = filePath
        self.backingTextStorage = NSTextStorage(string: text)
        self.name = filePath?.lastPathComponent ?? "Untitled"
        self._encoding = encoding
        self._saveEncoding = encoding
        // Preserve the file's existing line endings on the first save. Callers
        // that know better (session restore, explicit conversion) pass a style.
        self._eolType = eolType ?? EOLDetective.detect(text)
        self._originalText = text  // a freshly created doc is clean, saved or not
        self.editorState = DocumentEditorState()
        self.foldState = FoldState()
        self.bookmarkState = BookmarkState()
        if let filePath {
            do {
                self.savedModificationDate = try FileManager.default.attributesOfItem(atPath: filePath.path)[.modificationDate] as? Date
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
    private init(lazySessionText text: String,
                 restoringDiskBaseline: Bool,
                 filePath: URL?,
                 name: String,
                 encoding: String,
                 eolType: String) {
        self.id = UUID()
        self.filePath = filePath
        self.name = name
        self._encoding = encoding
        self._saveEncoding = encoding
        self._eolType = eolType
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
        self._language = other._language
        self._saveConversionPending = other._saveConversionPending
        self.keepsBOM = other.keepsBOM
        self.isReadOnly = other.isReadOnly
        self.tabColorIndex = other.tabColorIndex
        self.wordWrapEnabled = other.wordWrapEnabled
        self.zoomScale = other.zoomScale
        if other.unsavedChanges {
            self._isDirty = true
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
            self._isDirty = true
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
        guard !_isDirty else { return }
        if textStorage.length != (_originalText as NSString).length {
            _isDirty = true
        }
    }

    /// Full comparison, reserved for undo/redo where the text can return
    /// exactly to the saved baseline. Not on any typing path.
    private func reconcileDirtyStateFully() {
        _isDirty = text != _originalText
    }

    // MARK: - Text mutation

    /// Replaces `range` in the shared buffer and registers the change on this
    /// document's undo stack. All programmatic edits go through here so the
    /// attached editor shows them immediately and Cmd+Z can revert them.
    ///
    /// Read-only is the user's lock (`setReadOnly(_:)`): while the document is
    /// read-only this is a no-op — no buffer change, no dirty flag, no
    /// ``textDidChangeNotification``. Every user-facing caller (registry
    /// commands, macro replay, find-and-replace, the `text` setter, line ops,
    /// multi-select) funnels through here, so they are rejected together,
    /// matching the AppKit typing veto. The loader seam
    /// (``replaceCharactersUnchecked(_:with:)``, used by `reloadText(_:)` and
    /// the undo closure) bypasses the lock because it is not a fresh user edit.
    public func replaceCharacters(in range: NSRange, with replacement: String) {
        guard !isReadOnly else { return }
        replaceCharactersUnchecked(in: range, with: replacement)
    }

    /// The unchecked twin of ``replaceCharacters(in:with:)`` — the seam the
    /// loader paths use, because they are not user edits. Only `reloadText(_:)`
    /// and the undo closure below may call this; user-facing mutations must go
    /// through the guarded `replaceCharacters`.
    /// - Parameter registersUndo: pass `false` for watcher-driven reloads that
    ///   must not grow the undo stack (a tailed log would otherwise retain one
    ///   full-buffer undo entry per append). User-initiated edits keep the
    ///   default. The undo closure always re-registers through the default so
    ///   undoing a reload is itself redoable.
    func replaceCharactersUnchecked(in range: NSRange,
                                    with replacement: String,
                                    registersUndo: Bool = true) {
        let current = textStorage.string as NSString
        let length = current.length
        guard range.location != NSNotFound,
              range.location >= 0, range.length >= 0,
              range.location <= length,
              range.length <= length - range.location else { return }

        let oldText = current.substring(with: range)
        guard oldText != replacement else { return }

        if registersUndo {
            undoManager.registerUndo(withTarget: self) { doc in
                // Registering while undoing turns this call into the matching
                // redo. The unchecked path is required: undo must still revert
                // an edit after the user toggles read-only, while forward edits
                // stay guarded.
                doc.replaceCharactersUnchecked(in: NSRange(location: range.location,
                                                           length: (replacement as NSString).length),
                                               with: oldText)
            }
        }
        textStorage.replaceCharacters(in: range, with: replacement)
        _isDirty = true
        NotificationCenter.default.post(name: Self.textDidChangeNotification, object: self)
    }

    /// Replaces the whole buffer through the shared storage, preserving undo.
    public func replaceAllText(with newText: String) {
        replaceCharacters(in: NSRange(location: 0, length: (textStorage.string as NSString).length),
                          with: newText)
    }

    /// Loads on-disk text as the new clean baseline. Observers see the final
    /// baseline in the single notification instead of a transient dirty state.
    ///
    /// The loader seam: this bypasses the read-only guard (via
    /// `replaceCharactersUnchecked`) because reloading the buffer from disk or
    /// the session store is not a user edit. User-facing mutations are blocked
    /// by `replaceCharacters`.
    /// Reloads the buffer from disk. Replaces text only; line-keyed state
    /// (bookmarks, fold state, token styles) is PRESERVED — reload is an
    /// explicit user action that refreshes content, not a reset of markings.
    ///
    /// - Parameter registersUndo: File > Reload and "Encode in" keep the
    ///   default (`true`), so an explicit reload stays one undo step. The
    ///   external-change watcher passes `false`: tail mode appends repeatedly
    ///   and each full-buffer undo entry would retain the previous text
    ///   forever. The watcher also clears the document's existing
    ///   undo stack after such a reload, because those entries capture ranges
    ///   from the buffer being replaced. The buffer still becomes the clean
    ///   baseline.
    public func reloadText(_ newText: String, registersUndo: Bool = true) {
        _originalText = newText
        _saveConversionPending = false
        hasExternalChange = false
        replaceCharactersUnchecked(in: NSRange(location: 0,
                                               length: (textStorage.string as NSString).length),
                                   with: newText,
                                   registersUndo: registersUndo)
        // replaceCharactersUnchecked marks the buffer dirty through the
        // storage observer; the on-disk text it just loaded is the clean baseline.
        _isDirty = false
    }
    
    public func setModified(_ modified: Bool) {
        if modified {
            _isDirty = true
            return
        }
        self._originalText = self.text
        _isDirty = false
        self._saveConversionPending = false
        self.hasExternalChange = false
        if let filePath {
            self.savedModificationDate = try? FileManager.default.attributesOfItem(atPath: filePath.path)[.modificationDate] as? Date
        }
    }

    /// Records that the backing file changed on disk while this buffer had
    /// unsaved edits. The buffer is kept, so dirty state is already true;
    /// this flag is the only observable change such a conflict can make.
    /// Cleared by `reloadText(_:)` (an explicit reload) and by saving.
    public func noteExternalChange() {
        hasExternalChange = true
    }
    
    public func save() throws {
        guard let filePath else {
            throw DocumentError.noFilePath
        }
        try encodedData().write(to: filePath, options: .atomic)
        self.fileMissing = false
        self.setModified(false)
    }
    
    public func saveAs(to url: URL) throws {
        try encodedData().write(to: url, options: .atomic)
        self.filePath = url
        self.name = url.lastPathComponent
        self.fileMissing = false
        self.setModified(false)
    }

    /// Encodes the buffer for disk using the document's encoding and declared
    /// line-ending style. The editor stores newlines as LF internally, so the
    /// text is converted back to `eolType` here; otherwise every save would
    /// silently rewrite CRLF/CR files as LF.
    private func encodedData() throws -> Data {
        let enc = String.Encoding(rawValue: EncodingDetective.nsEncoding(from: self.saveEncoding))
        let serialized = EOLDetective.converting(self.text, to: self.eolType)
        guard let data = serialized.data(using: enc) else {
            throw DocumentError.saveFailed("cannot encode text as \(self.saveEncoding)")
        }
        // The buffer never holds the BOM (open/decode strip it), so a file
        // that came with one gets it back here. Foundation's native-order
        // UTF-16/UTF-32 encoders emit their own BOM, hence the prefix check.
        guard keepsBOM,
              let bom = EncodingDetective.bomBytes(for: self.saveEncoding),
              !data.starts(with: bom) else {
            return data
        }
        return bom + data
    }
    
    /// "Convert to" line endings: retarget the next save at `newType` without
    /// touching the buffer. The editor buffer stays LF-only because every
    /// line-based subsystem (gutter, folds, bookmarks, minimap, Ln/Col) keys on
    /// `\n`; `encodedData()` applies the chosen style when bytes are written.
    /// The document becomes dirty so the conversion is not forgotten.
    public func convertEOL(to newType: String) {
        guard !isReadOnly else { return }
        self._eolType = newType
        self._saveConversionPending = true
    }

    // MARK: - Encoding (Encode in / Convert to)

    /// "Encode in": reinterprets raw `data` with `encoding` and reloads the
    /// buffer. No transcoding happens and the file on disk is not touched.
    /// The new text is the clean baseline because it faithfully represents the
    /// same bytes with a different decoder.
    ///
    /// Returns false when the bytes cannot be decoded with `encoding`.
    @discardableResult
    public func redecode(from data: Data, as encoding: String) -> Bool {
        // "Encode in" is user-facing, so the read-only lock rejects it; the
        // loader seam for re-decoding buffers is `reloadText(_:)`.
        guard !isReadOnly else { return false }
        let nsEncoding = String.Encoding(rawValue: EncodingDetective.nsEncoding(from: encoding))
        let body = EncodingDetective.strippingBOM(from: data)
        guard let text = String(data: body, encoding: nsEncoding) else { return false }
        _encoding = encoding
        _saveEncoding = encoding
        // Keep the byte-order information with the document: the buffer is
        // BOM-free, so the next save has to put the BOM back itself.
        keepsBOM = EncodingDetective.detectBOM(of: data) != nil
        reloadText(text)
        return true
    }

    /// "Encode in" against the bytes on disk. File-backed documents only: an
    /// untitled buffer has no raw bytes to reinterpret.
    @discardableResult
    public func redecodeFromDisk(as encoding: String) -> Bool {
        guard let filePath, let data = try? Data(contentsOf: filePath) else { return false }
        return redecode(from: data, as: encoding)
    }

    /// Whether the current buffer can be written with `encoding`. Used to grey
    /// out "Convert to" entries that would fail on the next save.
    public func canEncode(as encoding: String) -> Bool {
        let nsEncoding = String.Encoding(rawValue: EncodingDetective.nsEncoding(from: encoding))
        let serialized = EOLDetective.converting(self.text, to: self.eolType)
        return serialized.data(using: nsEncoding) != nil
    }

    /// "Convert to": retarget the next save at `encoding` without changing the
    /// decode encoding. The buffer stays Unicode; only the bytes written next
    /// differ. The document becomes dirty so the conversion is not forgotten.
    ///
    /// Throws when the text cannot be represented in `encoding`.
    public func convertEncoding(to encoding: String) throws {
        // "Convert to" is user-facing: the read-only lock rejects it too.
        guard !isReadOnly else { return }
        guard canEncode(as: encoding) else {
            throw DocumentError.saveFailed("cannot encode text as \(encoding)")
        }
        _saveEncoding = encoding
        _saveConversionPending = true
    }
    
    /// The text a session snapshot should persist, captured without paying the
    /// whole-buffer copy when that copy is avoidable.
    ///
    /// - A lazily restored tab still holds its session text as a plain String;
    ///   reuse it, so saving a workspace never forces the whole session to
    ///   materialize.
    /// - A clean buffer's `_originalText` *is* the buffer, and it is already an
    ///   immutable String. Referencing it here is O(1); the main thread never
    ///   copies a clean tab's characters again. `JSONSerialization` still walks
    ///   the text later, off-main, where a snapshot is allowed to be.
    /// - A dirty buffer has no such baseline, so its characters are copied once,
    ///   on main, into an immutable String. Reading `NSTextStorage` from the
    ///   session queue would race the user's typing; this copy is the price of
    ///   a consistent snapshot. It is still only a String copy — no dictionary
    ///   or JSON work rides along on main.
    private var sessionText: String {
        if let pendingContent { return pendingContent.text }
        if !_isDirty { return _originalText }
        return textStorage.string
    }

    public func toSessionData() -> [String: Any] {
        // Cheap repair before persisting: length-vs-baseline catches a missed
        // dirty transition without the old full-text comparison on every key.
        // A lazily restored buffer has not been editable yet, so its persisted
        // dirty flag is already authoritative and there is nothing to repair.
        if isContentLoaded {
            reconcileDirtyState()
        }
        var data: [String: Any] = [
            "id": self.id.uuidString,
            "text": sessionText,
            "name": self.name,
            "encoding": self.encoding,
            // The decode encoding and the next save's encoding can differ
            // after "Convert to"; both must survive a quit. The pending flag
            // is what keeps the converted document dirty across a restore.
            "saveEncoding": self.saveEncoding,
            "saveConversionPending": self.hasPendingSaveConversion,
            "keepsBOM": self.keepsBOM,
            "eolType": self.eolType,
            "language": self.language,
            "isModified": self.isModified,
            "isReadOnly": self.isReadOnly,
            "editorState": self.editorState.toSessionData(),
            "foldState": self.foldState.toSessionData(),
            "bookmarkState": self.bookmarkState.toSessionData()
        ]
        if let path = self.filePath?.path {
            data["filePath"] = path
        }
        // The modification date of the version this buffer represents, so a
        // restored tab can detect a file edited while the app was closed.
        // Stored as epoch seconds: JSONSerialization has no Date type. Sessions
        // written before this key existed simply omit it.
        if let savedModificationDate = self.savedModificationDate {
            data["savedModificationDate"] = savedModificationDate.timeIntervalSince1970
        }
        if let tabColorIndex = self.tabColorIndex {
            data["tabColorIndex"] = tabColorIndex
        }
        return data
    }
    
    public static func fromSessionData(_ data: [String: Any]) -> DocumentModel? {
        // The persisted id is validated but intentionally not reused: every
        // restored document gets a fresh UUID, so per-id caches and watcher
        // baselines can never collide with an object that is already open.
        guard data["id"] is String,
              let text = data["text"] as? String,
              let name = data["name"] as? String,
              let encoding = data["encoding"] as? String,
              let eolType = data["eolType"] as? String,
              let language = data["language"] as? String else {
            return nil
        }
        // fileURLWithPath, not URL(string:): paths with spaces, #, ? or % either
        // fail outright or come back percent-encoded and restore as broken tabs.
        let filePath = (data["filePath"] as? String).map { URL(fileURLWithPath: $0) }
        let isModified = data["isModified"] as? Bool ?? false
        // Sessions written before these keys existed have no "Convert to"
        // state: the next save keeps using the decode encoding and nothing is
        // pending, which is exactly what those older documents did.
        let saveEncoding = data["saveEncoding"] as? String ?? encoding
        let pendingConversion = data["saveConversionPending"] as? Bool ?? false
        let keepsBOM = data["keepsBOM"] as? Bool ?? false
        // Restored tabs start without an NSTextStorage: the window becomes
        // interactive after materializing only the selected tab. The dirty
        // baseline work (a disk read for a dirty file-backed buffer) is owed
        // until hydration too; see `hydrateIfNeeded()`.
        let doc = DocumentModel(lazySessionText: text,
                                restoringDiskBaseline: isModified,
                                filePath: filePath,
                                name: name,
                                encoding: encoding,
                                eolType: eolType)
        doc._language = language
        doc.keepsBOM = keepsBOM
        // Sessions written before Edit > Read-Only existed have no key; a
        // missing (or malformed) value restores a writable document.
        doc.isReadOnly = data["isReadOnly"] as? Bool ?? false
        // Sessions written before per-document editor state existed have no
        // "editorState" key; absence restores the startup defaults.
        doc.editorState = DocumentEditorState.fromSessionData(data["editorState"] as? [String: Any])
        // Sessions written before fold persistence existed have no "foldState"
        // key; absence restores an empty (nothing collapsed) state.
        doc.foldState = FoldState.fromSessionData(data["foldState"] as? [String: Any])
        // Sessions written before bookmark persistence existed have no
        // "bookmarkState" key; absence restores an empty (no bookmarked lines)
        // state.
        doc.bookmarkState = BookmarkState.fromSessionData(data["bookmarkState"] as? [String: Any])
        // Sessions written before tab colours existed have no "tabColorIndex"
        // key; absence restores an uncoloured tab. Out-of-range values are
        // ignored rather than clamped, so a newer build's extra colour cannot
        // turn into a different one here.
        if let tabColor = intValue(data["tabColorIndex"]),
           tabColor >= 1, tabColor <= TabColorPalette.colorCount {
            doc.tabColorIndex = tabColor
        }
        // Restore dirty state: a dirty restored buffer keeps its saved baseline
        // in mind, but the disk read that establishes it is deferred to
        // `hydrateIfNeeded()`. The flag below is authoritative until then, so
        // startup can filter/keep dirty tabs without opening a single file.
        // File-backed docs diff against their on-disk content; untitled buffers
        // have no file, so their baseline is the empty (never-saved) buffer.
        //
        // Restore the date of the version this buffer was saved at. The
        // initializer above captured the CURRENT on-disk date; replacing it
        // here is what lets the watcher's first sighting notice a file edited
        // while the app was closed. Sessions written before this key existed
        // keep the initializer's date and behave exactly as before. Numbers
        // (JSON) and a native Date (tests/hand-built sessions) are accepted;
        // anything else is ignored.
        if let raw = data["savedModificationDate"] {
            if let date = raw as? Date {
                doc.savedModificationDate = date
            } else if let seconds = doubleValue(raw), seconds > 0 {
                doc.savedModificationDate = Date(timeIntervalSince1970: seconds)
            }
        }
        // Apply "Convert to" state after the baseline: setModified(false)
        // clears the pending flag, but an explicitly persisted conversion has
        // to survive the restore. Hydration preserves these values (it only
        // establishes `_originalText`).
        doc._saveEncoding = saveEncoding
        doc._saveConversionPending = pendingConversion
        doc._isDirty = isModified
        return doc
    }

    /// JSONSerialization hands numbers back as NSNumber; tests and callers may
    /// also supply native Swift numbers. Accept both.
    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        return (value as? NSNumber)?.intValue
    }

    /// Same tolerant numeric decode as ``intValue(_:)``, for epoch seconds.
    private static func doubleValue(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        return (value as? NSNumber)?.doubleValue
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
