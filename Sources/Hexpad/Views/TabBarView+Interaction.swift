import AppKit

extension TabBarView {

    /// Builds the two overflow chevrons (hidden by default; shown by
    /// updateOverflowState when the strip overflows). They are styled here and
    /// hosted by `installOverflowChrome()`, which pins them to the enclosing
    /// scroll view rather than to the scrolling bar.
    func setupOverflowButtons() {
        for (button, action) in [(leftOverflowButton, #selector(scrollLeftClicked)),
                                 (rightOverflowButton, #selector(scrollRightClicked))] {
            button.isBordered = false
            button.font = NSFont.systemFont(ofSize: 11)
            button.target = self
            button.action = action
            button.isHidden = true
            button.translatesAutoresizingMaskIntoConstraints = false
        }
    }

    /// Installs the chevrons as clip-level chrome in the enclosing scroll view.
    /// Called from `updateOverflowState()` so a bar first reloaded before it is
    /// added to a scroll view still gets its arrows. The scroll view's anchors
    /// are fixed while the document view scrolls, so the chevrons stay visible
    /// at the clip edges during overflow.
    private func installOverflowChrome() {
        guard let scrollView = enclosingScrollView,
              overflowChromeHost !== scrollView else { return }
        overflowChromeConstraints.forEach { $0.isActive = false }
        overflowChromeConstraints = []
        overflowChromeHost = scrollView
        for button in [leftOverflowButton, rightOverflowButton] {
            button.removeFromSuperview()
            scrollView.addSubview(button)
        }
        overflowChromeConstraints = [
            leftOverflowButton.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 2),
            leftOverflowButton.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            rightOverflowButton.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -2),
            rightOverflowButton.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor)
        ]
        NSLayoutConstraint.activate(overflowChromeConstraints)
    }

    /// Recomputes overflow after every rebuild/resize: the strip overflows
    /// when the tabs' total width exceeds the clip view's width.
    func updateOverflowState() {
        installOverflowChrome()
        let clipWidth = enclosingScrollView?.contentSize.width ?? bounds.width
        let totalTabsWidth = CGFloat(tabStore.count) * (140 + 2) - 2
        isOverflowing = tabStore.count > 0 && totalTabsWidth > clipWidth
        leftOverflowButton.isHidden = !isOverflowing
        rightOverflowButton.isHidden = !isOverflowing
    }

    @objc func scrollLeftClicked() {
        scrollOverflow(by: -142) // one tab (140) + spacing (2)
    }

    @objc func scrollRightClicked() {
        scrollOverflow(by: 142)
    }

    private func scrollOverflow(by delta: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        var origin = scrollView.contentView.bounds.origin
        origin.x += delta
        origin.x = max(0, min(origin.x, max(0, frame.width - scrollView.contentSize.width)))
        scrollView.contentView.setBoundsOrigin(origin)
    }

    /// Wrapping tab selection used by the wheel fallback path. Mirrors the
    /// controller's selectNextTab/selectPreviousTab wrap arithmetic.
    func selectAdjacentTab(offset: Int) {
        let count = tabStore.count
        guard count > 1 else { return }
        let next = (tabStore.selectedIndex + offset + count * count) % count
        // Reuse the bar's existing selection path so buttons/notifications/
        // onChange stay consistent with a click.
        selectTab(at: next)
    }

    /// Moves the active tab one slot in `direction` (+1 right, -1 left) without
    /// wrap, using the existing drag-reorder commit path.
    func moveActiveTab(direction: Int) {
        let count = tabStore.count
        guard count > 1 else { return }
        let current = tabStore.selectedIndex
        let dest = current + direction
        guard dest >= 0, dest < count else { return }
        moveTab(from: current, to: dest)
    }

    // MARK: - Drag reorder

    /// Single reorder path shared by drag-reorder, Option+wheel, and View >
    /// Tab's Move to Start/End commands, so selection, reload, notifications
    /// and the lock check have exactly one owner.
    func moveTab(from source: Int, to destination: Int) {
        // Locked tab bar: reordering is disabled. The guard lives here rather
        // than in each caller so a new reorder entry point cannot re-open the
        // hole (menu validation is the user-facing check; this is defense in
        // depth for direct/keyboard invocation).
        guard !lockTabBar else { return }
        // A reorder moves documents, not the selection index. Follow the
        // selected document to its new slot, otherwise dragging the active tab
        // to another position leaves a different tab active after the drop.
        let selectedDocument = tabStore.selectedDocument
        tabStore.moveDocument(from: source, to: destination)
        if let selectedDocument,
           let newIndex = tabStore.documents.firstIndex(where: { $0 === selectedDocument }) {
            tabStore.selectedIndex = newIndex
        }
        reloadTabs()
        NotificationCenter.default.post(name: NSNotification.Name("TabStoreSelectedIndexDidChange"), object: nil)
        onChange?()
    }

    // MARK: - Drag preview

    /// Starts a same-bar drag. The store is untouched until `commitDragPreview`
    /// so crossing many slots costs only frame changes, not a full controller
    /// rebind and tab reload per event.
    func beginDragPreview(from index: Int) {
        guard !lockTabBar,
              previewOrder == nil,
              let button = tabButtons.first(where: { $0.index == index }) else { return }
        previewOrder = tabButtons
        previewDraggedButton = button
    }

    /// Moves the dragged button to a visual slot without touching the store.
    func previewDrag(to index: Int) {
        guard var order = previewOrder,
              let dragged = previewDraggedButton,
              let from = order.firstIndex(where: { $0 === dragged }) else { return }
        let target = min(max(0, index), order.count - 1)
        guard target != from else { return }
        order.remove(at: from)
        order.insert(dragged, at: target)
        previewOrder = order
        layoutPreview(order)
    }

    /// Commits the previewed order once, on mouseUp. Calls `onChange` exactly
    /// once through `moveTab`; a drag that ends where it started does not.
    func commitDragPreview() {
        guard let order = previewOrder, let dragged = previewDraggedButton else { return }
        let destination = order.firstIndex(where: { $0 === dragged }) ?? dragged.index
        let source = dragged.index
        finishDragPreview()
        if source != destination {
            moveTab(from: source, to: destination)
        } else {
            reloadTabs()
        }
    }

    /// Drops a pending preview when a drag turns into a cross-group transfer.
    func discardDragPreview() {
        finishDragPreview()
    }

    func finishDragPreview() {
        previewOrder = nil
        previewDraggedButton = nil
    }

    private func layoutPreview(_ order: [TabButton]) {
        let tabWidth: CGFloat = 140
        let spacing: CGFloat = 2
        for (slot, button) in order.enumerated() {
            button.frame.origin = NSPoint(x: CGFloat(slot) * (tabWidth + spacing), y: 0)
        }
    }
}
