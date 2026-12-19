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
    private var isColumnSelecting = false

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

    // MARK: - Token styles
    //
    // The five Search > Style commands paint persistent backgrounds. They are
    // temporary attributes with a dedicated key, not text-storage attributes,
    // because the syntax highlighter rewrites the visible band's attributes on
    // every keystroke and the FindBar clears every *background* temporary
    // attribute when it closes. A private key belongs to neither pipeline, and
    // the backgrounds are drawn in drawViewBackground(in:), below the glyphs and
    // below the FindBar's own background highlights.

    /// Temporary-attribute key carrying a style number (1...5).
    static let tokenStyleAttribute = NSAttributedString.Key("HexpadTokenStyle")

    private(set) var tokenStyleState = TokenStyleState()
    private var tokenStyleColors: [NSColor] = []

    /// Adopts `state` and repaints the styled ranges with the theme palette.
    ///
    /// The temporary attributes are rewritten over the current buffer's full
    /// length, so switching tabs cannot leave another document's ranges behind.
    func applyTokenStyles(_ state: TokenStyleState, theme: Theme) {
        tokenStyleState = state
        tokenStyleColors = TokenStylePalette.colors(for: theme)
        guard let layoutManager else { return }

        let length = (string as NSString).length
        if length > 0 {
            layoutManager.removeTemporaryAttribute(
                Self.tokenStyleAttribute,
                forCharacterRange: NSRange(location: 0, length: length)
            )
        }
        for entry in state.styledRanges {
            guard entry.range.location != NSNotFound, entry.range.length > 0 else { continue }
            let start = min(entry.range.location, length)
            let end = min(entry.range.location + entry.range.length, length)
            guard end > start else { continue }
            layoutManager.addTemporaryAttributes(
                [Self.tokenStyleAttribute: NSNumber(value: entry.style)],
                forCharacterRange: NSRange(location: start, length: end - start)
            )
        }
        needsDisplay = true
    }

    /// Paints the styled backgrounds before the glyphs are drawn.
    /// (NSTextView's drawViewBackgroundInRect: is Swift-renamed to drawBackground(in:).)
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawCurrentLineIndicator(in: rect)
        drawTokenStyleBackgrounds(in: rect)
    }

    /// Paints a subtle band or frame over the line containing the caret.
    /// Only when the selection is collapsed and this view is first responder.
    private func drawCurrentLineIndicator(in dirtyRect: NSRect) {
        guard currentLineIndicator != .none else { return }
        guard window?.firstResponder === self else { return }
        let selection = selectedRange()
        guard selection.length == 0 else { return }
        guard let lineRect = currentLineFragmentRect(forCharacterIndex: selection.location) else { return }

        let band = NSRect(x: bounds.minX,
                          y: lineRect.minY,
                          width: bounds.width,
                          height: lineRect.height)
        guard band.intersects(dirtyRect) else { return }

        switch currentLineIndicator {
        case .none:
            return
        case .highlight:
            NSColor.selectedTextBackgroundColor.withAlphaComponent(0.10).setFill()
            band.fill()
        case .frame:
            let strokeWidth = CGFloat(min(max(1, currentLineFrameWidth), 3))
            let inset = strokeWidth / 2
            let frameRect = band.insetBy(dx: inset, dy: inset)
            guard frameRect.width > 0, frameRect.height > 0 else { return }
            let path = NSBezierPath(roundedRect: frameRect, xRadius: 2, yRadius: 2)
            path.lineWidth = strokeWidth
            NSColor.separatorColor.setStroke()
            path.stroke()
        }
    }

    /// Line-fragment rect (in view coordinates) containing `characterIndex`.
    private func currentLineFragmentRect(forCharacterIndex characterIndex: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        let length = (string as NSString).length
        let index = min(max(0, characterIndex), length)
        let origin = textContainerOrigin

        // Extra line fragment (empty last line / empty document).
        if index >= length,
           let extraContainer = layoutManager.extraLineFragmentTextContainer,
           extraContainer === textContainer {
            let fragment = layoutManager.extraLineFragmentRect
            if fragment.height > 0 {
                return fragment.offsetBy(dx: origin.x, dy: origin.y)
            }
        }

        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else {
            let height = defaultLineHeight()
            return NSRect(x: origin.x, y: origin.y, width: bounds.width, height: height)
        }

        let glyphIndex: Int
        if index < length {
            glyphIndex = layoutManager.glyphIndexForCharacter(at: index)
        } else {
            // End of buffer with no extra line fragment (last char not a newline).
            glyphIndex = max(0, glyphCount - 1)
        }
        var lineGlyphRange = NSRange()
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex,
                                                      effectiveRange: &lineGlyphRange,
                                                      withoutAdditionalLayout: true)
        let height = fragment.height > 0 ? fragment.height : defaultLineHeight()
        return NSRect(x: origin.x + fragment.minX,
                      y: origin.y + fragment.minY,
                      width: fragment.width,
                      height: height)
    }

    private func defaultLineHeight() -> CGFloat {
        let f = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        return layoutManager?.defaultLineHeight(for: f) ?? ceil(f.ascender - f.descender + f.leading)
    }

    private func drawTokenStyleBackgrounds(in dirtyRect: NSRect) {
        guard !tokenStyleState.isEmpty, !tokenStyleColors.isEmpty,
              let layoutManager, let textContainer else { return }

        let length = (string as NSString).length
        guard length > 0 else { return }

        let origin = textContainerOrigin
        let containerDirty = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: containerDirty,
                                                     in: textContainer)
        guard visibleGlyphs.length > 0 else { return }
        let visibleChars = layoutManager.characterRange(forGlyphRange: visibleGlyphs,
                                                       actualGlyphRange: nil)
        let bufferRange = NSRange(location: 0, length: length)

        // Read the same temporary attributes the rest of the editor can inspect,
        // so the drawn layer can never disagree with the stored marks.
        var index = visibleChars.location
        while index < visibleChars.location + visibleChars.length {
            var effective = NSRange(location: index, length: 1)
            let value = layoutManager.temporaryAttribute(
                Self.tokenStyleAttribute,
                atCharacterIndex: index,
                effectiveRange: &effective
            )
            let effectiveLength = max(1, effective.length)
            if let number = value as? NSNumber {
                let style = number.intValue
                let clipped = NSIntersectionRange(effective, bufferRange)
                if clipped.length > 0,
                   style >= 1, style <= tokenStyleColors.count {
                    fillTokenStyleBackground(color: tokenStyleColors[style - 1],
                                             for: clipped)
                }
            }
            index += effectiveLength
        }
    }

    private func fillTokenStyleBackground(color: NSColor, for characterRange: NSRange) {
        guard let layoutManager, let textContainer else { return }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange,
                                                  actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return }
        let origin = textContainerOrigin
        color.setFill()
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            rect.offsetBy(dx: origin.x, dy: origin.y).fill()
        }
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result, currentLineIndicator != .none { needsDisplay = true }
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result, currentLineIndicator != .none { needsDisplay = true }
        return result
    }

    override func setSelectedRanges(_ ranges: [NSValue],
                                    affinity: NSSelectionAffinity,
                                    stillSelecting stillSelectingFlag: Bool) {
        let old = selectedRange()
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        if currentLineIndicator != .none {
            let new = selectedRange()
            if old.location != new.location || old.length != new.length {
                needsDisplay = true
            }
        }
    }

    // MARK: - Mouse gestures

    override func mouseDown(with event: NSEvent) {
        guard let host else {
            super.mouseDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let point = convert(event.locationInWindow, from: nil)

        // Option-drag is the macOS column-selection gesture. Handle it before
        // the text view's own selection tracking so the drag can build a
        // rectangle instead of a linear selection.
        if flags.contains(.option) {
            window?.makeFirstResponder(self)
            let index = characterIndexForInsertion(at: point)
            isColumnSelecting = true
            host.beginColumnSelection(atCharacterIndex: index)
            return
        }

        // Cmd-click is the additional-caret gesture. On macOS the platform
        // already owns Option for column selection, so Cmd is the conflict-free
        // conventional choice.
        if flags.contains(.command) {
            window?.makeFirstResponder(self)
            host.placeAdditionalCaret(atCharacterIndex: characterIndexForInsertion(at: point))
            return
        }

        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let host, isColumnSelecting else {
            super.mouseDragged(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        host.updateColumnSelection(toCharacterIndex: characterIndexForInsertion(at: point))
    }

    override func mouseUp(with event: NSEvent) {
        let wasColumnSelecting = isColumnSelecting
        isColumnSelecting = false
        host?.endColumnSelection()
        if !wasColumnSelecting {
            super.mouseUp(with: event)
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Esc collapses the extra carets before any completion/cancel handling.
        if event.keyCode == 53, let host, host.multiCaretState.count > 1 {
            host.collapseMultiCaret()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let host, host.multiCaretState.count > 1 {
            host.collapseMultiCaret()
            return
        }
        super.cancelOperation(sender)
    }

    // MARK: - Editing

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let insertion: String
        if let attributed = string as? NSAttributedString {
            insertion = attributed.string
        } else if let plain = string as? String {
            insertion = plain
        } else {
            insertion = "\(string)"
        }

        if isOverwriteMode, Self.isSingleTypedCharacter(insertion) {
            if let host, host.multiCaretState.count > 1 {
                host.applyMultiCaretOverwrite(insertion)
                return
            }
            if let overwrite = overwriteRange(forReplacementRange: replacementRange) {
                super.insertText(string, replacementRange: overwrite)
                return
            }
        }

        guard let host, host.multiCaretState.count > 1 else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }

        guard !insertion.isEmpty else { return }
        host.applyMultiCaretInsertion(insertion)
    }

    /// Overwrite applies to one typed character. A paste, a tab or a newline
    /// goes through the normal insertion path instead of replacing text.
    private static func isSingleTypedCharacter(_ insertion: String) -> Bool {
        guard insertion.count == 1 else { return false }
        return !insertion.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
    }

    /// The range a single typed character should replace: the composed
    /// character under a zero-length caret, unless the caret sits on a line
    /// ending or at the end of the buffer (typing there appends).
    ///
    /// Returns `nil` when the normal insertion path should run, which also
    /// covers typing over a non-empty selection.
    private func overwriteRange(forReplacementRange replacementRange: NSRange) -> NSRange? {
        guard let storage = textStorage else { return nil }
        let selection = selectedRange
        let range: NSRange
        if replacementRange.location == NSNotFound {
            range = selection
        } else {
            // Only a plain caret qualifies: an explicit replacement range from
            // an input method must not swallow the character after it.
            guard replacementRange.length == 0, replacementRange == selection else {
                return nil
            }
            range = replacementRange
        }
        guard range.length == 0, range.location < storage.length else { return nil }

        let text = storage.string as NSString
        let unit = text.character(at: range.location)
        guard unit != 10, unit != 13 else { return nil }
        return text.rangeOfComposedCharacterSequence(at: range.location)
    }

    override func deleteBackward(_ sender: Any?) {
        guard let host, host.multiCaretState.count > 1 else {
            super.deleteBackward(sender)
            return
        }
        host.applyMultiCaretDeletion(forward: false)
    }

    override func deleteForward(_ sender: Any?) {
        guard let host, host.multiCaretState.count > 1 else {
            super.deleteForward(sender)
            return
        }
        host.applyMultiCaretDeletion(forward: true)
    }

    override func paste(_ sender: Any?) {
        guard let host, host.multiCaretState.count > 1 else {
            super.paste(sender)
            return
        }
        guard let string = NSPasteboard.general.string(forType: .string) else {
            super.paste(sender)
            return
        }
        host.applyMultiCaretInsertion(string)
    }

    // MARK: - Caret rendering

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        guard flag else { return }
        let caretColor = insertionPointColor ?? color
        switch caretStyle {
        case .line:
            var lineRect = rect
            lineRect.size.width = CGFloat(min(max(1, caretWidth), 3))
            caretColor.setFill()
            lineRect.fill()
        case .block:
            let blockRect = blockCaretRect(at: selectedRange().location,
                                           lineHeight: rect.height,
                                           fallbackX: rect.minX,
                                           fallbackY: rect.minY)
            caretColor.withAlphaComponent(0.35).setFill()
            blockRect.fill()
        }
    }

    /// Rect for a block caret covering the character under `characterIndex`.
    private func blockCaretRect(at characterIndex: Int,
                                lineHeight: CGFloat,
                                fallbackX: CGFloat,
                                fallbackY: CGFloat) -> NSRect {
        let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: bodyFont]).width
        let fallback = NSRect(x: fallbackX, y: fallbackY, width: max(spaceWidth, 1), height: lineHeight)

        guard let layoutManager, let textContainer else { return fallback }
        let length = (string as NSString).length
        let index = min(max(0, characterIndex), length)
        let origin = textContainerOrigin

        if index >= length {
            if let extraContainer = layoutManager.extraLineFragmentTextContainer,
               extraContainer === textContainer {
                let fragment = layoutManager.extraLineFragmentRect
                let h = fragment.height > 0 ? fragment.height : lineHeight
                return NSRect(x: origin.x + fragment.minX,
                              y: origin.y + fragment.minY,
                              width: max(spaceWidth, 1),
                              height: h)
            }
            return fallback
        }

        let text = string as NSString
        let ch = text.character(at: index)
        if ch == 0x0A || ch == 0x0D {
            return NSRect(x: fallbackX, y: fallbackY, width: max(spaceWidth, 1), height: lineHeight)
        }

        let glyphIndex = layoutManager.glyphIndexForCharacter(at: index)
        let loc = layoutManager.location(forGlyphAt: glyphIndex)
        var width = spaceWidth
        if glyphIndex + 1 < layoutManager.numberOfGlyphs {
            let nextLoc = layoutManager.location(forGlyphAt: glyphIndex + 1)
            let delta = nextLoc.x - loc.x
            if delta > 0 { width = delta }
        } else {
            let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let delta = used.maxX - loc.x
            if delta > 0 { width = delta }
        }

        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1),
                                                   in: textContainer)
        if glyphRect.height > 0 {
            return NSRect(x: fallbackX, y: origin.y + glyphRect.minY, width: max(width, 1), height: glyphRect.height)
        }
        return NSRect(x: fallbackX, y: fallbackY, width: max(width, 1), height: lineHeight)
    }

    // MARK: - Extra-caret rendering

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawAdditionalCarets()
        guard showsWhitespace || showsEOL || showsIndentGuide
                || showsControlCharacters || showsWrapSymbol else { return }
        drawSymbols(in: dirtyRect)
    }

    private func drawAdditionalCarets() {
        guard let host else { return }

        let state = host.multiCaretState
        guard state.count > 1 else { return }

        let selectionColor = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.22)
        let caretColor = insertionPointColor ?? .textColor
        let fillColor = (caretStyle == .block) ? caretColor.withAlphaComponent(0.35) : caretColor

        for caret in state.carets.dropFirst() {
            if caret.length > 0 {
                selectionColor.setFill()
                for rect in selectionRects(for: caret) {
                    rect.fill()
                }
            }
            guard let rect = caretRect(at: caret.location) else { continue }
            fillColor.setFill()
            rect.fill()
        }
    }

    /// Rect for the insertion point at `characterIndex`, in view coordinates.
    private func caretRect(at characterIndex: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }

        let length = (string as NSString).length
        let index = min(max(0, characterIndex), length)
        let origin = textContainerOrigin
        let width = CGFloat(min(max(1, caretWidth), 3))

        // End of document: TextKit exposes an extra line fragment for the empty
        // line after a trailing newline and for an empty document.
        if index >= length,
           let extraContainer = layoutManager.extraLineFragmentTextContainer,
           extraContainer === textContainer {
            let fragment = layoutManager.extraLineFragmentRect
            let h = max(fragment.height, 1)
            if caretStyle == .block {
                let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                let spaceWidth = (" " as NSString).size(withAttributes: [.font: bodyFont]).width
                return NSRect(x: origin.x + fragment.minX, y: origin.y + fragment.minY, width: max(spaceWidth, 1), height: h)
            }
            return NSRect(x: origin.x + fragment.minX, y: origin.y + fragment.minY, width: width, height: h)
        }

        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else {
            let height = (font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize))
                .boundingRectForFont.height
            if caretStyle == .block {
                let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                let spaceWidth = (" " as NSString).size(withAttributes: [.font: bodyFont]).width
                return NSRect(x: origin.x + textContainer.lineFragmentPadding, y: origin.y, width: max(spaceWidth, 1), height: max(height, 1))
            }
            return NSRect(x: origin.x + textContainer.lineFragmentPadding, y: origin.y, width: width, height: max(height, 1))
        }

        let glyphIndex = index < length
            ? layoutManager.glyphIndexForCharacter(at: index)
            : glyphCount - 1
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        let x = index < length
            ? layoutManager.location(forGlyphAt: glyphIndex).x
            : layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil).maxX

        if caretStyle == .block {
            return blockCaretRect(at: index,
                                  lineHeight: max(fragment.height, 1),
                                  fallbackX: origin.x + x,
                                  fallbackY: origin.y + fragment.minY)
        }
        return NSRect(x: origin.x + x, y: origin.y + fragment.minY, width: width, height: max(fragment.height, 1))
    }

    /// Rects covering a non-primary selection, in view coordinates.
    private func selectionRects(for characterRange: NSRange) -> [NSRect] {
        guard let layoutManager, let textContainer else { return [] }

        let length = (string as NSString).length
        let location = min(max(0, characterRange.location), length)
        let safeRange = NSRange(location: location,
                                length: min(max(0, characterRange.length), length - location))
        guard safeRange.length > 0 else { return [] }

        let glyphRange = layoutManager.glyphRange(forCharacterRange: safeRange,
                                                  actualCharacterRange: nil)
        let origin = textContainerOrigin
        var rects: [NSRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            rects.append(rect.offsetBy(dx: origin.x, dy: origin.y))
        }
        return rects
    }

    // MARK: - Show Symbol rendering
    //
    // Symbols are drawn after the text in `draw(_:)`, in text-container
    // coordinates, from the glyphs the layout manager already laid out inside
    // the dirty rect. There is no overlay view to keep in scroll sync and no
    // per-keystroke document scan: the work is O(visible glyphs).

    /// Paints space dots, tab arrows, control pictures, end-of-line labels,
    /// wrap markers and indent guides for the glyphs intersecting `dirtyRect`
    /// (view coordinates).
    private func drawSymbols(in dirtyRect: NSRect) {
        guard let layoutManager, let textContainer, let storage = textStorage else { return }
        let text = storage.string as NSString
        guard text.length > 0 else { return }

        let origin = textContainerOrigin
        let containerDirty = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerDirty,
                                                  in: textContainer)
        guard glyphRange.length > 0 else { return }

        let foreground = textColor ?? NSColor.secondaryLabelColor
        let whitespaceColor = foreground.withAlphaComponent(0.35)
        let guideColor = foreground.withAlphaComponent(0.22)
        let eolColor = foreground.withAlphaComponent(0.6)
        let bodyFont = font ?? NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize,
                                                           weight: .regular)
        let spaceAdvance = (" " as NSString)
            .size(withAttributes: [.font: bodyFont]).width
        let eolFont = NSFont.monospacedSystemFont(ofSize: max(8, bodyFont.pointSize * 0.7),
                                                  weight: .regular)

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) {
            [weak self] lineRect, usedRect, _, lineGlyphRange, _ in
            guard let self else { return }

            let lineCharRange = layoutManager.characterRange(forGlyphRange: lineGlyphRange,
                                                            actualGlyphRange: nil)
            guard lineCharRange.length > 0 else { return }
            let ending = self.lineEnding(in: text, for: lineCharRange)
            let content = NSRange(location: lineCharRange.location,
                                  length: ending?.contentLength ?? lineCharRange.length)
            let lineMidY = origin.y + lineRect.midY

            if self.showsWhitespace, content.length > 0 {
                for index in content.location..<content.upperBound {
                    let unit = text.character(at: index)
                    guard unit == 0x20 || unit == 0x09 else { continue } // space / tab
                    let glyph = layoutManager.glyphIndexForCharacter(at: index)
                    guard glyph < layoutManager.numberOfGlyphs else { continue }
                    let startX = origin.x + layoutManager.location(forGlyphAt: glyph).x

                    if unit == 0x20 {
                        let diameter: CGFloat = 2
                        let dot = NSRect(x: startX + (spaceAdvance - diameter) / 2,
                                         y: lineMidY - diameter / 2,
                                         width: diameter,
                                         height: diameter)
                        guard dot.intersects(dirtyRect) else { continue }
                        whitespaceColor.setFill()
                        NSBezierPath(ovalIn: dot).fill()
                        continue
                    }

                    let nextX: CGFloat
                    if index + 1 < content.upperBound {
                        let nextGlyph = layoutManager.glyphIndexForCharacter(at: index + 1)
                        nextX = origin.x + layoutManager.location(forGlyphAt: nextGlyph).x
                    } else {
                        nextX = origin.x + usedRect.maxX
                    }
                    // A tab at a soft-wrap boundary reports the next visual
                    // line's origin; fall back to the used width instead.
                    let endX = nextX > startX ? nextX : origin.x + usedRect.maxX
                    guard NSRect(x: startX, y: lineMidY - 4,
                                 width: max(0, endX - startX), height: 8)
                        .intersects(dirtyRect) else { continue }
                    self.drawTabArrow(fromX: startX, toX: endX,
                                      midY: lineMidY, color: whitespaceColor)
                }
            }

            // C0 controls other than Tab/CR/LF get a Unicode control picture
            // (␀ … ␟), Notepad++'s "Show Non-Printing Characters" equivalent.
            if self.showsControlCharacters, content.length > 0 {
                for index in content.location..<content.upperBound {
                    guard let picture = Self.controlPicture(for: text.character(at: index)) else {
                        continue
                    }
                    let glyph = layoutManager.glyphIndexForCharacter(at: index)
                    guard glyph < layoutManager.numberOfGlyphs else { continue }
                    let startX = origin.x + layoutManager.location(forGlyphAt: glyph).x
                    let label = NSAttributedString(
                        string: picture,
                        attributes: [.font: eolFont, .foregroundColor: eolColor])
                    let size = label.size()
                    let box = NSRect(x: startX, y: lineMidY - size.height / 2 - 1,
                                     width: size.width + 2, height: size.height + 2)
                    guard box.intersects(dirtyRect) else { continue }
                    label.draw(at: NSPoint(x: box.minX + 1, y: box.minY + 1))
                }
            }

            if self.showsIndentGuide, content.length > 0 {
                var leadingLength = 0
                while leadingLength < content.length {
                    let unit = text.character(at: content.location + leadingLength)
                    guard unit == 0x20 || unit == 0x09 else { break }
                    leadingLength += 1
                }
                if leadingLength > 0 {
                    let leadingRange = NSRange(location: content.location,
                                               length: leadingLength)
                    let leading = text.substring(with: leadingRange)
                    let runs = WhitespaceGeometry.columnRuns(
                        forLeadingWhitespace: leading, tabSize: self.tabSize)
                    let columns = WhitespaceGeometry.guideColumns(
                        forLeadingWhitespace: leading, tabSize: self.tabSize)
                    for column in columns {
                        guard let x = self.guideX(forColumn: column,
                                                  runs: runs,
                                                  leadingRange: leadingRange,
                                                  contentUpperBound: content.upperBound,
                                                  usedMaxX: usedRect.maxX,
                                                  origin: origin,
                                                  layoutManager: layoutManager) else { continue }
                        guard x >= dirtyRect.minX - 1, x <= dirtyRect.maxX + 1 else { continue }
                        let guide = NSBezierPath()
                        guide.move(to: NSPoint(x: x, y: origin.y + lineRect.minY + 1))
                        guide.line(to: NSPoint(x: x, y: origin.y + lineRect.maxY - 1))
                        guide.lineWidth = 1
                        guide.setLineDash([1, 2], count: 2, phase: 0)
                        guideColor.setStroke()
                        guide.stroke()
                    }
                }
            }

            if self.showsEOL, let ending {
                let label = NSAttributedString(
                    string: ending.label,
                    attributes: [.font: eolFont, .foregroundColor: eolColor])
                let labelSize = label.size()
                let box = NSRect(x: origin.x + usedRect.maxX + 2,
                                 y: lineMidY - 7,
                                 width: labelSize.width + 6,
                                 height: max(12, labelSize.height + 2))
                guard box.intersects(dirtyRect) else { return }
                let border = NSBezierPath(roundedRect: box, xRadius: 2, yRadius: 2)
                border.lineWidth = 1
                eolColor.setStroke()
                border.stroke()
                label.draw(at: NSPoint(x: box.minX + 3,
                                       y: box.midY - labelSize.height / 2))
            }

            // A soft-wrapped fragment has no EOL label of its own; place the ⏎
            // marker at the end of its used width when the logical line keeps
            // going in the next fragment.
            if self.showsWrapSymbol,
               Self.isSoftWrappedFragment(charRange: lineCharRange, text: text) {
                let marker = NSAttributedString(
                    string: "⏎",
                    attributes: [.font: eolFont, .foregroundColor: eolColor])
                let size = marker.size()
                let box = NSRect(x: origin.x + usedRect.maxX - size.width - 1,
                                 y: lineMidY - size.height / 2 - 1,
                                 width: size.width + 2, height: size.height + 2)
                if box.intersects(dirtyRect) {
                    marker.draw(at: NSPoint(x: box.minX + 1, y: box.minY + 1))
                }
            }
        }
    }

    /// The terminator ending `lineRange`, if this laid-out fragment ends a
    /// logical line. TextKit includes the newline in the fragment's character
    /// range; some layouts leave it just past the range, so both cases are
    /// handled.
    private func lineEnding(in text: NSString,
                            for lineRange: NSRange) -> (label: String, contentLength: Int)? {
        if lineRange.length > 0 {
            let last = text.character(at: lineRange.upperBound - 1)
            if last == 10 { // \n
                if lineRange.length >= 2,
                   text.character(at: lineRange.upperBound - 2) == 13 {
                    return (EOLDetective.crlf, lineRange.length - 2)
                }
                return (EOLDetective.lf, lineRange.length - 1)
            }
            if last == 13 {
                if lineRange.upperBound < text.length,
                   text.character(at: lineRange.upperBound) == 10 {
                    return (EOLDetective.crlf, lineRange.length - 1)
                }
                return (EOLDetective.cr, lineRange.length - 1)
            }
        }

        let next = lineRange.upperBound
        guard next < text.length else { return nil }
        let following = text.character(at: next)
        if following == 13 {
            if next + 1 < text.length, text.character(at: next + 1) == 10 {
                return (EOLDetective.crlf, lineRange.length)
            }
            return (EOLDetective.cr, lineRange.length)
        }
        if following == 10 {
            return (EOLDetective.lf, lineRange.length)
        }
        return nil
    }

    /// X coordinate (view space) of indent guide `column`, interpolated inside
    /// a tab's actual laid-out width so guides align with rendered glyphs.
    private func guideX(forColumn column: Int,
                        runs: [WhitespaceGeometry.ColumnRun],
                        leadingRange: NSRange,
                        contentUpperBound: Int,
                        usedMaxX: CGFloat,
                        origin: NSPoint,
                        layoutManager: NSLayoutManager) -> CGFloat? {
        guard let runIndex = runs.firstIndex(where: {
            column > $0.startColumn && column <= $0.endColumn
        }) else { return nil }

        let characterIndex = leadingRange.location + runIndex
        let glyph = layoutManager.glyphIndexForCharacter(at: characterIndex)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let startX = layoutManager.location(forGlyphAt: glyph).x

        let endX: CGFloat
        let nextIndex = characterIndex + 1
        if nextIndex < contentUpperBound {
            let nextGlyph = layoutManager.glyphIndexForCharacter(at: nextIndex)
            endX = nextGlyph < layoutManager.numberOfGlyphs
                ? layoutManager.location(forGlyphAt: nextGlyph).x
                : usedMaxX
        } else {
            endX = usedMaxX
        }

        let run = runs[runIndex]
        let span = CGFloat(max(run.endColumn - run.startColumn, 1))
        let progress = min(max(CGFloat(column - run.startColumn) / span, 0), 1)
        return origin.x + startX + (endX - startX) * progress
    }

    /// A thin horizontal arrow spanning one tab, Notepad++'s tab glyph.
    private func drawTabArrow(fromX: CGFloat, toX: CGFloat, midY: CGFloat,
                              color: NSColor) {
        let start = fromX + 1
        let end = max(start + 1, toX - 1)
        let head = min(3, max(1, (end - start) / 2))

        let path = NSBezierPath()
        path.move(to: NSPoint(x: start, y: midY))
        path.line(to: NSPoint(x: end, y: midY))
        path.move(to: NSPoint(x: end - head, y: midY - head))
        path.line(to: NSPoint(x: end, y: midY))
        path.line(to: NSPoint(x: end - head, y: midY + head))
        path.lineWidth = 1
        color.setStroke()
        path.stroke()
    }
}
