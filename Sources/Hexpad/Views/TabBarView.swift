import AppKit
import HexpadKit

class TabBarView: NSView {

    let tabStore: TabStore
    var tabButtons: [TabButton] = []

    /// Creation moments of tabs, keyed by document identity. Shared by every
    /// bar in the process: a bar records a document's first sight here and
    /// every later rebuild reuses the stored date, so a tab's tooltip
    /// "created" time does not drift with `reloadTabs()`. Sharing also means a
    /// document dragged to the other split pane keeps the moment it was first
    /// shown instead of being re-stamped by its new bar. `reloadTabs()` prunes
    /// ids no longer present in either bar, so a long session cannot retain a
    /// date for every document ever displayed.
    private static var creationDates: [UUID: Date] = [:]

    /// Test seam: the clock used to stamp a tab's first sight. Production uses
    /// `Date.init`; tests pin a fixed instant so the minute-resolution tooltip
    /// can be asserted exactly rather than against a freshly stamped date.
    static var nowProvider: () -> Date = Date.init

    /// The other group's bar while the split view is open. Drags that leave
    /// this bar over its sibling move the tab between the two TabStores.
    weak var siblingTabBar: TabBarView?
    /// All tab bars alive in the process. `creationDates` is a shared static,
    /// so its prune must consider every bar's tabs, not just this bar's
    /// sibling pair — a bar reloads once at init, before its sibling exists,
    /// and that reload must not erase a date for a tab shown in another pane
    /// or another window.
    private static var liveBars: [TabBarView] = []
    /// Called when the user interacts with this bar, so the controller can make
    /// this group the focused one.
    var onFocus: (() -> Void)?
    /// Called after a tab selection/reorder/transfer so the controller can
    /// rebind the affected editors.
    var onChange: (() -> Void)?
    /// Called when the user double-clicks the empty part of the bar, so the
    /// controller can create a new tab. The bar deliberately has no controller
    /// reference; like `onFocus`/`onChange`, this per-pane closure is the bridge.
    var onNewTabRequested: (() -> Void)?
    /// Called to switch tabs from a wheel gesture. Argument is +1 (next) or -1
    /// (previous); the controller wires this to `selectNextTab`/`selectPreviousTab`
    /// so the wheel reuses the exact selection/rebind path the menu items use.
    /// When nil, the bar falls back to wrapping selection on its own store.
    var onSwitchTab: ((Int) -> Void)?
    /// Called with the index of a right-clicked tab. The owning pane builds the
    /// tab's context menu (and focuses its group) before returning it. The bar
    /// deliberately has no controller reference: this per-pane closure is the
    /// whole bridge.
    var contextMenuProvider: ((Int) -> NSMenu?)?
    /// The menu produced by the most recent right-click. Keeping it here lets
    /// the presenting code (and tests) inspect exactly what was built without
    /// opening a modal menu during a unit test.
    private(set) var lastContextMenu: NSMenu?

    // MARK: - Overflow arrows (Wave 6, V19k-4 remainder)
    //
    // N++ shows ◀ ▶ arrows when the tab strip overflows. The Mac equivalent:
    // the bar lives in an NSScrollView with autohiding scrollers, so two-finger
    // scroll and Cmd+wheel already navigate overflow — these chevrons are the
    // visible affordance for mice/trackpad-click users. They appear only while
    // the strip overflows its clip and scroll the clip view by one tab-width
    // per click.
    //
    // The chevrons are clip-level chrome, not subviews of the bar. The bar is
    // the scroll view's document view and grows to the full tab-strip width, so
    // children pinned to its leading/trailing anchors scroll offscreen with the
    // content exactly when they are needed. They are instead pinned to the
    // enclosing scroll view's edges, which stay fixed while the document view
    // scrolls underneath.
    let leftOverflowButton = NSButton(title: "◀", target: nil, action: nil)
    let rightOverflowButton = NSButton(title: "▶", target: nil, action: nil)
    /// Test seam: whether the strip currently overflows (arrows should show).
    var isOverflowing = false
    /// Test seam: the chevrons, which live in the enclosing scroll view's clip
    /// chrome rather than in the scrolling document view.
    var overflowChevrons: [NSButton] { [leftOverflowButton, rightOverflowButton] }
    /// The scroll view the chevrons are currently installed in. Lets
    /// `installOverflowChrome()` move them if the bar ever changes scroll views.
    weak var overflowChromeHost: NSScrollView?
    var overflowChromeConstraints: [NSLayoutConstraint] = []

