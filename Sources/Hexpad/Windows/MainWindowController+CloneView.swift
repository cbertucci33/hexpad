import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canCloneToOtherView() -> Bool {
        canMoveToOtherView()
    }
    func canSynchronizeScrolling() -> Bool {
        isSplitViewOpen
    }
    func applyPreferences(to editor: EditorContainer, for document: DocumentModel?) {
        editor.setBodyFont(PreferencesApplier.resolvedFont(family: preferences.fontFamily,
                                                            size: preferences.fontSize))
        editor.setWordWrapEnabled(document?.wordWrapEnabled ?? preferences.wordWrap)
        editor.setMinimapVisible(preferences.minimapVisible)
        // Show Symbol options are global and stateless per document, so every
        // bind re-applies them without writing anything back to the tab.
        editor.setShowSymbols(showWhitespace: preferences.showWhitespace,
                              showEOL: preferences.showEOL,
                              showIndentGuide: preferences.showIndentGuide,
                              tabSize: preferences.tabSize)
        editor.smartHighlightEnabled = preferences.smartHighlightEnabled
        editor.matchTagHighlightEnabled = preferences.matchTagHighlightEnabled
        editor.setCaretAndCurrentLineAppearance(
            currentLineIndicator: CurrentLineIndicator(rawValue: preferences.currentLineIndicator) ?? .none,
            currentLineFrameWidth: preferences.currentLineFrameWidth,
            caretWidth: preferences.caretWidth,
            caretStyle: CaretStyle(rawValue: preferences.caretStyle) ?? .line)
        editor.textView.isContinuousSpellCheckingEnabled = preferences.spellCheckMode == "all"
    }
    func applyPreferences() {
        for pane in allPanes {
            applyPreferences(to: pane.editor, for: pane.tabStore.selectedDocument)
        }
        if let doc = tabStore.selectedDocument {
            rehighlightAll(in: activePane.editor, document: doc)
        }
        refreshSpellCheck()
    }
}
