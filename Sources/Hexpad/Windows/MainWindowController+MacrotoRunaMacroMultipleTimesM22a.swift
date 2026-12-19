import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func canRunMacroMultipleTimes() -> Bool {
        tabStore.selectedDocument != nil && !(lastMacro?.isEmpty ?? true)
    }
    func runMacroMultipleTimes(count: Int, untilEOF: Bool) {
        guard let macro = lastMacro,
              !macro.isEmpty,
              editorContainer != nil,
              tabStore.selectedDocument != nil else { return }

        var passes = 0
        if untilEOF {
            while passes < Self.macroRepeatEOFCap {
                let textBefore = tabStore.selectedDocument?.text
                _ = playMacro(macro)
                passes += 1
                if tabStore.selectedDocument?.text == textBefore { break }
            }
            if passes >= Self.macroRepeatEOFCap {
                flashStatus("Macro “\(macro.name)”: reached the \(Self.macroRepeatEOFCap)-pass cap to end of file")
            }
        } else {
            for _ in 0..<max(0, count) {
                _ = playMacro(macro)
                passes += 1
            }
        }
        lastMacroRepeatPasses = passes
    }
}
