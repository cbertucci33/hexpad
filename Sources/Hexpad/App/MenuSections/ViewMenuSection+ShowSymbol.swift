import AppKit
import HexpadKit

/// View-only Show Symbol state for the two wave 4A glyph families. They are
/// not fields on `Preferences` (that type is owned by another lane), so they
/// live in UserDefaults under the text view's own keys; the text view reads
/// them on its first preference push and the menu action writes them.
enum ShowSymbolExtras {
    static var showControlCharacters: Bool {
        get { UserDefaults.standard.bool(forKey: MultiCaretTextView.controlCharactersDefaultsKey) }
        set { UserDefaults.standard.set(newValue,
                                        forKey: MultiCaretTextView.controlCharactersDefaultsKey) }
    }

    static var showWrapSymbol: Bool {
        get { UserDefaults.standard.bool(forKey: MultiCaretTextView.wrapSymbolDefaultsKey) }
        set { UserDefaults.standard.set(newValue,
                                        forKey: MultiCaretTextView.wrapSymbolDefaultsKey) }
    }
}

extension HexpadAppDelegate {
    /// View > Show Symbol > Show Non-Printing Characters. Flips the render flag
    /// on every open editor (both split groups) and updates the menu checkmark.
    @objc func toggleShowControlCharacters(_ sender: Any?) {
        ShowSymbolExtras.showControlCharacters.toggle()
        applyShowSymbolExtras()
        (sender as? NSMenuItem)?.state = ShowSymbolExtras.showControlCharacters ? .on : .off
    }

    /// View > Show Symbol > Show Wrap Symbol.
    @objc func toggleShowWrapSymbol(_ sender: Any?) {
        ShowSymbolExtras.showWrapSymbol.toggle()
        applyShowSymbolExtras()
        (sender as? NSMenuItem)?.state = ShowSymbolExtras.showWrapSymbol ? .on : .off
    }

    private func applyShowSymbolExtras() {
        guard let controller = activeController else { return }
        let showControlCharacters = ShowSymbolExtras.showControlCharacters
        let showWrapSymbol = ShowSymbolExtras.showWrapSymbol
        for pane in controller.allPanes {
            pane.editor.textView.setExtraSymbolVisibility(
                showControlCharacters: showControlCharacters,
                showWrapSymbol: showWrapSymbol)
        }
    }
}
