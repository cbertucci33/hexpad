import AppKit
import HexpadKit

extension HexpadAppDelegate {
    /// Writes one session containing every open window's tabs.
    ///
    /// Snapshots are built here, on the main thread, and handed to
    /// `SessionStore` as finished dictionaries. Additional windows skip their
    /// own scheduled writes (`isAdditionalWindow`), so this is the only path
    /// that can persist their buffers.
    func saveMergedSession() {
        // A `-nosession` launch must not overwrite the saved session on
        // quit/close: drop every pending debounced build/write, then keep
        // this launch's tabs out of session.json entirely.
        if Self.launchOptions.noSession {
            for controller in allWindowControllers {
                controller.cancelPendingSessionSnapshot()
            }
            SessionStore.cancelScheduledSave()
            return
        }
        // The Backup preference can turn session snapshots off entirely: quitting
        // then leaves the previous file untouched and the next launch starts
        // empty instead of restoring stale tabs.
        guard PreferencesStore.load().sessionSnapshotEnabled else { return }
        let controllers = allWindowControllers
        guard !controllers.isEmpty else { return }
        // An immediate merged write supersedes every controller's debounced
        // build; drop those trailing-edge items so they cannot land later with
        // a single-window snapshot and replace this one.
        for controller in controllers {
            controller.cancelPendingSessionSnapshot()
        }
        for controller in controllers {
            controller.captureSessionState()
        }
        let snapshots = controllers.map { $0.sessionSnapshot() }
        let primary = snapshots.first
        var windows: [[String: Any]] = []
        if snapshots.count > 1 {
            windows = snapshots.map { snap in
                var dict: [String: Any] = [
                    "tabs": snap.tabs,
                    "selectedIndex": snap.selectedIndex
                ]
                if !snap.secondaryTabs.isEmpty {
                    dict["secondaryTabs"] = snap.secondaryTabs
                }
                if let secondarySelectedIndex = snap.secondarySelectedIndex {
                    dict["secondarySelectedIndex"] = secondarySelectedIndex
                }
                return dict
            }
        }
        let merged = SessionStore.Snapshot(tabs: primary?.tabs ?? [],
                                           selectedIndex: primary?.selectedIndex ?? 0,
                                           secondaryTabs: primary?.secondaryTabs ?? [],
                                           secondarySelectedIndex: primary?.secondarySelectedIndex,
                                           windows: windows)
        try? SessionStore.save(merged)
    }

    // MARK: - Session

    /// Restores saved tabs into the primary window. Returns whether any
    /// document survived the restore filter, which the welcome splash uses to
    /// decide whether it may take key status.
    @discardableResult
    private func restoreSession() -> Bool {
        guard PreferencesStore.load().sessionSnapshotEnabled else { return false }
        guard let snapshot = SessionStore.restoreSnapshot() else { return false }
        let tabs = TabStore.fromSessionData(snapshot.tabs)
        let restoredPrimary = applyRestoredTabs(tabs,
                                                selectedIndex: snapshot.selectedIndex,
                                                secondaryTabsData: snapshot.secondaryTabs,
                                                secondarySelectedIndex: snapshot.secondarySelectedIndex)
        restoreExtraWindows(from: snapshot)
        return restoredPrimary
    }

    /// The session a launch starts from, following the command-line flags:
    /// `-openSession <path>` loads that file instead of the saved session
    /// (an explicit request, so it applies even with `-nosession`, which
    /// still suppresses the save on quit), `-nosession` alone restores
    /// nothing, and a bad explicit file reports an alert and falls back to
    /// the normal launch path.
    func restoreLaunchSession() -> Bool {
        let options = Self.launchOptions
        if let path = options.openSessionPath {
            if let restored = restoreSessionFromFile(atPath: path) {
                return restored
            }
            // Bad file: fall back to the normal launch.
            return options.noSession ? false : restoreSession()
        }
        return options.noSession ? false : restoreSession()
    }

