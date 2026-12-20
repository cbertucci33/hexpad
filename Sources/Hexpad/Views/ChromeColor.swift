import AppKit

/// Layer backgrounds take a `CGColor`, which freezes the appearance it was
/// resolved in. System colours are dynamic, so any chrome that stores one must
/// re-resolve it through the owning view's appearance instead of converting
/// once at init.
enum ChromeColor {
    static func cgColor(_ color: NSColor, for appearance: NSAppearance) -> CGColor {
        var resolved = color.cgColor
        appearance.performAsCurrentDrawingAppearance { resolved = color.cgColor }
        return resolved
    }

    /// Same freeze-avoidance for a dynamic colour stored on a view property
    /// (e.g. `textColor`): resolve it to a concrete colour for `appearance`.
    static func resolved(_ color: NSColor, for appearance: NSAppearance) -> NSColor {
        NSColor(cgColor: cgColor(color, for: appearance)) ?? color
    }
}
