import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func commentPrefix(for document: DocumentModel?) -> String? {
        CommentPrefixResolver.lineCommentPrefix(for: document)
    }
    override func cancelOperation(_ sender: Any?) {
        if chromeMode == .postIt {
            applyChromeMode(.normal)
            return
        }
        super.cancelOperation(sender)
    }
    func applyChromeMode(_ mode: ChromeMode) {
        guard mode != chromeMode else { return }
        let window = windowForModes

        if chromeMode == .postIt {
            restorePostItChrome(on: window)
        }
        if chromeMode == .distractionFree {
            exitFullScreenIfNeeded(window)
        }

        chromeMode = mode

        switch mode {
        case .normal:
            break
        case .postIt:
            // Post-It is a windowed mode: a window already in full screen is
            // returned to its ordinary frame first (asynchronously).
            exitFullScreenIfNeeded(window)
            enterPostItChrome(on: window)
        case .distractionFree:
            enterFullScreenIfNeeded(window)
        }

        updateLayout()
    }
    func enterFullScreenIfNeeded(_ window: NSWindow?) {
        guard let window, window.isVisible,
              !window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
    }
    func exitFullScreenIfNeeded(_ window: NSWindow?) {
        guard let window, window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
    }
    func enterPostItChrome(on window: NSWindow?) {
        guard let window else { return }
        if savedWindowChrome == nil {
            savedWindowChrome = WindowChromeState(
                toolbar: window.toolbar,
                titleVisibility: window.titleVisibility,
                titlebarAppearsTransparent: window.titlebarAppearsTransparent,
                hadFullSizeContentView: window.styleMask.contains(.fullSizeContentView),
                frame: window.frame
            )
        }
        window.toolbar = nil
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Removing the toolbar changes the content layout and AppKit resizes
        // the window around it; put the frame back so Post-It keeps its size.
        if let saved = savedWindowChrome {
            window.setFrame(saved.frame, display: false)
        }
    }
    func restorePostItChrome(on window: NSWindow?) {
        guard let window, let saved = savedWindowChrome else { return }
        window.toolbar = saved.toolbar
        if !saved.hadFullSizeContentView {
            window.styleMask.remove(.fullSizeContentView)
        }
        window.titleVisibility = saved.titleVisibility
        window.titlebarAppearsTransparent = saved.titlebarAppearsTransparent
        window.setFrame(saved.frame, display: false)
        savedWindowChrome = nil
    }
    func handleWindowDidExitFullScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === windowForModes,
              chromeMode == .distractionFree else { return }
        chromeMode = .normal
        updateLayout()
    }
}
