import AppKit
import HexpadKit

/// The resolved answer to Move to Trash's dirty-document save prompt. Passing
/// this into the trash core keeps the NSAlert as the only untested seam: tests
/// drive the core directly with `.save` / `.discard` / `.cancel`.
enum TrashPromptResolution {
    case save
    case discard
    case cancel
}

/// The resolved answer to the "file changed on disk" prompt shown before a save
/// would overwrite another program's changes. Like `TrashPromptResolution`,
/// passing the already-resolved choice into the prompt-free core keeps the
/// NSAlert as the only untested seam.
enum ExternalChangeResolution {
    case saveAnyway
    case reload
    case cancel
}

/// Bounded per-document syntax-highlighting state for split view.
///
/// The token cache and the painted viewport belong to one buffer, not to the
/// window. With two different documents in a split and sync scrolling, a single
/// shared store saw an alternating document on every wheel event: it reset its
/// tokens, cleared the other pane's band and re-tokenized the viewport each
/// time. Keeping a small LRU per document makes both panes stay warm while
/// bounding memory to `capacity` stores.
final class SyntaxHighlightCache {

    struct Entry {
        weak var document: DocumentModel?
        var lastHighlightedRange: NSRange
        let store: TokenStore
    }

    /// Documents kept warm. Split view shows two; two extra slots absorb the
    /// usual tab back-and-forth without holding a store for every open tab.
    static let defaultCapacity = 4

    let capacity: Int
    var entries: [UUID: Entry] = [:]
    /// Least-recently-used first.
    var order: [UUID] = []

    init(capacity: Int = SyntaxHighlightCache.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// Number of live entries (test seam).
    var count: Int {
        purgeDeallocated()
        return entries.count
    }

    func contains(_ document: DocumentModel) -> Bool {
        entries[document.id]?.document === document
    }

    /// Existing entry marked most-recently-used, or `nil` when this document
    /// has no cache yet.
    func existingEntry(for document: DocumentModel) -> Entry? {
        guard let entry = entries[document.id], entry.document === document else {
            return nil
        }
        touch(document.id)
        return entry
    }

    /// The document's entry, creating and evicting as needed.
    ///
    /// `isNew` is true only when the document was not already cached. Callers
    /// use it the way the old single-document pipeline used "document changed":
    /// a new entry starts with no painted range and a fresh token store.
    func entry(for document: DocumentModel) -> (entry: Entry, isNew: Bool) {
        if let entry = existingEntry(for: document) {
            return (entry, false)
        }

        let entry = Entry(document: document,
                          lastHighlightedRange: NSRange(location: 0, length: 0),
                          store: TokenStore(language: .plain))
        entries[document.id] = entry
        order.removeAll { $0 == document.id }
        order.append(document.id)
        evictIfNeeded()
        return (entry, true)
    }

    func setLastHighlightedRange(_ range: NSRange, for document: DocumentModel) {
        guard var entry = entries[document.id], entry.document === document else { return }
        entry.lastHighlightedRange = range
        entries[document.id] = entry
    }

    func removeAll() {
        entries.removeAll()
        order.removeAll()
    }

    func touch(_ id: UUID) {
        order.removeAll { $0 == id }
        order.append(id)
    }

    func evictIfNeeded() {
        purgeDeallocated()
        while entries.count > capacity, let oldest = order.first {
            order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }

    /// Drops entries whose document was closed. The entry also keeps its store
    /// alive, so pruning here is what bounds memory after tabs close.
    func purgeDeallocated() {
        order.removeAll { id in
            guard let entry = entries[id] else { return true }
            if entry.document == nil {
                entries.removeValue(forKey: id)
                return true
            }
            return false
        }
    }
}
