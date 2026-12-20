import AppKit
import HexpadKit

/// Events the text view forwards to the editor container that owns the
/// authoritative multi-caret state.
///
/// The text view deliberately keeps no caret list of its own: every gesture and
/// edit call mutates `EditorContainer.multiCaretState`, and rendering reads that
/// same state. This keeps NSTextView's single selection and the extra carets
/// from becoming two competing sources of truth.
protocol MultiCaretTextViewHost: AnyObject {
    var multiCaretState: MultiCaretState { get }

    func placeAdditionalCaret(atCharacterIndex index: Int)
    func beginColumnSelection(atCharacterIndex index: Int)
    func updateColumnSelection(toCharacterIndex index: Int)
    func endColumnSelection()
    func collapseMultiCaret()

    func applyMultiCaretInsertion(_ insertion: String)
    func applyMultiCaretOverwrite(_ insertion: String)
    func applyMultiCaretDeletion(forward: Bool)
}

/// `NSTextView` with the multi-caret gestures and overlays used by the editor.
///
/// Extra carets are drawn in `draw(_:)` in text-container coordinates, so they
/// scroll and zoom with the text without a separate overlay view or a timer.
final class MultiCaretTextView: NSTextView {

    weak var host: MultiCaretTextViewHost?

    /// Whether the current mouse gesture started as an Option-drag column
    /// selection. The caret count cannot stand in for this: a zero-width column
    /// drag legitimately has only one caret at its start.
    var isColumnSelecting = false

    /// Overwrite (OVR) typing. Session-only UI state: it lives on the shared
    /// text view, so it survives tab switches in this window but is not a
    /// preference and is not persisted per document. The status bar's INS/OVR
    /// field and the Search > Toggle Overwrite Mode command are the toggles.
    var isOverwriteMode = false

    /// Flips overwrite typing directly, for menu/command callers and tests.
    func toggleOverwriteMode() {
        isOverwriteMode.toggle()
    }

    /// Sets overwrite typing directly.
    func setOverwriteMode(_ isOverwrite: Bool) {
        isOverwriteMode = isOverwrite
    }

    // MARK: - Current line / caret appearance

    /// How the active (caret) line is marked. Global preference, applied live.
    var currentLineIndicator: CurrentLineIndicator = .none {
        didSet { if oldValue != currentLineIndicator { needsDisplay = true } }
    }
    /// Frame stroke width (points) when `currentLineIndicator == .frame`.
    var currentLineFrameWidth: Int = 1 {
        didSet {
            let clamped = min(max(1, currentLineFrameWidth), 3)
            if clamped != currentLineFrameWidth { currentLineFrameWidth = clamped; return }
            if oldValue != currentLineFrameWidth { needsDisplay = true }
        }
    }
    /// Drawn insertion-point width in points.
    var caretWidth: Int = 1 {
        didSet {
            let clamped = min(max(1, caretWidth), 3)
            if clamped != caretWidth { caretWidth = clamped; return }
            if oldValue != caretWidth { needsDisplay = true }
        }
    }
    /// Drawn insertion-point shape.
    var caretStyle: CaretStyle = .line {
        didSet { if oldValue != caretStyle { needsDisplay = true } }
    }

    // MARK: - Symbol rendering
    //
    // View > Show Symbol toggles. All five are drawn in `draw(_:)` from the
    // laid-out glyphs inside the dirty rect, so they scroll, wrap, and zoom with
    // the text without an overlay view or a timer. The symbol colour is derived
    // from `textColor` (the theme foreground) at draw time.

    /// Draw a middle dot on every space and an arrow across every tab.
    private(set) var showsWhitespace = false
    /// Draw a boxed CR/LF/CRLF label at each line terminator.
    private(set) var showsEOL = false
    /// Draw dotted vertical guides at the tab stops of each indented line.
    private(set) var showsIndentGuide = false
    /// Draw a visible control picture for every C0 control character other than
    /// Tab/CR/LF (those three already have dedicated glyphs).
    private(set) var showsControlCharacters = false
    /// Draw a ⏎ marker at the end of each soft-wrapped line fragment.
    private(set) var showsWrapSymbol = false
    /// Tab-stop width used for indent guides. Mirrors `Preferences.tabSize`.
    private(set) var tabSize = 4

    /// UserDefaults keys for the two Show Symbol extras introduced in wave 4A.
    /// They are view-only toggles (not part of the persisted `Preferences`
    /// struct), so the text view reads them itself at startup and the menu
    /// action writes them before pushing the new flags to every pane.
    static let controlCharactersDefaultsKey = "HexpadShowControlCharacters"
    static let wrapSymbolDefaultsKey = "HexpadShowWrapSymbol"

    /// Token-style marks applied by the Search > Style commands.
    var tokenStyleState = TokenStyleState()
    var tokenStyleColors: [NSColor] = []

