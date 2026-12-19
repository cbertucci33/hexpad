import AppKit
import Foundation
import HexpadKit

extension MainWindowController {

    /// The focused group's store. With the split closed this is group 1, which
    /// is exactly the old single-store behaviour.
    var tabStore: TabStore { activePane.tabStore }
    var activePane: TabGroupPane {
        focusedGroup == .secondary ? (secondaryPane ?? primaryPane) : primaryPane
    }
    var allPanes: [TabGroupPane] {  // harness-visible (was private)
        secondaryPane.map { [primaryPane, $0] } ?? [primaryPane]
    }
    /// Panes with the focused one last, for passes whose shared end state must
    /// belong to the editor that can receive keystrokes (highlighting).
    var panesFocusedLast: [TabGroupPane] {
        focusedGroup == .primary ? Array(allPanes.reversed()) : allPanes
    }
    var isSplitViewOpen: Bool { secondaryPane != nil }
    /// The text view backing the focused document. Exposed for menu
    /// validation/action tests in the app test bundle.
    var editorTextView: NSTextView? { editorContainer?.textView }
    /// The focused editor, exposed for menu validation and app tests that need
    /// to inspect the multi-caret state a Search command produced.
    var focusedEditor: EditorContainer? { editorContainer }
    /// The current find query. These commands deliberately reuse the FindBar's
    /// field the same way `showDocumentSearchResults` does; they do not own a
    /// second query store.
    var findQuery: String { findBar?.searchField.stringValue ?? "" }
    /// Whether the macro recorder is currently appending commands.
    var isRecordingMacro: Bool { macroRecorder.isRecording }
    // Subviews. The focused group's views are reached through these computed
    // names, so the existing command paths follow focus without a second copy
    // of each action.
    var editorContainer: EditorContainer? { activePane.editor }
}
