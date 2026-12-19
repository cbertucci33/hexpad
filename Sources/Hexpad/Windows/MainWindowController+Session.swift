import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func saveSession() {
        // The editors and every document share their buffers, so untitled
        // (never-saved-to-disk) edits are already in the tab stores. Capture
        // each visible tab's caret/scroll/wrap/zoom first: tab switches
        // capture on unbind, but the tab on screen may have moved since.
        captureSessionState()
        // An explicit save writes immediately and supersedes any scheduled
        // build; a later trailing-edge snapshot must not overwrite it.
        cancelPendingSessionSnapshot()
        try? SessionStore.save(sessionSnapshot())
    }
    func captureSessionState() {
        for pane in allPanes {
            pane.editor.captureEditorState()
        }
    }
    func scheduleSessionSave() {
        guard !HexpadAppDelegate.launchOptions.noSession else {
            cancelPendingSessionSnapshot()
            SessionStore.cancelScheduledSave()
            return
        }
        // A second window writing its own tabs would replace the primary
        // window's session. The app delegate merges every window instead.
        guard !isAdditionalWindow else { return }
        // Surface the pending write immediately; the O(document) snapshot
        // build waits for the trailing edge below.
        SessionStore.markPending()
        pendingSessionSnapshot = true
        pendingSessionSnapshotWorkItem?.cancel()

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSessionSnapshotWorkItem = nil
            guard self.pendingSessionSnapshot else { return }
            self.pendingSessionSnapshot = false
            SessionStore.scheduleSave(self.sessionSnapshot(), after: 0)
        }
        pendingSessionSnapshotWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + SessionStore.debounceInterval,
                                      execute: item)
    }
    func cancelPendingSessionSnapshot() {
        pendingSessionSnapshot = false
        pendingSessionSnapshotWorkItem?.cancel()
        pendingSessionSnapshotWorkItem = nil
    }
    func sessionSnapshot() -> SessionStore.Snapshot {
        let primaryTabs = primaryPane.tabStore.documents.map { $0.toSessionData() }
        guard let secondaryPane else {
            return SessionStore.Snapshot(tabs: primaryTabs,
                                         selectedIndex: primaryPane.tabStore.selectedIndex)
        }
        let secondaryTabs = secondaryPane.tabStore.documents.map { $0.toSessionData() }
        guard !secondaryTabs.isEmpty else {
            return SessionStore.Snapshot(tabs: primaryTabs,
                                         selectedIndex: primaryPane.tabStore.selectedIndex)
        }
        return SessionStore.Snapshot(tabs: primaryTabs,
                                     selectedIndex: primaryPane.tabStore.selectedIndex,
                                     secondaryTabs: secondaryTabs,
                                     secondarySelectedIndex: secondaryPane.tabStore.selectedIndex)
    }
}
