import AppKit

extension DocumentModel {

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
        isDirty = true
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
        baselineText = newText
        saveConversionPending = false
        hasExternalChange = false
        replaceCharactersUnchecked(in: NSRange(location: 0,
                                               length: (textStorage.string as NSString).length),
                                   with: newText,
                                   registersUndo: registersUndo)
        // replaceCharactersUnchecked marks the buffer dirty through the
        // storage observer; the on-disk text it just loaded is the clean baseline.
        isDirty = false
    }

    public func setModified(_ modified: Bool) {
        if modified {
            isDirty = true
            return
        }
        self.baselineText = self.text
        isDirty = false
        self.saveConversionPending = false
        self.hasExternalChange = false
        if let filePath {
            let attributes = try? FileManager.default.attributesOfItem(atPath: filePath.path)
            self.savedModificationDate = attributes?[.modificationDate] as? Date
        }
    }

    /// Records that the backing file changed on disk while this buffer had
    /// unsaved edits. The buffer is kept, so dirty state is already true;
    /// this flag is the only observable change such a conflict can make.
    /// Cleared by `reloadText(_:)` (an explicit reload) and by saving.
    public func noteExternalChange() {
        hasExternalChange = true
    }

    /// Resolves the actual write destination for `url`. When `url` is a
    /// symlink, writing through the symlink path would replace it with a regular
    /// file; writing to the resolved target preserves the link. The document's
    /// own path (`filePath`/`name`) stays as the original `url`.
    private func writeTarget(for url: URL) -> URL {
        let isSymlink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        return isSymlink ? url.resolvingSymlinksInPath() : url
    }

    public func save() throws {
        guard let filePath else {
            throw DocumentError.noFilePath
        }
        try encodedData().write(to: writeTarget(for: filePath), options: .atomic)
        self.fileMissing = false
        self.setModified(false)
    }

    public func saveAs(to url: URL) throws {
        try encodedData().write(to: writeTarget(for: url), options: .atomic)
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
        self.lineEndingStyle = newType
        self.saveConversionPending = true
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
        decodeEncoding = encoding
        nextSaveEncoding = encoding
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
        // EOL conversion is skipped: it only rewrites CR/LF terminators, which
        // every supported encoding represents, and rebuilding the whole text
        // for each menu validation made the check copy the document per entry.
        return text.data(using: nsEncoding) != nil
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
        nextSaveEncoding = encoding
        saveConversionPending = true
    }
}
