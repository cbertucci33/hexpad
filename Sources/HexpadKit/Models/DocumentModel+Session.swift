import AppKit

extension DocumentModel {

    /// The text a session snapshot should persist, captured without paying the
    /// whole-buffer copy when that copy is avoidable.
    ///
    /// - A lazily restored tab still holds its session text as a plain String;
    ///   reuse it, so saving a workspace never forces the whole session to
    ///   materialize.
    /// - A clean buffer's `baselineText` *is* the buffer, and it is already an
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
        if !isDirty { return baselineText }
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
        doc.languageName = language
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
        // establishes `baselineText`).
        doc.nextSaveEncoding = saveEncoding
        doc.saveConversionPending = pendingConversion
        doc.isDirty = isModified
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