    private static var storedControlCharacters: Bool {
        UserDefaults.standard.bool(forKey: controlCharactersDefaultsKey)
    }
    private static var storedWrapSymbol: Bool {
        UserDefaults.standard.bool(forKey: wrapSymbolDefaultsKey)
    }

    /// Applied once, on the first preference push at startup, so saved extras
    /// survive a relaunch without an initializer override on a plain
    /// `MultiCaretTextView()` instance.
    private var didApplyStoredExtras = false
    private func applyStoredExtrasIfNeeded() {
        guard !didApplyStoredExtras else { return }
        didApplyStoredExtras = true
        showsControlCharacters = Self.storedControlCharacters
        showsWrapSymbol = Self.storedWrapSymbol
    }

    /// Applies the Show Symbol preferences, coalescing the repaint into one
    /// invalidation when anything actually changed. This four-argument entry
    /// point is the one the existing preference plumbing calls; it preserves
    /// the current extra-symbol state so a tab-size or theme change cannot
    /// silently undo a control-character / wrap-symbol toggle.
    func setSymbolVisibility(showWhitespace: Bool,
                             showEOL: Bool,
                             showIndentGuide: Bool,
                             tabSize: Int) {
        applyStoredExtrasIfNeeded()
        setSymbolVisibility(showWhitespace: showWhitespace,
                            showEOL: showEOL,
                            showIndentGuide: showIndentGuide,
                            tabSize: tabSize,
                            showControlCharacters: showsControlCharacters,
                            showWrapSymbol: showsWrapSymbol)
    }

    /// Full form used by tests and by callers that own all five flags.
    func setSymbolVisibility(showWhitespace: Bool,
                             showEOL: Bool,
                             showIndentGuide: Bool,
                             tabSize: Int,
                             showControlCharacters: Bool? = nil,
                             showWrapSymbol: Bool? = nil) {
        applyStoredExtrasIfNeeded()
        // Explicit extra-symbol arguments win over the stored defaults, so a
        // caller that just set the flags (menu action, tests) is not clobbered
        // by applyStoredExtrasIfNeeded inside this call.
        let control = showControlCharacters ?? showsControlCharacters
        let wrap = showWrapSymbol ?? showsWrapSymbol
        let clampedTab = max(1, tabSize)
        guard self.showsWhitespace != showWhitespace
                || self.showsEOL != showEOL
                || self.showsIndentGuide != showIndentGuide
                || self.showsControlCharacters != control
                || self.showsWrapSymbol != wrap
                || self.tabSize != clampedTab else { return }
        self.showsWhitespace = showWhitespace
        self.showsEOL = showEOL
        self.showsIndentGuide = showIndentGuide
        self.showsControlCharacters = control
        self.showsWrapSymbol = wrap
        self.tabSize = clampedTab
        needsDisplay = true
    }

    /// Re-reads the two view-only Show Symbol toggles after the menu action
    /// updates their persisted values.
    func refreshExtraSymbolVisibility() {
        setExtraSymbolVisibility(showControlCharacters: Self.storedControlCharacters,
                                 showWrapSymbol: Self.storedWrapSymbol)
    }

    /// Flips the wave 4A render flags without touching the other three.
    /// Marks the stored defaults as consumed: an explicit set supersedes them,
    /// so a later preference push (applyStoredExtrasIfNeeded) cannot clobber
    /// what the user just chose.
    func setExtraSymbolVisibility(showControlCharacters: Bool, showWrapSymbol: Bool) {
        didApplyStoredExtras = true
        guard showsControlCharacters != showControlCharacters
                || showsWrapSymbol != showWrapSymbol else { return }
        showsControlCharacters = showControlCharacters
        showsWrapSymbol = showWrapSymbol
        needsDisplay = true
    }

    /// Unicode control pictures (U+2400…) are the visible glyphs N++ uses for
    /// C0 controls. Tab, LF and CR are excluded: they already have dedicated
    /// whitespace/EOL glyphs. Pure so it can be pinned without AppKit drawing.
    static func controlPicture(for unit: UInt16) -> String? {
        guard unit < 0x20, unit != 0x09, unit != 0x0A, unit != 0x0D else { return nil }
        guard let scalar = UnicodeScalar(0x2400 + Int(unit)) else { return nil }
        return String(Character(scalar))
    }

    /// A line fragment is soft-wrapped when the logical line continues past its
    /// character range with no CR/LF in between. Pure geometry helper used by
    /// the wrap-symbol renderer and by tests.
    static func isSoftWrappedFragment(charRange: NSRange, text: NSString) -> Bool {
        guard charRange.length > 0, charRange.upperBound < text.length else { return false }
        // A fragment that itself ends at a hard break is hard-wrapped, even
        // though more text follows it on the next line.
        let last = text.character(at: charRange.upperBound - 1)
        if last == 0x0A || last == 0x0D { return false }
        let next = text.character(at: charRange.upperBound)
        return next != 0x0A && next != 0x0D
    }
}
