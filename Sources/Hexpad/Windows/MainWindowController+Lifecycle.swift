import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        setupUI()
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        addNewTab()
        setupNotificationObservers()
        startFileWatching()
        updatePeriodicBackupTimer()
    }
    func setupNotificationObservers() {
        observeDocumentNotifications()
        observePreferenceNotifications()
        observeEditorSelectionNotifications()
        observeWindowModeNotifications()
    }

    private func observeDocumentNotifications() {
        let center = NotificationCenter.default
        center.addObserver(self,
                           selector: #selector(handleTabCloseRequested(_:)),
                           name: NSNotification.Name("TabCloseRequested"),
                           object: nil)
        center.addObserver(self,
                           selector: #selector(handleDocumentModified(_:)),
                           name: NSNotification.Name("DocumentModifiedDidChange"),
                           object: nil)
        // Programmatic edits mutate the shared storage directly, so they never
        // reach the NSTextView delegate. Watch the model to refresh UI.
        center.addObserver(self,
                           selector: #selector(handleModelTextChange(_:)),
                           name: DocumentModel.textDidChangeNotification,
                           object: nil)
        // Token style ranges are offsets, so every character edit must move them.
        center.addObserver(self,
                           selector: #selector(handleTokenStyleEdit(_:)),
                           name: NSTextStorage.didProcessEditingNotification,
                           object: nil)
        // Any close path (menu toggle, Escape, × button) must restore layout.
        center.addObserver(self,
                           selector: #selector(handleFindBarClosed(_:)),
                           name: NSNotification.Name("FindBarClosed"),
                           object: nil)
    }

    private func observePreferenceNotifications() {
        let center = NotificationCenter.default
        center.addObserver(self,
                           selector: #selector(handlePreferencesDidChange(_:)),
                           name: .preferencesDidChange,
                           object: nil)
        // Style Configurator saves/deletes/imports user themes without touching
        // preferences. Repaint every open pane from the new theme files.
        center.addObserver(self,
                           selector: #selector(handleThemeDidChange(_:)),
                           name: .hexpadThemeDidChange,
                           object: nil)
    }

    private func observeEditorSelectionNotifications() {
        // Live Ln/Col: caret moves all post this notification from the text view.
        textSelectionObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("NSTextViewDidChangeSelectionNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateStatusBar()
        }
        // Clicking in either group focuses it. A local monitor is enough here
        // because the groups are siblings in this window.
        mouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.noteMouseDownForFocus(event)
            return event
        }
    }

    private func observeWindowModeNotifications() {
        // Distraction Free relies on the system full-screen transition. If the
        // user leaves full screen some other way, the mode must not stay on.
        windowModeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleWindowDidExitFullScreen(notification)
        }
        // The completion popup is a non-key panel; hide it when window resigns key.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleWindowDidResignKey(_:)),
                                               name: NSWindow.didResignKeyNotification,
                                               object: nil)
    }
    func noteMouseDownForFocus(_ event: NSEvent) {
        guard isSplitViewOpen, let window = view.window, event.window === window else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        if primaryPane.editor.frame.contains(point) || primaryPane.tabScrollView.frame.contains(point) {
            focusGroup(.primary)
        } else if let secondary = secondaryPane,
                  secondary.editor.frame.contains(point) || secondary.tabScrollView.frame.contains(point) {
            focusGroup(.secondary)
        }
    }
}
