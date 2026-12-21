import Foundation

extension CommandRegistry {
    public static func defaultLineOpsRemainderCommands() -> [EditorCommand] {
        lineOpsRemainderSortCommands() + lineOpsRemainderCleanupCommands()
    }

    private static func lineOpsRemainderSortCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "sort-lines-by-length-ascending",
                title: "Sort Lines By Length Ascending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesByLengthAscending,
                                            text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-by-length-descending",
                title: "Sort Lines By Length Descending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesByLengthDescending,
                                            text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-lexicographically-ascending-ignoring-case",
                title: "Sort Lines Lex. Ascending Ignoring Case",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesLexicographicallyIgnoringCaseAscending,
                                            text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-lexicographically-descending-ignoring-case",
                title: "Sort Lines Lex. Descending Ignoring Case",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesLexicographicallyIgnoringCaseDescending,
                                            text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-decimal-comma-ascending",
                title: "Sort Lines As Decimals (Comma) Ascending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesDecimalCommaAscending,
                                            text: text, selection: selection)
                }
            )
        ]
    }

    private static func lineOpsRemainderCleanupCommands() -> [EditorCommand] {
        lineOpsRemainderCleanupACommands() + lineOpsRemainderCleanupBCommands()
    }

    private static func lineOpsRemainderCleanupACommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "sort-lines-decimal-comma-descending",
                title: "Sort Lines As Decimals (Comma) Descending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesDecimalCommaDescending,
                                            text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-locale-ascending",
                title: "Sort Lines In Locale Order Ascending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesLocaleAwareAscending,
                                            text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "sort-lines-locale-descending",
                title: "Sort Lines In Locale Order Descending",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.sortLinesLocaleAwareDescending,
                                            text: text, selection: selection)
                }
            )
        ]
    }

    private static func lineOpsRemainderCleanupBCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "randomize-line-order",
                title: "Randomize Line Order",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.randomizeLines($0) }, text: text, selection: selection)
                }
            ),
            EditorCommand(
                identifier: "split-lines",
                title: "Split Lines",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.splitLines($0, atColumn: 80) },
                                            text: text, selection: selection)
                },
                parameterizedExecute: { parameter in
                    let column = Int(parameter.trimmingCharacters(in: .whitespaces)) ?? 80
                    return { text, selection in
                        LineCommandOps.applying({ LineOps.splitLines($0, atColumn: column) },
                                                text: text, selection: selection)
                    }
                }
            ),
            EditorCommand(
                identifier: "join-lines",
                title: "Join Lines",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.joinSelectedLines, text: text, selection: selection)
                }
            )
        ]
    }

    /// The Edit > Convert Case to commands, in Notepad++ menu order.
    ///
    /// Each command converts the selection, or the word at the caret when the
    /// selection is empty, as one undoable edit. The blend variants preserve
    /// words that are already all upper case (acronyms).
    public static func defaultCaseCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "case-uppercase",
                title: "UPPERCASE",
                execute: CaseOps.uppercase,
                applicability: CommandApplicability.caseUppercaseChanges
            ),
            EditorCommand(
                identifier: "case-lowercase",
                title: "lowercase",
                execute: CaseOps.lowercase,
                applicability: CommandApplicability.caseLowercaseChanges
            ),
            EditorCommand(
                identifier: "case-proper",
                title: "Proper Case",
                execute: CaseOps.properCase,
                applicability: { CommandApplicability.caseProperChanges($0, blend: false) }
            ),
            EditorCommand(
                identifier: "case-proper-blend",
                title: "Proper Case (blend)",
                execute: CaseOps.properCaseBlend,
                applicability: { CommandApplicability.caseProperChanges($0, blend: true) }
            ),
            EditorCommand(
                identifier: "case-sentence",
                title: "Sentence case",
                execute: CaseOps.sentenceCase,
                applicability: { CommandApplicability.caseSentenceChanges($0, blend: false) }
            ),
            EditorCommand(
                identifier: "case-sentence-blend",
                title: "Sentence case (blend)",
                execute: CaseOps.sentenceCaseBlend,
                applicability: { CommandApplicability.caseSentenceChanges($0, blend: true) }
            ),
            EditorCommand(
                identifier: "case-invert",
                title: "iNVERT cASE",
                execute: CaseOps.invertCase,
                applicability: CommandApplicability.caseHasCasedTarget
            ),
            EditorCommand(
                identifier: "case-random",
                title: "ranDOm CasE",
                execute: CaseOps.randomCase,
                applicability: CommandApplicability.caseHasCasedTarget
            )
        ]
    }

    /// The Edit > Indent commands, in Notepad++ menu order.
    ///
    /// Both operate on every line touched by the selection, or the caret's
    /// line when the selection is collapsed. `indentSettings` is the fallback
    /// policy; the app passes its live Preferences through the macro-style
    /// parameter ("tabs:4" / "spaces:4") so the command follows the user's
    /// tabs-vs-spaces choice and tab width.
    public static func defaultIndentCommands(settings: IndentSettings = .default) -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "indent-increase",
                title: "Increase Line Indent",
                execute: { text, selection in
                    IndentOps.indentLines(text, selection: selection, settings: settings)
                },
                parameterizedExecute: { parameter in
                    let resolved = IndentSettings(parameter: parameter) ?? settings
                    return { text, selection in
                        IndentOps.indentLines(text, selection: selection, settings: resolved)
                    }
                }
            ),
            EditorCommand(
                identifier: "indent-decrease",
                title: "Decrease Line Indent",
                execute: { text, selection in
                    IndentOps.dedentLines(text, selection: selection, settings: settings)
                },
                parameterizedExecute: { parameter in
                    let resolved = IndentSettings(parameter: parameter) ?? settings
                    return { text, selection in
                        IndentOps.dedentLines(text, selection: selection, settings: resolved)
                    }
                }
            )
        ]
    }

    /// The view-only commands, in menu order.
    ///
    /// They carry no document transformation; the app supplies the actual
    /// folding/wrapping hooks through ``EditorCommandContext``. Recording works
    /// exactly like any other command, but pure text replay reports them as
    /// unchanged because view state is not part of ``DocumentState``.
    public static func defaultViewCommands() -> [EditorCommand] {
        var commands: [EditorCommand] = [
            EditorCommand(identifier: "fold-all",
                          title: "Fold All",
                          viewExecute: { $0.foldAll?() ?? false }),
            EditorCommand(identifier: "unfold-all",
                          title: "Unfold All",
                          viewExecute: { $0.unfoldAll?() ?? false }),
            EditorCommand(identifier: "fold-current-level",
                          title: "Fold Current Level",
                          viewExecute: { $0.foldCurrentLevel?() ?? false }),
            EditorCommand(identifier: "unfold-current-level",
                          title: "Unfold Current Level",
                          viewExecute: { $0.unfoldCurrentLevel?() ?? false })
        ]
        for level in 1...8 {
            commands.append(EditorCommand(identifier: "fold-level-\(level)",
                                          title: "Fold Level \(level)",
                                          viewExecute: { $0.foldLevel?(level) ?? false }))
        }
        for level in 1...8 {
            commands.append(EditorCommand(identifier: "unfold-level-\(level)",
                                          title: "Unfold Level \(level)",
                                          viewExecute: { $0.unfoldLevel?(level) ?? false }))
        }
        commands.append(EditorCommand(identifier: "toggle-word-wrap",
                                      title: "Word Wrap",
                                      viewExecute: { $0.toggleWordWrap?() ?? false }))
        return commands
    }

    /// The Search > Multi-select commands, in Notepad++ menu order.
    ///
    /// These are view-only commands: the caret set and the find query are owned
    /// by the app, so their real effect runs through
    /// ``EditorCommandContext/multiSelect``. The pure `execute` is the identity
    /// for the same reason folding is — replay and macros can still record the
    /// identifier, but a headless run is a no-op.
    ///
    /// "Multi-select Next" is one menu item whose submenu carries the three
    /// mode commands below. The pinned mapping is Ignore Case = case-insensitive,
    /// Match Case = case-sensitive, Whole Word = case-insensitive + whole word.
    public static func defaultMultiSelectCommands() -> [EditorCommand] {
        [
            EditorCommand(identifier: "select-all-occurrences",
                          title: "Select All Occurrences",
                          viewExecute: { $0.multiSelect?(.selectAllOccurrences) ?? false }),
            EditorCommand(identifier: "multi-select-next-ignore-case",
                          title: "Ignore Case",
                          viewExecute: { $0.multiSelect?(.nextIgnoreCase) ?? false }),
            EditorCommand(identifier: "multi-select-next-match-case",
                          title: "Match Case",
                          viewExecute: { $0.multiSelect?(.nextMatchCase) ?? false }),
            EditorCommand(identifier: "multi-select-next-whole-word",
                          title: "Whole Word",
                          viewExecute: { $0.multiSelect?(.nextWholeWord) ?? false }),
            EditorCommand(identifier: "multi-select-undo-latest",
                          title: "Undo Latest Multi-select",
                          viewExecute: { $0.multiSelect?(.undoLatest) ?? false }),
            EditorCommand(identifier: "multi-select-skip-current",
                          title: "Skip Current and Go to Next",
                          viewExecute: { $0.multiSelect?(.skipCurrentAndGoToNext) ?? false })
        ]
    }

    /// The Search > Begin/End Select commands, in menu order.
    ///
    /// These are view-only toggles driven through
    /// ``EditorCommandContext/beginEndSelect``: the anchor is per-editor UI
    /// state, so like the Multi-select group they stay out of ``allCommands``.
    /// They occupy their own list rather than extending ``multiSelectCommands``
    /// because that list's exact shape is pinned by the P17g-1 tests.
    public static func defaultBeginEndSelectCommands() -> [EditorCommand] {
        [
            EditorCommand(identifier: "begin-end-select",
                          title: "Begin/End Select",
                          viewExecute: { $0.beginEndSelect?(.standard) ?? false }),
            EditorCommand(identifier: "begin-end-select-column",
                          title: "Begin/End Select in Column Mode",
                          viewExecute: { $0.beginEndSelect?(.column) ?? false })
        ]
    }

    /// The Search > token style commands, in Notepad++ menu order.
    ///
    /// Each style is a document command: the pure text path is an identity
    /// transform because styles live in ``DocumentState/tokenStyleState``.
    /// Copy commands only write the pasteboard, so they provide a
    /// ``EditorCommand/clipboardExecute`` action.
}