    /// Restores extra windows described by a per-window session snapshot.
    /// The primary window (index 0) is restored by the caller; entries from
    /// index 1 onward each become a new extra window.
    private func restoreExtraWindows(from snapshot: SessionStore.Snapshot) {
        guard snapshot.windows.count > 1 else { return }
        for entry in snapshot.windows.dropFirst() {
            let tabsData = entry["tabs"] as? [[String: Any]] ?? []
            let selectedIndex = entry["selectedIndex"] as? Int ?? 0
            let secondaryTabsData = entry["secondaryTabs"] as? [[String: Any]] ?? []
            let secondarySelectedIndex = entry["secondarySelectedIndex"] as? Int
            let tabs = TabStore.fromSessionData(tabsData)
            let controller = newWindow()
            let applied = applyRestoredTabs(tabs,
                                            selectedIndex: selectedIndex,
                                            secondaryTabsData: secondaryTabsData,
                                            secondarySelectedIndex: secondarySelectedIndex,
                                            to: controller)
            if !applied {
                closeExtraWindow(controller)
            }
        }
    }

    /// Closes an extra window created during restore that ended up empty.
    /// Removes it from the controller registry before closing so the normal
    /// close delegate path does not prompt or re-save.
    private func closeExtraWindow(_ controller: MainWindowController) {
        guard let idx = extraWindowControllers.firstIndex(where: { $0 === controller }) else { return }
        let closing = extraWindowControllers.remove(at: idx)
        // Close before dropping the controller's window reference: closing
        // through `mainWindow` after `releaseWindowReference()` is a no-op and
        // leaves the empty restored window on screen. The controller is already
        // out of the registry, so windowWillClose does not prompt or re-save.
        closing.mainWindow?.close()
        closing.releaseWindowReference()
    }

    /// Loads an explicit session file (`-openSession`) through the same
    /// throwing decoder as File > Load Session…. Returns nil (after showing
    /// an alert) when the file cannot be read, so the caller can fall back
    /// to a normal launch with the workspace intact.
    private func restoreSessionFromFile(atPath path: String) -> Bool? {
        do {
            let snapshot = try SessionStore.loadSnapshot(from: URL(fileURLWithPath: path))
            let tabs = TabStore.fromSessionData(snapshot.tabs)
            let restoredPrimary = applyRestoredTabs(tabs,
                                                    selectedIndex: snapshot.selectedIndex,
                                                    secondaryTabsData: snapshot.secondaryTabs,
                                                    secondarySelectedIndex: snapshot.secondarySelectedIndex)
            restoreExtraWindows(from: snapshot)
            return restoredPrimary
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could Not Open Session"
            if (error as? SessionFileError) == .invalidFormat {
                alert.informativeText = "The session file \u{201C}\(path)\u{201D} is not a valid Hexpad session."
            } else {
                alert.informativeText = "Failed to load the session file \u{201C}\(path)\u{201D}: "
                    + error.localizedDescription
            }
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return nil
        }
    }

