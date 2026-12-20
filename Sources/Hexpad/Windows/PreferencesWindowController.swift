import AppKit
import HexpadKit

final class PreferencesWindowController: NSWindowController {

    /// The editor window the app delegate associates with this panel. Live
    /// application does not read this: saving posts `.preferencesDidChange`,
    /// which every `MainWindowController` observes. The property stays so the
    /// delegate's handoff still compiles, but it is intentionally not an apply
    /// target.
    weak var targetController: MainWindowController?

    var preferences = PreferencesStore.load()

    let paneSelector = NSSegmentedControl(labels: ["Font", "Editor", "Appearance", "Advanced"],
                                                  trackingMode: .selectOne,
                                                  target: nil,
                                                  action: nil)
    let paneContainer = NSStackView()
    var panes: [NSView] = []

    // Font pane
    let fontFamilyPopup = NSPopUpButton()
    let fontSizeField = NSTextField()
    let fontSizeStepper = NSStepper()
    let fontPreview = NSTextField(labelWithString: "Aa 0123 {} [] () // comment")

    // Editor pane
    let wordWrapCheckbox = NSButton(checkboxWithTitle: "Word wrap long lines",
                                            target: nil, action: nil)
    let autoIndentCheckbox = NSButton(checkboxWithTitle: "Auto-indent on new lines",
                                              target: nil, action: nil)
    let autoCloseCheckbox = NSButton(checkboxWithTitle: "Auto-close brackets and quotes",
                                             target: nil, action: nil)
    let autoCloseTagsCheckbox = NSButton(checkboxWithTitle: "Auto-close HTML/XML tags",
                                                 target: nil, action: nil)
    let customAutoClosePair1Field = NSTextField()
    let customAutoClosePair2Field = NSTextField()
    let customAutoClosePair3Field = NSTextField()
    let whitespaceCheckbox = NSButton(checkboxWithTitle: "Show spaces and tabs",
                                              target: nil, action: nil)
    let eolCheckbox = NSButton(checkboxWithTitle: "Show end-of-line characters",
                                       target: nil, action: nil)
    let indentGuideCheckbox = NSButton(checkboxWithTitle: "Show indent guides",
                                               target: nil, action: nil)
    let minimapCheckbox = NSButton(checkboxWithTitle: "Show document map",
                                           target: nil, action: nil)
    let smartHighlightCheckbox = NSButton(checkboxWithTitle: "Smart highlighting",
                                                  target: nil, action: nil)
    let matchTagCheckbox = NSButton(checkboxWithTitle: "Highlight matching tags",
                                            target: nil, action: nil)
    let wordCompletionCheckbox = NSButton(checkboxWithTitle: "Word completion",
                                                  target: nil, action: nil)
    let wordCompletionMinLengthField = NSTextField()
    let wordCompletionMinLengthStepper = NSStepper()
    let currentLineIndicatorPopup = NSPopUpButton()
    let currentLineFrameWidthField = NSTextField()
    let currentLineFrameWidthStepper = NSStepper()
    let caretStylePopup = NSPopUpButton()
    let caretWidthField = NSTextField()
    let caretWidthStepper = NSStepper()
    let tabSizeField = NSTextField()
    let tabSizeStepper = NSStepper()
    let useTabsPopup = NSPopUpButton()

    // Editor pane: Tab Bar group
    let showTabBarCheckbox = NSButton(checkboxWithTitle: "Show tab bar",
                                              target: nil, action: nil)
    let lockTabBarCheckbox = NSButton(checkboxWithTitle: "Lock tab bar (disable drag reorder)",
                                              target: nil, action: nil)
    let doubleClickTabClosesCheckbox = NSButton(checkboxWithTitle: "Double-click a tab to close it",
                                                        target: nil, action: nil)
    let maxTabLabelLengthField = NSTextField()
    let maxTabLabelLengthStepper = NSStepper()
    let mruTabSwitchingCheckbox = NSButton(checkboxWithTitle: "Most-recently-used tab switching",
                                                   target: nil, action: nil)
    let closeButtonVisibilityCheckbox = NSButton(
        checkboxWithTitle: "Close button: active + hover only", target: nil, action: nil)

    // Editor pane: New Document group
    let defaultEncodingPopup = NSPopUpButton()
    let defaultEOLPopup = NSPopUpButton()

    // Appearance pane
    let themePopup = NSPopUpButton()

    // Advanced pane
    let sessionSnapshotCheckbox = NSButton(checkboxWithTitle: "Save tab session on quit",
                                                   target: nil, action: nil)
    let recentFilesMaxField = NSTextField()
    let recentFilesMaxStepper = NSStepper()
    let backupOnSaveCheckbox = NSButton(checkboxWithTitle: "Back up previous file on save",
                                                target: nil, action: nil)
    let periodicBackupCheckbox = NSButton(checkboxWithTitle: "Periodic backup of unsaved edits",
                                                  target: nil, action: nil)
    let periodicBackupIntervalField = NSTextField()
    let periodicBackupIntervalStepper = NSStepper()
    let dateFormatField = NSTextField()
    let preferencesPathLabel = NSTextField(labelWithString: "")
    let resetButton = NSButton(title: "Restore Defaults", target: nil, action: nil)

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 660),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Preferences"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
        refreshControls()
        window.center()
    }

    /// Re-reads the file each time the window comes forward, so a change made
    /// elsewhere is reflected before the user sees the controls.
    override func showWindow(_ sender: Any?) {
        preferences = PreferencesStore.load()
        refreshControls()
        super.showWindow(sender)
    }

    // MARK: - UI

    func buildUI() {
        guard let content = window?.contentView else { return }

        paneSelector.selectedSegment = 0
        paneSelector.target = self
        paneSelector.action = #selector(paneChanged)
        paneSelector.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(paneSelector)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        content.addSubview(scrollView)

        let documentView = FlippedView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView

        paneContainer.orientation = .vertical
        paneContainer.alignment = .leading
        paneContainer.spacing = 0
        paneContainer.detachesHiddenViews = true
        paneContainer.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(paneContainer)

        panes = [makeFontPane(), makeEditorPane(), makeAppearancePane(), makeAdvancedPane()]
        for (index, pane) in panes.enumerated() {
            pane.translatesAutoresizingMaskIntoConstraints = false
            paneContainer.addArrangedSubview(pane)
            pane.widthAnchor.constraint(equalTo: paneContainer.widthAnchor).isActive = true
            pane.isHidden = index != 0
        }

        NSLayoutConstraint.activate([
            paneSelector.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            paneSelector.centerXAnchor.constraint(equalTo: content.centerXAnchor),

            scrollView.topAnchor.constraint(equalTo: paneSelector.bottomAnchor, constant: 16),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),

            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            paneContainer.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            paneContainer.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            paneContainer.topAnchor.constraint(equalTo: documentView.topAnchor),
            paneContainer.bottomAnchor.constraint(equalTo: documentView.bottomAnchor)
        ])
    }

    func makePane() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        return stack
    }

    func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    func hintLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.preferredMaxLayoutWidth = 480
        return label
    }

    func row(_ title: String, _ control: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

}
