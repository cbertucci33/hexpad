import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func startMacroRecording(name: String = "Macro") {
        macroRecorder.startRecording(name: name)
        flashStatus("Recording macro…")
    }
    func stopMacroRecording() {
        guard macroRecorder.isRecording else { return }
        macroRecorder.stopRecording()
        lastMacro = macroRecorder
        flashStatus(macroRecorder.isEmpty
                    ? "Macro recorded with no steps"
                    : "Macro recorded: \(macroRecorder.stepCount) step\(macroRecorder.stepCount == 1 ? "" : "s")")
    }
    @discardableResult
    func saveRecording(named name: String) throws -> MacroModel? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !macroRecorder.isEmpty else { return nil }

        var macro = macroRecorder
        macro.name = trimmed
        try MacroStore.set(macro)
        macroRecorder.name = trimmed
        lastMacro = macro
        flashStatus("Saved macro “\(trimmed)”")
        return macro
    }
    @discardableResult
    func playMacro(_ macro: MacroModel) -> Bool {
        guard !macro.isEmpty,
              let editor = editorContainer,
              let doc = tabStore.selectedDocument else { return false }

        let replay = macro.replay(using: commandRegistry,
                                  text: doc.text,
                                  selection: editor.textView.selectedRange,
                                  bookmarkState: doc.bookmarkState,
                                  tokenStyleState: doc.editorState.tokenStyleState)
        lastMacro = macro

        let result = DocumentState(text: replay.text,
                                   selection: replay.selection,
                                   bookmarkState: replay.bookmarkState,
                                   tokenStyleState: replay.tokenStyleState)
        let applied = applyCommandResult(result, to: doc, editor: editor)

        if replay.skippedCount > 0 {
            let total = replay.stepResults.count
            let suffix = total == 1 ? "" : "s"
            flashStatus("Macro “\(macro.name)”: \(replay.skippedCount) of \(total) step\(suffix) skipped")
        } else if applied {
            flashStatus("Played macro “\(macro.name)”")
        }
        return applied
    }
}
