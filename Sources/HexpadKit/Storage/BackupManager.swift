import Foundation

/// File backups: a `.bak` copy of the previous on-disk contents taken before
/// an overwrite, and periodic snapshots of unsaved buffers.
public enum BackupManager {

    /// Test seam: when set, this directory is used instead of
    /// `Application Support/Hexpad/Backups`. Production never sets this.
    public static var overrideDirectory: URL?

    /// Directory holding periodic snapshots. Created lazily on access.
    public static var backupDirectory: URL {
        let directory = rawBackupDirectory
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true)
        return directory
    }

    private static var rawBackupDirectory: URL {
        if let overrideDirectory { return overrideDirectory }
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Hexpad", isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
    }

    /// Copies the current on-disk file to `<file>.bak` next to it, overwriting
    /// any older `.bak`. No-op when `fileURL` does not exist yet.
    public static func backupBeforeSave(fileURL: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        let destination = fileURL.appendingPathExtension("bak")
        if fileManager.fileExists(atPath: destination.path) {
            let attributes = try fileManager.attributesOfItem(atPath: destination.path)
            if (attributes[.type] as? FileAttributeType) == .typeDirectory {
                throw CocoaError(.fileWriteFileExists)
            }
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: fileURL, to: destination)
    }

    /// Writes (overwriting) the periodic snapshot for a document.
    public static func writePeriodicSnapshot(documentID: UUID, text: String) throws {
        try FileManager.default.createDirectory(at: rawBackupDirectory,
                                                withIntermediateDirectories: true)
        let url = periodicSnapshotURL(documentID: documentID)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// Deletes a document's periodic snapshot if one is present.
    public static func removePeriodicSnapshot(documentID: UUID) {
        let fileManager = FileManager.default
        for pathExtension in ["txt", "snapshot"] {
            let url = rawBackupDirectory
                .appendingPathComponent("Document-\(documentID.uuidString)")
                .appendingPathExtension(pathExtension)
            if fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    private static func periodicSnapshotURL(documentID: UUID) -> URL {
        rawBackupDirectory
            .appendingPathComponent("Document-\(documentID.uuidString)")
            .appendingPathExtension("txt")
    }
}
