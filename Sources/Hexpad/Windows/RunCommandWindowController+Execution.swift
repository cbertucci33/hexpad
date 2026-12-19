import AppKit
import Foundation
import HexpadKit

extension RunCommandWindowController {
    // MARK: - Running

    @objc func runFromControls() {
        executeCommand(commandField.stringValue)
    }

    /// Runs `command` with the dialog's policy timeout and shows the result.
    ///
    /// The placeholder context is resolved *now*, not when the panel opened.
    /// The completion is delivered on the main queue after the output view and
    /// status label have been updated; tests use it to await the subprocess.
    func executeCommand(_ command: String,
                        completion: ((Result<ExternalCommandResult, ExternalCommandError>) -> Void)? = nil) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunning else { return }

        isRunning = true
        runButton.isEnabled = false
        statusLabel.stringValue = "Running…"
        outputTextView.string = ""

        let context = contextProvider?() ?? ExternalCommandContext()
        let options = ExternalCommandOptions(timeout: commandTimeout)

        ExternalCommandRunner.run(trimmed, context: context, options: options) { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self else { return }
                self.finish(outcome)
                completion?(outcome)
            }
        }
    }

    func finish(_ outcome: Result<ExternalCommandResult, ExternalCommandError>) {
        isRunning = false
        runButton.isEnabled = true

        switch outcome {
        case .success(let result):
            outputTextView.string = Self.outputText(for: result)
            if result.didTimeOut {
                statusLabel.stringValue = "Timed out after \(Self.durationText(result.duration))"
            } else if result.succeeded {
                statusLabel.stringValue = "Finished"
            } else {
                statusLabel.stringValue = "Exited with code \(result.exitCode)"
            }
        case .failure(.launchFailed(let shell, let reason)):
            outputTextView.string = "Could not launch \(shell): \(reason)"
            statusLabel.stringValue = "Command did not start"
        }
    }

    // MARK: - Output formatting

    /// Renders one runner result for the read-only output view. stdout and
    /// stderr are kept visually distinct; the footer carries the exit code and
    /// duration (or the timeout notice).
    static func outputText(for result: ExternalCommandResult) -> String {
        var parts: [String] = ["$ \(result.command)"]

        if !result.standardOutput.isEmpty {
            parts.append(result.standardOutput)
        }
        if !result.standardError.isEmpty {
            parts.append("stderr:\n\(result.standardError)")
        }
        if result.standardOutput.isEmpty && result.standardError.isEmpty {
            parts.append("(no output)")
        }

        let duration = durationText(result.duration)
        if result.didTimeOut {
            parts.append("--- Timed out after \(duration) (exit \(result.exitCode)) ---")
        } else {
            parts.append("--- Exit code: \(result.exitCode) (\(duration)) ---")
        }
        return parts.joined(separator: "\n")
    }

    static func durationText(_ duration: TimeInterval) -> String {
        String(format: "%.2f s", duration)
    }
}

// MARK: - Placeholder context

extension RunCommandWindowController {

    /// Builds the `$(...)` context from a document and a caret location.
    ///
    /// The line number comes from the same ``LineIndex`` the status bar caches
    /// (and the same one-based convention), so `$(CURRENT_LINE)` always agrees
    /// with the Ln label on screen. Only reads the model; nothing here mutates
    /// the document or its undo stack.
    static func context(for document: DocumentModel,
                        caretLocation: Int) -> ExternalCommandContext {
        let text = document.text
        let length = (text as NSString).length
        let caret = min(max(0, caretLocation), length)
        let line = LineIndex(text).line(of: caret)
        return ExternalCommandContext(filePath: document.filePath?.path,
                                      lineNumber: line)
    }
}
