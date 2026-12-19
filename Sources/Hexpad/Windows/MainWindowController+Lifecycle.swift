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
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTabCloseRequested(_:)),
            name: NSNotification.Name("TabCloseRequested"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDocumentModified(_:)),
            name: NSNotification.Name("DocumentModifiedDidChange"),
            object: nil
        )
        // Programmatic edits (find/replace, line ops, reloads) mutate the shared
        // storage directly, so they never reach the NSTextView delegate. Watch
        // the model to refresh highlighting, dirty dots, and the status bar.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleModelTextChange(_:)),
            name: DocumentModel.textDidChangeNotification,
            object: nil
        )
        // Token style ranges are offsets, so every character edit must move
        // them: typing, programmatic edits, undo and multi-caret all reach this
        // storage notice. Watching the storage (rather than only the text
        // delegate) keeps the ranges aligned with the buffer the model owns.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTokenStyleEdit(_:)),
            name: NSTextStorage.didProcessEditingNotification,
            object: nil
        )
        // Any close path (menu toggle, Escape, × button) must restore the
        // editor to full height. Previously nothing observed this notice.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleFindBarClosed(_:)),
            name: NSNotification.Name("FindBarClosed"),
            object: nil
        )
        // Preferences are saved from their own window; the controller applies
        // them to whichever editor is on screen, so a change made there is not
        // lost on the next tab switch.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePreferencesDidChange(_:)),
            name: .preferencesDidChange,
            object: nil
        )
        // Style Configurator saves/deletes/imports user themes without touching
        // preferences. Repaint every open pane from the new theme files.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleThemeDidChange(_:)),
            name: .hexpadThemeDidChange,
            object: nil
        )
        // Live Ln/Col: caret moves (arrows, clicks, typing, find navigation,
        // programmatic selection) all post this notification from the text view.
        textSelectionObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("NSTextViewDidChangeSelectionNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateStatusBar()
        }
        // Clicking in either group focuses it. A local monitor is enough here
        // because the groups are siblings in this window; the event still runs
        // its normal dispatch afterwards, so caret placement is unaffected.
        mouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.noteMouseDownForFocus(event)
            return event
        }
        // Distraction Free relies on the system full-screen transition. If the
        // user leaves full screen some other way (Escape, green button), the
        // mode must not stay on with chrome hidden in a windowed frame.
        windowModeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleWindowDidExitFullScreen(notification)
        }
        // The completion popup is a non-key panel; when this window resigns
        // key status it must not linger over another window's editor.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification,
            object: nil
        )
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