    /// Applies restored tabs to a window: the restorable filter and
    /// selection resolution shared by the saved session and an explicit
    /// `-openSession` file. Returns whether any document survived.
    @discardableResult
    private func applyRestoredTabs(_ tabs: TabStore,
                                   selectedIndex index: Int,
                                   secondaryTabsData: [[String: Any]] = [],
                                   secondarySelectedIndex: Int? = nil,
                                   to controller: MainWindowController? = nil) -> Bool {
        let target = controller ?? windowController
        // Resolve the saved selection by identity in the pre-filter array.
        // Restored documents get fresh UUIDs, so the persisted id cannot be
        // used; filtering can also drop tabs before the selection, which is
        // why the saved index itself cannot be reused.
        let selectedDocument = tabs.documents.indices.contains(index)
            ? tabs.documents[index]
            : nil

        // Keep all tabs, including file-backed tabs whose file has disappeared.
        // Missing files are restored as placeholders (marked fileMissing) so the
        // buffer is not silently dropped. This reads metadata only: restored
        // DocumentModels hold their text lazily.
        let validDocs = Self.restorableDocuments(from: tabs.documents)
        Self.markMissingFilePlaceholders(in: validDocs)

        // Restore tab store with filtered documents
        let restoredTabs = TabStore()
        for doc in validDocs {
            restoredTabs.addDocument(doc)
        }

        // Follow the selected document to its post-filter index; a dropped
        // selection (or an empty session) falls back to the first tab.
        let restoredIndex = selectedDocument.flatMap { selected in
            validDocs.firstIndex { $0 === selected }
        } ?? 0
        restoredTabs.selectedIndex = restoredIndex

        target?.tabStore.documents = restoredTabs.documents
        target?.tabStore.selectedIndex = restoredIndex
        target?.refreshTabBar()
        // Binding the selected tab is what materializes its buffer; the other
        // restored tabs stay as metadata until the user first displays them.
        target?.updateEditor()

        var restoredSecondary = false
        if !secondaryTabsData.isEmpty {
            let secondaryStore = TabStore.fromSessionData(secondaryTabsData)
            let secondaryIndex = secondarySelectedIndex ?? 0
            let secondarySelectedDocument = secondaryStore.documents.indices.contains(secondaryIndex)
                ? secondaryStore.documents[secondaryIndex]
                : nil
            let validSecondary = Self.restorableDocuments(from: secondaryStore.documents)
            Self.markMissingFilePlaceholders(in: validSecondary)
            if !validSecondary.isEmpty {
                let restoredSecondaryIndex = secondarySelectedDocument.flatMap { selected in
                    validSecondary.firstIndex { $0 === selected }
                } ?? 0
                target?.restoreSecondaryGroup(documents: validSecondary,
                                              selectedIndex: restoredSecondaryIndex)
                restoredSecondary = true
            }
        }
        return !validDocs.isEmpty || restoredSecondary
    }

    /// Marks restored file-backed documents whose backing file is missing.
    /// The flag is not persisted; it is recomputed from disk at restore time.
    private static func markMissingFilePlaceholders(in documents: [DocumentModel]) {
        for doc in documents {
            guard let path = doc.filePath?.path else { continue }
            doc.fileMissing = !FileManager.default.fileExists(atPath: path)
        }
    }

    /// Shows the first-launch welcome splash after session restore. The
    /// controller owns the defaults rule; `restoredSession` only decides
    /// whether the splash may become key (it must not steal focus from a
    /// restored document window, so it is ordered front instead).
    func showWelcomeSplashIfNeeded(restoredSession: Bool) {
        guard welcomeWindowController == nil else { return }
        let splash = WelcomeWindowController()
        guard splash.presentIfNeeded(makeKey: !restoredSession) else { return }
        welcomeWindowController = splash
    }

    /// Test seam: runs the same launch restore path against an already-built
    /// controller so a headless test can observe which restored tabs were
    /// materialized eagerly. Production calls `restoreSession()` from
    /// `applicationDidFinishLaunching`.
    func restoreSessionForTest(into controller: MainWindowController) {
        windowController = controller
        restoreSession()
    }

    /// Test seam: files queued before launch, exposed so cold-launch tests can
    /// assert what was held back without waiting for a real launch.
    var pendingExternalURLsForTest: [URL] { pendingExternalURLs }

    /// Test seam: completes the launch phase against an already-built
    /// controller, then replays any queued external files. Production runs the
    /// same ordering at the end of `applicationDidFinishLaunching`.
    func completeLaunchForTest(into controller: MainWindowController) {
        windowController = controller
        didFinishLaunching = true
        drainPendingExternalURLs()
    }

    /// Test seam: replays queued external files without completing launch, to
    /// pin that draining stays gated on `didFinishLaunching` and is one-shot.
    func drainPendingExternalURLsForTest() {
        drainPendingExternalURLs()
    }

    /// Chooses which documents from a saved session are worth restoring.
    ///
    /// File-backed tabs are kept even when their file has disappeared; the
    /// restore path marks them as missing placeholders so the buffer is not
    /// silently dropped. Untitled buffers are always kept.
    static func restorableDocuments(from documents: [DocumentModel]) -> [DocumentModel] {
        documents
    }
}