    /// Settings > Tab Bar: drag reordering and move commands disabled while locked.
    var lockTabBar = false
    /// Settings > Tab Bar: a double-click on a tab posts the close request.
    var doubleClickTabCloses = false
    /// Settings > Tab Bar: caption limit; 0 is unlimited.
    var maxTabLabelLength = 0
    /// Settings > Tab Bar: which tabs reveal their × button. Applied to the
    /// existing buttons as well as on the next ``reloadTabs()`` so a preference
    /// change takes effect without rebuilding the whole bar.
    public var closeButtonVisibility: CloseButtonVisibility = .always {
        didSet {
            tabButtons.forEach { $0.closeButtonVisibility = closeButtonVisibility }
        }
    }

    /// Live drag-reorder preview. The store is not mutated until mouseUp; the
    /// buttons are only re-slotted for visual feedback.
    var previewOrder: [TabButton]?
    var previewDraggedButton: TabButton?

    init(tabStore: TabStore) {
        self.tabStore = tabStore
        super.init(frame: .zero)
        wantsLayer = true
        refreshChromeColors()
        setupOverflowButtons()
        Self.liveBars.append(self)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(selectedIndexDidChange),
            name: NSNotification.Name("TabStoreSelectedIndexDidChange"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesDidChange(_:)),
            name: .preferencesDidChange,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Re-resolves the bar's background for the current appearance. The layer
    /// stores a CGColor, so without this the bar keeps the colours it was born
    /// with while the editor and minimap follow a light/dark switch.
    func refreshChromeColors() {
        layer?.backgroundColor = ChromeColor.cgColor(.controlBackgroundColor,
                                                     for: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshChromeColors()
        tabButtons.forEach { $0.refreshChromeColors() }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        Self.liveBars.removeAll { $0 === self }
    }

    func fitWidthToClip() {
        let clipWidth = enclosingScrollView?.contentSize.width ?? bounds.width
        let totalTabsWidth = CGFloat(tabStore.count) * (140 + 2) - 2
        frame.size.width = max(totalTabsWidth, clipWidth)
    }

    func reloadTabs() {
        finishDragPreview()
        tabButtons.forEach { $0.removeFromSuperview() }
        tabButtons.removeAll()

        // Creation is tracked per document, not per button: record each present
        // document's first-sight moment (in the process-wide map) so rebuilt
        // buttons — in this bar or the sibling pane — show the same "created"
        // time.
        let tabWidth: CGFloat = 140
        let spacing: CGFloat = 2
        let tabHeight = bounds.height

        for (index, doc) in tabStore.documents.enumerated() {
            let created = Self.creationDates[doc.id] ?? Self.nowProvider()
            Self.creationDates[doc.id] = created
            let button = TabButton(doc: doc,
                                   index: index,
                                   tabWidth: tabWidth,
                                   tabHeight: tabHeight,
                                   maxLabelLength: maxTabLabelLength,
                                   closeButtonVisibility: closeButtonVisibility,
                                   created: created)
            button.frame = NSRect(x: CGFloat(index) * (tabWidth + spacing), y: 0, width: tabWidth, height: tabHeight)
            button.isSelected = index == tabStore.selectedIndex
            button.target = self
            button.action = #selector(tabClicked(_:))
            button.reorderDelegate = self
            addSubview(button)
            tabButtons.append(button)
        }

        // Drop dates for documents no longer displayed in any live bar. A
        // reload before the sibling bar exists must not erase entries that
        // belong to a tab visible elsewhere, so the live set is collected from
        // the shared static registry of all bars, not just this bar's sibling.
        var liveIDs = Set(tabStore.documents.map(\.id))
        for bar in Self.liveBars where bar !== self {
            liveIDs.formUnion(bar.tabStore.documents.map(\.id))
        }
        Self.creationDates = Self.creationDates.filter { liveIDs.contains($0.key) }

        fitWidthToClip()
        updateOverflowState()
    }

    /// Double-clicking the empty part of the bar creates a new tab (Notepad++
    /// behaviour). A click that lands on a tab button belongs to that button's
    /// own `mouseDown` (selection, drag, double-click-to-close), so only the
    /// no-button case is ours. Empty space has no drag state, so we return
    /// without calling `super`.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2,
           tabButtons.first { $0.frame.contains(convert(event.locationInWindow, from: nil)) } == nil {
            onNewTabRequested?()
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: - Scroll-wheel gestures
    //
    // Pinned semantics (N++ Ctrl+wheel / Shift+wheel mapped to macOS):
    //   * Plain two-finger scroll (no modifiers): horizontal scroll of the
    //     overflowing bar. The bar is the document view of an NSScrollView, so
    //     this is delegated to `super` which lets the enclosing scroll view
    //     handle it.
    //   * Cmd+scrollWheel: switch tab. deltaY > 0 (down/right) = next tab,
    //     deltaY < 0 (up/left) = previous tab, WITH wrap. Reuses the
    //     controller's selectNextTab/selectPreviousTab path through
    //     `onSwitchTab` when wired; otherwise wraps on the bar's own store.
    //   * Option+scrollWheel: MOVE the active tab one position. deltaY > 0
    //     moves it right, deltaY < 0 moves it left, WITHOUT wrap (move-with-wrap
    //     is disorienting on Mac, so we diverge from N++'s wrap here). Always
    //     handled bar-side through `moveTab(from:to:)`, which calls `onChange`.
    override func scrollWheel(with event: NSEvent) {
        let mods = event.modifierFlags
        if mods.contains(.command) {
            onFocus?()
            if event.deltaY > 0 {
                if let switchHandler = onSwitchTab {
                    switchHandler(1)
                } else {
                    selectAdjacentTab(offset: 1)
                }
            } else if event.deltaY < 0 {
                if let switchHandler = onSwitchTab {
                    switchHandler(-1)
                } else {
                    selectAdjacentTab(offset: -1)
                }
            }
            return
        }
        if mods.contains(.option) {
            onFocus?()
            moveActiveTab(direction: event.deltaY > 0 ? 1 : -1)
            return
        }
        // Plain wheel (and Shift+wheel, which macOS reserves for horizontal
        // scroll in text views): let the enclosing scroll view scroll the bar.
        super.scrollWheel(with: event)
    }

    /// Updates only the existing dirty dots; no view or store churn. Typing
    /// uses this instead of `reloadTabs()`.
    func updateDirtyIndicators() {
        tabButtons.forEach { $0.refreshDirtyIndicator() }
    }

    /// Index whose slot contains the given point in bar coordinates.
    func tabIndex(at point: NSPoint) -> Int? {
        let slot = 142.0
        guard point.x >= 0, point.x < CGFloat(tabButtons.count) * slot else { return nil }
        return min(tabButtons.count - 1, max(0, Int(point.x / slot)))
    }

    /// Insertion index for a drop at `point`, clamped to the current tab count
    /// so a drop past the last tab appends.
    func dropIndex(at point: NSPoint) -> Int {
        guard let index = tabIndex(at: point) else { return tabStore.count }
        return min(index, tabStore.count)
    }

    /// Accepts a tab dragged in from the sibling group's bar.
    func insertDroppedDocument(_ doc: DocumentModel, at index: Int) {
        tabStore.insertDocument(doc, at: index)
        reloadTabs()
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"), object: nil)
        // Rebind before focusing: inserting selects the incoming document, so
        // focus chrome run against the pane's old binding would highlight the
        // new text into the previous buffer.
        onChange?()
        onFocus?()
    }

    /// Moves the tab at `sourceIndex` into `target`'s store at `targetIndex`.
    /// The document identity check makes a second drag event after the button
    /// was removed by `reloadTabs` a no-op instead of moving a neighbour.
    func transferTab(at sourceIndex: Int, doc: DocumentModel, to target: TabBarView, at targetIndex: Int) {
        guard sourceIndex >= 0, sourceIndex < tabStore.count,
              tabStore.documents[sourceIndex] === doc else { return }
        tabStore.removeDocument(at: sourceIndex)
        target.insertDroppedDocument(doc, at: targetIndex)
        reloadTabs()
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"), object: nil)
        onChange?()
    }

    /// Selects `index` and notifies observers. Left-click and right-click
    /// both funnel through here, so one gesture can never select twice.
    func selectTab(at index: Int) {
        onFocus?()
        tabStore.selectedIndex = index
        for (buttonIndex, button) in tabButtons.enumerated() {
            button.isSelected = buttonIndex == tabStore.selectedIndex
        }
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"), object: nil)
        onChange?()
    }

    @objc private func tabClicked(_ sender: TabButton) {
        selectTab(at: sender.index)
    }

    /// Right-click entry point: select the clicked tab once, then ask the
    /// owning pane for its menu. The provider focuses this pane's group before
    /// building, so every action and validation sees the right document even
    /// when the click lands in the unfocused split group.
    @discardableResult
    func showContextMenu(for button: TabButton) -> NSMenu? {
        selectTab(at: button.index)
        let menu = contextMenuProvider?(button.index)
        lastContextMenu = menu
        return menu
    }

    @objc private func selectedIndexDidChange() {
        for (buttonIndex, button) in tabButtons.enumerated() {
            button.isSelected = buttonIndex == tabStore.selectedIndex
        }
    }

    /// Live apply for the close-button preference. The controller also sets
    /// this in `refreshTabBar()`, but observing directly means a change to this
    /// option alone does not have to wait for that refresh to be triggered.
    @objc private func preferencesDidChange(_ note: Notification) {
        guard let preferences = note.object as? Preferences else { return }
        closeButtonVisibility = preferences.closeButtonVisibility
    }
}
