import AppKit

/// Borderless, non-key floating call-tip panel.
///
/// Like `WordCompletionPopupController`, the panel refuses key and main
/// status so the editor keeps first responder while the tip is shown.
final class CallTipPopupController: NSWindowController {

    /// Whether the small cycling hint line is shown below the signature.
    var showsOverloadHint = false

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    private let textLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "⌥↑↓ cycle   esc dismiss")

    private static let textFont = NSFont.systemFont(ofSize: 12.5)
    private static let hintFont = NSFont.systemFont(ofSize: 10.5)
    private static let horizontalPadding: CGFloat = 10
    private static let verticalPadding: CGFloat = 7
    private static let hintSpacing: CGFloat = 3
    private static let minWidth: CGFloat = 120
    private static let maxWidth: CGFloat = 540

    convenience init() {
        let panel = CallTipPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        self.init(window: panel)
        buildUI()
    }

    // MARK: - Presentation

    /// Shows `text` with the panel's top-left corner just below `screenPoint`
    /// (the caret), clamped to the screen's visible frame.
    func show(_ text: String, at screenPoint: NSPoint, in parent: NSWindow) {
        guard let panel = window as? NSPanel else { return }
        textLabel.stringValue = text
        hintLabel.isHidden = !showsOverloadHint
        let size = fittedSize(for: text)
        layoutLabels(in: size)
        panel.setFrame(NSRect(origin: clampedOrigin(size: size, topLeftAt: screenPoint),
                              size: size),
                       display: true)
        panel.orderFront(nil)
    }

    func dismiss() {
        window?.orderOut(nil)
    }

    // MARK: - Sizing / placement

    private func fittedSize(for text: String) -> NSSize {
        let textSize = (text as NSString).size(withAttributes: [.font: Self.textFont])
        let hintSize: NSSize = showsOverloadHint
            ? (hintLabel.stringValue as NSString).size(withAttributes: [.font: Self.hintFont])
            : .zero
        let contentWidth = max(textSize.width, hintSize.width)
        let width = min(max(ceil(contentWidth) + Self.horizontalPadding * 2,
                            Self.minWidth),
                        Self.maxWidth)
        let textHeight = ceil(textSize.height)
        let hintHeight = showsOverloadHint ? ceil(hintSize.height) : 0
        let height = ceil(Self.verticalPadding * 2
            + textHeight
            + (showsOverloadHint ? Self.hintSpacing + hintHeight : 0))
        return NSSize(width: width, height: height)
    }

    private func layoutLabels(in size: NSSize) {
        let innerWidth = max(1, size.width - Self.horizontalPadding * 2)
        let textHeight = ceil((textLabel.stringValue as NSString)
            .size(withAttributes: [.font: Self.textFont]).height)
        textLabel.frame = NSRect(x: Self.horizontalPadding,
                                 y: size.height - Self.verticalPadding - textHeight,
                                 width: innerWidth,
                                 height: textHeight)
        if showsOverloadHint {
            let hintHeight = ceil((hintLabel.stringValue as NSString)
                .size(withAttributes: [.font: Self.hintFont]).height)
            hintLabel.frame = NSRect(x: Self.horizontalPadding,
                                     y: Self.verticalPadding,
                                     width: innerWidth,
                                     height: hintHeight)
        } else {
            hintLabel.frame = .zero
        }
    }

    /// Origin that puts the panel's top-left corner at `topLeft`, clamped to
    /// the visible frame of the screen containing the point (or above the
    /// caret when there is no room below it).
    private func clampedOrigin(size: NSSize, topLeftAt topLeft: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(topLeft) }
            ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            return NSPoint(x: topLeft.x, y: topLeft.y - size.height)
        }

        var origin = NSPoint(x: topLeft.x, y: topLeft.y - size.height)

        if size.width >= visibleFrame.width {
            origin.x = visibleFrame.minX
        } else {
            origin.x = min(max(origin.x, visibleFrame.minX),
                           visibleFrame.maxX - size.width)
        }

        if origin.y < visibleFrame.minY {
            // Not enough room below: sit above the caret.
            origin.y = min(topLeft.y + 20, visibleFrame.maxY - size.height)
        }
        if origin.y + size.height > visibleFrame.maxY {
            origin.y = visibleFrame.maxY - size.height
        }
        origin.y = max(origin.y, visibleFrame.minY)
        return origin
    }

    // MARK: - UI

    private func buildUI() {
        guard let panel = window else { return }
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        root.layer?.cornerRadius = 6
        root.layer?.borderWidth = 0.5
        root.layer?.borderColor = NSColor.separatorColor.cgColor
        root.layer?.masksToBounds = true
        panel.contentView = root

        configure(label: textLabel, font: Self.textFont, color: .labelColor)
        configure(label: hintLabel, font: Self.hintFont, color: .secondaryLabelColor)
        root.addSubview(textLabel)
        root.addSubview(hintLabel)
    }

    private func configure(label: NSTextField,
                           font: NSFont,
                           color: NSColor) {
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.usesSingleLineMode = true
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
    }
}

/// A borderless panel that refuses key/main status, so showing a call tip
/// never steals first responder from the editor.
private final class CallTipPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
