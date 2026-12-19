import AppKit

/// Theme colors for syntax highlighting
public struct Theme {
    public let name: String
    public let colors: [TokenType: NSColor]
    public let background: NSColor
    public let foreground: NSColor

    public init(name: String,
                colors: [TokenType: NSColor],
                background: NSColor = .textBackgroundColor,
                foreground: NSColor = .textColor) {
        self.name = name
        self.colors = colors
        self.background = background
        self.foreground = foreground
    }
}
