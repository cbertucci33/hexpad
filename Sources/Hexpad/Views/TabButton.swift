import AppKit
import HexpadKit

class TabButton: NSButton {

    let doc: DocumentModel
    let index: Int
    let tabWidth: CGFloat
    let tabHeight: CGFloat
    let maxLabelLength: Int

    /// The moment this tab was first seen by its bar. `DocumentModel` has no
    /// creation timestamp, so for a buffer that has never been saved this is
    /// the honest meaning of "created": when the document was opened in a
    /// tab. Passed in by the bar, which keys the moment by document identity
    /// so it survives the bar's rebuilds instead of being stamped with the
    /// rebuild time.
    private let created: Date

    /// `.medium`/`.short` with the current locale is the same display format
    /// the inspector uses for timestamps. Cached because `modifiedDidChange`
    /// fires on every edit and rebuilding a formatter there would be wasteful.
    private static let tooltipDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = .current
        return formatter
    }()

    /// Settings > Tab Bar: which tabs reveal their × button.
    var closeButtonVisibility: CloseButtonVisibility = .always {
        didSet { updateCloseButtonVisibility() }
    }
    /// True while the pointer is inside this tab's bounds. Used only by the
    /// `.activeAndHover` mode; tracking is installed in `setupUI()`.
    private var isHovered = false
    private var hoverTrackingArea: NSTrackingArea?

    private var titleLabel: NSTextField?
    private var dirtyIndicator: NSView?
    /// Internal so the preference tests can assert its visibility directly.
    var closeButton: NSButton?
    private var dragStart: NSPoint?
    private var draggedOut = false
    weak var reorderDelegate: TabBarView?

    init(doc: DocumentModel,
         index: Int,
         tabWidth: CGFloat,
         tabHeight: CGFloat,
         maxLabelLength: Int = 0,
         closeButtonVisibility: CloseButtonVisibility = .always,
         created: Date = Date()) {
        self.doc = doc
        self.index = index
        self.tabWidth = tabWidth
        self.tabHeight = tabHeight
        self.maxLabelLength = maxLabelLength
        self.closeButtonVisibility = closeButtonVisibility
        self.created = created
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private var displayName: String {
        doc.fileMissing ? doc.name + " (missing)" : doc.name
    }

    private func setupUI() {
        bezelStyle = .regularSquare
        // The button's own background is a layer colour; without an explicit
        // layer the assignment below would go to nil in an unhosted view.
        wantsLayer = true
        // NSButton starts with a stock "Button" title. The real tab caption is
        // the NSTextField below; leaving the cell title in place draws that
        // stock word underneath it (and exposes title "Button" to accessibility).
        title = ""
        // Left-click is the only NSButton action. Right-click is handled by
        // `rightMouseDown` below, which selects the tab and presents the
        // context menu in one path; a .rightMouseUp action here would select
        // the tab a second time (or fire instead of the menu).
        sendAction(on: [.leftMouseUp])
        setAccessibilityLabel(doc.name)
        setAccessibilityRole(.button)
        setAccessibilityValue(doc.unsavedChanges ? "modified" : nil)

        let title = NSTextField(labelWithString: TabLabel.truncated(displayName,
                                                                    maxLength: maxLabelLength))
        title.font = NSFont.systemFont(ofSize: 12)
        title.alignment = .left
        title.frame = NSRect(x: 8, y: (tabHeight - 16) / 2, width: tabWidth - 40, height: 16)
        addSubview(title)
        titleLabel = title

        let dot = NSView(frame: NSRect(x: tabWidth - 50, y: tabHeight / 2 - 3, width: 6, height: 6))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.isHidden = !doc.unsavedChanges
        addSubview(dot)
        dirtyIndicator = dot

        let closeBtn = NSButton(frame: NSRect(x: tabWidth - 18, y: tabHeight / 2 - 8, width: 16, height: 16))
        closeBtn.bezelStyle = .regularSquare
        closeBtn.title = "×"
        closeBtn.font = NSFont.systemFont(ofSize: 10)
        closeBtn.isBordered = false
        closeBtn.target = self
        closeBtn.action = #selector(closeTabClicked)
        closeBtn.setAccessibilityLabel("Close \(doc.name)")
        closeBtn.setAccessibilityRole(.button)
        addSubview(closeBtn)
        closeButton = closeBtn

        // Hover tracking for `.activeAndHover`. `.inVisibleRect` keeps the area
        // correct even though the frame is assigned after init in reloadTabs().
        let hoverArea = NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil)
        addTrackingArea(hoverArea)
        hoverTrackingArea = hoverArea

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modifiedDidChange),
            name: NSNotification.Name("DocumentModifiedDidChange"),
            object: nil
        )
        refreshChromeColors()
        updateCloseButtonVisibility()
        refreshToolTip()
    }

    /// Hover tooltip: the full on-disk path for a saved document (Notepad++
    /// parity), otherwise the buffer name plus when this tab was created.
    /// Tooltips are static strings in AppKit, so this is recomputed on the
    /// existing modified-did-change observer to catch a "Save As" that gives
    /// an untitled buffer a path while its button is still alive.
    private func refreshToolTip() {
        if let path = doc.filePath?.path {
            toolTip = path
            return
        }
        // `isUntitled` is currently derived from `filePath`, so it is always
        // true in this branch; the name string is what distinguishes the
        // default "Untitled" buffer from one renamed before its first save.
        let label = doc.isUntitled && doc.name == "Untitled" ? "Untitled" : doc.name
        let time = Self.tooltipDateFormatter.string(from: created)
        toolTip = "\(label) — created \(time)"
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateCloseButtonVisibility()
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateCloseButtonVisibility()
        super.mouseExited(with: event)
    }

    /// The × is always shown in the default mode. In `.activeAndHover` it is
    /// shown only for the selected tab or while the pointer is over this tab.
    /// Only `isHidden` changes; frame math, the dirty dot and the label are
    /// deliberately left untouched.
    private func updateCloseButtonVisibility() {
        guard let closeButton else { return }
        switch closeButtonVisibility {
        case .always:
            closeButton.isHidden = false
        case .activeAndHover:
            closeButton.isHidden = !(isSelected || isHovered)
        }
    }

    var isSelected: Bool = false {
        didSet {
            refreshChromeColors()
            updateCloseButtonVisibility()
            // The underline is drawn in draw(_:), so changing the layer colour
            // alone leaves it under the previously selected tab.
            needsDisplay = true
        }
    }

    /// Resolves the tab's background and caption for the current appearance.
    /// Called on selection changes and whenever the effective appearance
    /// changes; the CGColor snapshot would otherwise keep the old light/dark
    /// value.
    func refreshChromeColors() {
        let color: NSColor = isSelected ? .selectedContentBackgroundColor : .controlBackgroundColor
        layer?.backgroundColor = ChromeColor.cgColor(color, for: effectiveAppearance)
        // A selected tab sits on the accent background, where the stock
        // labelColor (near-black in Light) is unreadable. White reads on the
        // accent in both appearances; unselected tabs keep labelColor.
        let titleColor: NSColor = isSelected ? .white : .labelColor
        titleLabel?.textColor = ChromeColor.resolved(titleColor, for: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshChromeColors()
        needsDisplay = true
    }

    @objc private func closeTabClicked() {
        // The bar identity rides along so closing a tab in the unfocused group
        // targets that group's store, not whichever group happens to be focused.
        var userInfo: [AnyHashable: Any] = ["index": index]
        if let bar = reorderDelegate { userInfo["tabBar"] = bar }
        NotificationCenter.default.post(name: NSNotification.Name("TabCloseRequested"),
                                        object: nil,
                                        userInfo: userInfo)
    }

    // MARK: - Drag reorder

    /// Right-click is owned entirely here: we never call `super`, so
    /// NSButton's rightMouseUp tracking cannot also send `tabClicked`. The bar
    /// selects the tab once and hands back the menu; AppKit only sees the menu
    /// when we explicitly pop it (an unhosted button in a test has no window,
    /// so the test just inspects `bar.lastContextMenu`).
    override func rightMouseDown(with event: NSEvent) {
        guard let bar = reorderDelegate else {
            super.rightMouseDown(with: event)
            return
        }
        let menu = bar.showContextMenu(for: self)
        if let menu, let window, window.isVisible {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    /// Middle-click closes the tab through the exact same path as the × button:
    /// a "TabCloseRequested" carrying this bar and index, which the controller
    /// handles (focusing the owning group before closing).
    override func otherMouseDown(with event: NSEvent) {
        closeTabClicked()
    }

    override func mouseDown(with event: NSEvent) {
        // Settings > Tab Bar > double-click to close. Handled before any drag
        // state so the double-click never also starts a reorder.
        if event.clickCount == 2, reorderDelegate?.doubleClickTabCloses == true {
            dragStart = nil
            draggedOut = false
            closeTabClicked()
            return
        }
        // Deliberately no `super.mouseDown`: NSButton's cell tracking runs its
        // own window event loop and consumes every leftMouseDragged, so the
        // `mouseDragged` override below is unreachable while it is active.
        // Returning lets AppKit feed the drag/up sequence straight to this
        // view; `mouseUp` sends the action itself for a click that never
        // crossed the reorder threshold.
        dragStart = convert(event.locationInWindow, from: nil)
        draggedOut = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let here = convert(event.locationInWindow, from: nil)
        if abs(here.x - start.x) > 6 { draggedOut = true }
        guard draggedOut, let bar = reorderDelegate, !bar.lockTabBar else { return }

        // Cross-group drop: the pointer is over the sibling bar. This runs
        // before same-bar reorder because the two bars never overlap.
        if let sibling = bar.siblingTabBar {
            bar.onFocus?()
            let inSibling = sibling.convert(event.locationInWindow, from: nil)
            if sibling.bounds.contains(inSibling) {
                sibling.onFocus?()
                bar.discardDragPreview()
                bar.transferTab(at: index, doc: doc, to: sibling,
                                at: sibling.dropIndex(at: inSibling))
                return
            }
        }

        let inBar = bar.convert(event.locationInWindow, from: nil)
        if let target = bar.tabIndex(at: inBar) {
            bar.beginDragPreview(from: index)
            bar.previewDrag(to: target)
        }
    }

    override func mouseUp(with event: NSEvent) {
        // `armed` is false for the double-click-to-close path, whose
        // `mouseDown` returned before arming; that mouse-up must not select
        // the tab it just asked to close.
        let armed = dragStart != nil
        let wasDragged = draggedOut
        dragStart = nil
        draggedOut = false
        // No `super.mouseDown` means the cell never drove the action, so a
        // plain click (in place, under the threshold) selects here. This is
        // exactly the old `sendAction(on: [.leftMouseUp])` behaviour.
        if armed,
           !wasDragged,
           bounds.contains(convert(event.locationInWindow, from: nil)),
           let action {
            _ = NSApp.sendAction(action, to: target, from: self)
        }
        reorderDelegate?.commitDragPreview()
    }

    /// Updates this button's dot without rebuilding the bar. Called on typing.
    func refreshDirtyIndicator() {
        dirtyIndicator?.isHidden = !doc.unsavedChanges
        setAccessibilityValue(doc.unsavedChanges ? "modified" : nil)
    }

    @objc private func modifiedDidChange() {
        dirtyIndicator?.isHidden = !doc.unsavedChanges
        setAccessibilityValue(doc.unsavedChanges ? "modified" : nil)
        titleLabel?.stringValue = TabLabel.truncated(displayName, maxLength: maxLabelLength)
        setAccessibilityLabel(doc.name)
        closeButton?.setAccessibilityLabel("Close \(doc.name)")
        refreshToolTip()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if isSelected {
            NSColor.systemBlue.setStroke()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 0, y: 0))
            line.line(to: NSPoint(x: tabWidth, y: 0))
            line.lineWidth = 2
            line.stroke()
        }
        // Per-tab colour bar (View > Tab > Apply Color). Three points high on
        // the bottom edge; it replaces the selection underline's look when a
        // colour is set, so the tab still reads as the active one. Resolved on
        // every draw, and `viewDidChangeEffectiveAppearance` requests a redraw,
        // so a light/dark switch gets the matching palette.
        if let colorIndex = doc.tabColorIndex,
           let color = TabColorPalette.color(for: colorIndex,
                                             appearance: effectiveAppearance) {
            color.setFill()
            NSRect(x: 0, y: 0, width: tabWidth, height: 3).fill()
        }
    }
}
