import XCTest
import Foundation
@testable import HexpadKit

/// Tests for `BackupManager`: `.bak` copies taken before a save, and
/// periodic snapshots of unsaved buffers.
final class BackupManagerTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hexpad-backupmanager-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        BackupManager.overrideDirectory = directory
    }

    override func tearDownWithError() throws {
        BackupManager.overrideDirectory = nil
        try? FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    private func fileURL(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    // MARK: - backupBeforeSave

    func testBackupBeforeSaveCreatesAndOverwritesDotBak() throws {
        let sampleURL = fileURL("sample.txt")
        let bakURL = sampleURL.appendingPathExtension("bak")

        // Version 1: the file holds "first"; back it up.
        try "first".write(to: sampleURL, atomically: true, encoding: .utf8)
        try BackupManager.backupBeforeSave(fileURL: sampleURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bakURL.path), "sample.txt.bak should exist")
        XCTAssertEqual(try String(contentsOf: bakURL, encoding: .utf8), "first")

        // Version 2: overwrite with "second", then back up again;
        // the .bak is replaced with a copy of the current on-disk contents.
        try "second".write(to: sampleURL, atomically: true, encoding: .utf8)
        try BackupManager.backupBeforeSave(fileURL: sampleURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bakURL.path), "sample.txt.bak should exist")
        XCTAssertEqual(try String(contentsOf: bakURL, encoding: .utf8),
                       "second",
                       "the .bak should contain the current on-disk contents")
    }

    func testBackupBeforeSaveIsNoOpWhenFileMissing() throws {
        let missingURL = fileURL("missing.txt")
        // No error: backupBeforeSave is a no-op for a missing file.
        try BackupManager.backupBeforeSave(fileURL: missingURL)
        let bakURL = missingURL.appendingPathExtension("bak")
        XCTAssertFalse(FileManager.default.fileExists(atPath: bakURL.path), "missing.txt.bak should not exist")
    }

    // MARK: - periodic snapshots

    func testPeriodicSnapshotWriteAndRemove() throws {
        let id = UUID()
        try BackupManager.writePeriodicSnapshot(documentID: id, text: "draft")

        let backupDir = BackupManager.backupDirectory
        let files = try FileManager.default.contentsOfDirectory(atPath: backupDir.path)
        let snapshotFiles = files.filter { $0.contains(id.uuidString) }
        XCTAssertEqual(snapshotFiles.count, 1, "exactly one snapshot file for the document")
        let snapshotURL = backupDir.appendingPathComponent(snapshotFiles[0])
        XCTAssertEqual(try String(contentsOf: snapshotURL, encoding: .utf8), "draft")

        BackupManager.removePeriodicSnapshot(documentID: id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshotURL.path), "the snapshot file should be removed")
    }

    func testBackupBeforeSaveDoesNotDeleteDirectoryAtDotBak() throws {
        let sampleURL = fileURL("notes.txt")
        try "data".write(to: sampleURL, atomically: true, encoding: .utf8)
        let bakURL = sampleURL.appendingPathExtension("bak")
        try FileManager.default.createDirectory(at: bakURL, withIntermediateDirectories: true)
        let inner = bakURL.appendingPathComponent("keep.txt")
        try "keep".write(to: inner, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try BackupManager.backupBeforeSave(fileURL: sampleURL))
        XCTAssertTrue(FileManager.default.fileExists(atPath: inner.path))
    }
}
