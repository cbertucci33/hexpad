import Foundation

extension CommandRegistry {
    public static func defaultTokenStyleCommands() -> [EditorCommand] {
        styleDefinitionCommands() + styleNavigationCommands()
    }

    private static func styleDefinitionCommands() -> [EditorCommand] {
        var commands: [EditorCommand] = []

        for style in TokenStyleState.styleNumbers {
            commands.append(EditorCommand(
                identifier: "style-all-occurrences-\(style)",
                title: "Style \(style)",
                execute: { text, selection in (text, selection) },
                documentExecute: TokenStyleCommandOps.styleAllOccurrences(style: style)
            ))
        }
        for style in TokenStyleState.styleNumbers {
            commands.append(EditorCommand(
                identifier: "style-one-token-\(style)",
                title: "Style \(style)",
                execute: { text, selection in (text, selection) },
                documentExecute: TokenStyleCommandOps.styleOneToken(style: style)
            ))
        }
        for style in TokenStyleState.styleNumbers {
            commands.append(EditorCommand(
                identifier: "clear-style-\(style)",
                title: "Clear Style \(style)",
                execute: { text, selection in (text, selection) },
                documentExecute: TokenStyleCommandOps.clear(style: style)
            ))
        }
        commands.append(EditorCommand(
            identifier: "clear-style-all",
            title: "Clear All Styles",
            execute: { text, selection in (text, selection) },
            documentExecute: TokenStyleCommandOps.clearAll
        ))
        return commands
    }

    private static func styleNavigationCommands() -> [EditorCommand] {
        var commands: [EditorCommand] = []
        for style in TokenStyleState.styleNumbers {
            commands.append(EditorCommand(
                identifier: "jump-up-\(style)",
                title: "Style \(style)",
                execute: { text, selection in (text, selection) },
                documentExecute: TokenStyleCommandOps.jumpUp(style: style)
            ))
        }
        for style in TokenStyleState.styleNumbers {
            commands.append(EditorCommand(
                identifier: "jump-down-\(style)",
                title: "Style \(style)",
                execute: { text, selection in (text, selection) },
                documentExecute: TokenStyleCommandOps.jumpDown(style: style)
            ))
        }
        for style in TokenStyleState.styleNumbers {
            commands.append(EditorCommand(
                identifier: "copy-styled-text-\(style)",
                title: "Style \(style)",
                execute: { text, selection in (text, selection) },
                documentExecute: { $0 },
                clipboardExecute: TokenStyleCommandOps.copyStyledText(style: style)
            ))
        }
        commands.append(EditorCommand(
            identifier: "copy-styled-text-all",
            title: "All Styles",
            execute: { text, selection in (text, selection) },
            documentExecute: { $0 },
            clipboardExecute: TokenStyleCommandOps.copyAllStyledText
        ))
        return commands
    }

    /// The Edit > Comment/Uncomment block-comment commands.
    ///
    /// The delimiter pair travels as a macro-style parameter in `"open close"`
    /// form so the app can pass the focused language's pair (`<!-- -->`,
    /// `(* *)`, ...). There is deliberately no default pair: a language that
    /// declares no block comment must not be commented with guessed C-family
    /// delimiters. Running the command without a parameter (or with a
    /// malformed one) is therefore a no-op, and menu validation disables the
    /// item for those languages.
    public static func defaultCommentCommands() -> [EditorCommand] {
        [
            blockCommentCommand(identifier: "toggle-block-comment",
                                title: "Block Comment",
                                operation: LineOps.toggleBlockComment),
            blockCommentCommand(identifier: "block-uncomment",
                                title: "Block Uncomment",
                                operation: LineOps.uncommentBlockComment),
            EditorCommand(
                identifier: "single-line-comment",
                title: "Single Line Comment",
                execute: { text, selection in
                    LineOps.setLineComment(text, selection: selection, prefix: "//")
                },
                parameterizedExecute: { parameter in
                    { text, selection in
                        LineOps.setLineComment(text, selection: selection, prefix: parameter)
                    }
                }
            ),
            EditorCommand(
                identifier: "single-line-uncomment",
                title: "Single Line Uncomment",
                execute: { text, selection in
                    LineOps.uncommentLine(text, selection: selection, prefix: "//")
                },
                parameterizedExecute: { parameter in
                    { text, selection in
                        LineOps.uncommentLine(text, selection: selection, prefix: parameter)
                    }
                }
            )
        ]
    }

    private static func blockCommentCommand(identifier: String,
                                            title: String,
                                            operation: @escaping (String, NSRange, String, String)
                                                -> (text: String, selection: NSRange)) -> EditorCommand {
        EditorCommand(
            identifier: identifier,
            title: title,
            execute: { text, selection in (text, selection) },
            parameterizedExecute: { parameter in
                guard let delimiters = blockDelimiters(from: parameter) else {
                    return { text, selection in (text, selection) }
                }
                return { text, selection in
                    operation(text, selection, delimiters.open, delimiters.close)
                }
            }
        )
    }

    /// The N++ Blank Operations that were not already in ``lineOpCommands``:
    /// Remove Blank Lines, the three trims and the blank-line removal variant
    /// already exist there; these three complete the group.
    public static func defaultBlankOpCommands() -> [EditorCommand] {
        blankLineCommands() + whitespaceConversionCommands()
    }

    private static func blankLineCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "open-lines",
                title: "Open Lines",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.openLines, text: text, selection: selection)
                },
                applicability: CommandApplicability.containsNewline
            ),
            EditorCommand(
                identifier: "remove-unnecessary-blank-lines",
                title: "Remove Unnecessary Blank Lines",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.removeUnnecessaryBlankLines,
                                            text: text, selection: selection)
                },
                applicability: CommandApplicability.removeUnnecessaryBlankLinesChanges
            )
        ]
    }

    private static func whitespaceConversionCommands() -> [EditorCommand] {
        eolConversionCommands() + tabSpaceCommands()
    }

    private static func eolConversionCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "eol-to-space",
                title: "EOL to Space",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.eolToWhitespace($0) },
                                            text: text, selection: selection)
                },
                applicability: CommandApplicability.containsNewline
            ),
            EditorCommand(
                identifier: "trim-both-and-eol-to-space",
                title: "Trim both and EOL to Space",
                execute: { text, selection in
                    LineCommandOps.applying(LineOps.trimBothAndEOLToSpace,
                                            text: text, selection: selection)
                },
                applicability: CommandApplicability.lineOpTrimBothAndEOLChanges
            )
        ]
    }

    private static func tabSpaceCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "tab-to-space",
                title: "TAB to Space",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.tabToSpace($0) },
                                            text: text, selection: selection)
                },
                applicability: { state in
                    CommandApplicability.tabToSpaceChanges(CommandApplicability.lineOpSource(state),
                                                           leadingOnly: false)
                }
            ),
            EditorCommand(
                identifier: "tab-to-space-leading",
                title: "TAB to Space (Leading)",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.tabToSpace($0, leadingOnly: true) },
                                            text: text, selection: selection)
                },
                applicability: { state in
                    CommandApplicability.tabToSpaceChanges(CommandApplicability.lineOpSource(state),
                                                           leadingOnly: true)
                }
            ),
            EditorCommand(
                identifier: "space-to-tab-all",
                title: "Space to TAB (All)",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.spaceToTab($0) },
                                            text: text, selection: selection)
                },
                applicability: { state in
                    CommandApplicability.spaceToTabChanges(CommandApplicability.lineOpSource(state),
                                                           leadingOnly: false)
                }
            ),
            EditorCommand(
                identifier: "space-to-tab-leading",
                title: "Space to TAB (Leading)",
                execute: { text, selection in
                    LineCommandOps.applying({ LineOps.spaceToTab($0, leadingOnly: true) },
                                            text: text, selection: selection)
                },
                applicability: { state in
                    CommandApplicability.spaceToTabChanges(CommandApplicability.lineOpSource(state),
                                                           leadingOnly: true)
                }
            )
        ]
    }

    /// Whole-document bookmark line removal, alongside the pinned bookmark
    /// navigation group. It needs ``DocumentState`` because the surviving
    /// bookmarks must slide up to their new line numbers.
    public static func defaultBookmarkLineOpCommands() -> [EditorCommand] {
        [EditorCommand(
            identifier: "remove-non-bookmarked-lines",
            title: "Remove Non-Bookmarked Lines",
            execute: { text, selection in (text, selection) },
            documentExecute: BookmarkCommandOps.removeNonBookmarked,
            applicability: CommandApplicability.removeNonBookmarkedChanges
        )]
    }

    /// Parses the `"open close"` macro parameter for the block-comment command.
    /// A missing or malformed pair returns `nil`; callers treat that as a
    /// no-op rather than guessing delimiters the language may not support.
    static func blockDelimiters(from parameter: String) -> (open: String, close: String)? {
        let parts = parameter.split(maxSplits: 1,
                                    omittingEmptySubsequences: false,
                                    whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            return nil
        }
        return (String(parts[0]), String(parts[1]))
    }

    /// Returns the command registered under `identifier`, if any.
    public func command(for identifier: String) -> EditorCommand? {
        lookup[identifier]
    }

    /// Rebuilds only `toggle-line-comment` with a new line-comment prefix.
    ///
    /// The app owns one registry for every document, so its comment prefix has
    /// to follow the focused document's language. This swaps that single
    /// command in place — same identifier, title and parameter support — and
    /// leaves every other command (and the lookup built from them) untouched.
    /// Menus, keybindings and macro steps therefore keep resolving the same
    /// commands they did before the document changed.
    ///
    /// A `nil` prefix means the focused language declares no line comment.
    /// The command stays registered (so the menu/keybinding shape is stable)
    /// but becomes a no-op; validation disables its menu item.
    public mutating func updatedLineCommentPrefix(_ prefix: String?) {
        let replacement = CommandRegistry.toggleLineCommentCommand(prefix: prefix ?? "")
        guard let index = commands.firstIndex(where: { $0.identifier == replacement.identifier }) else {
            return
        }
        commands[index] = replacement
        lookup[replacement.identifier] = replacement
    }

    /// Runs the command registered under `identifier`.
    ///
    /// Returns `nil` when no command with that identifier exists.
    public func execute(_ identifier: String,
                        text: String,
                        selection: NSRange) -> (text: String, selection: NSRange)? {
        command(for: identifier)?.execute(text, selection)
    }

    /// Runs the command registered under `identifier`, passing `parameter`
    /// when the command supports one.
    ///
    /// A `nil` parameter behaves exactly like ``execute(_:text:selection:)``.
    /// A command that does not accept parameters ignores a non-`nil` value.
    ///
    /// Returns `nil` when no command with that identifier exists.
    public func execute(_ identifier: String,
                        parameter: String?,
                        text: String,
                        selection: NSRange) -> (text: String, selection: NSRange)? {
        guard let command = command(for: identifier) else { return nil }
        if let parameter, let makeAction = command.parameterizedExecute {
            return makeAction(parameter)(text, selection)
        }
        return command.execute(text, selection)
    }

    /// Runs the command registered under `identifier` against a full document
    /// state, including bookmarks.
    ///
    /// Text-only commands run through their existing ``EditorCommand/execute``
    /// action and the caller's ``DocumentState/bookmarkState`` is preserved
    /// unchanged. Bookmark commands use their state-aware action instead.
    ///
    /// Returns `nil` when no command with that identifier exists.
    public func execute(_ identifier: String,
                        on state: DocumentState) -> DocumentState? {
        guard let command = command(for: identifier) else { return nil }
        if let documentExecute = command.documentExecute {
            return documentExecute(state)
        }
        let result = command.execute(state.text, state.selection)
        return DocumentState(text: result.text,
                             selection: result.selection,
                             bookmarkState: state.bookmarkState,
                             tokenStyleState: state.tokenStyleState)
    }

    /// Runs the command registered under `identifier` with a clipboard
    /// snapshot.
    ///
    /// Commands with a ``EditorCommand/clipboardExecute`` action receive
    /// `clipboard` and may return a new payload. Every other command runs
    /// through ``execute(_:on:)`` and leaves the payload untouched.
    ///
    /// Returns `nil` when no command with that identifier exists.
    public func execute(_ identifier: String,
                        on state: DocumentState,
                        clipboard: String?) -> (state: DocumentState, clipboard: String?)? {
        guard let command = command(for: identifier) else { return nil }
        if let clipboardExecute = command.clipboardExecute {
            return clipboardExecute(state, clipboard)
        }
        guard let result = execute(identifier, on: state) else { return nil }
        return (result, nil)
    }

    /// Runs a view-only command through the supplied editor context.
    ///
    /// Returns `nil` when no command with that identifier exists or when the
    /// command is not view-only. A view command with no matching hook in
    /// `context` returns `false` and changes nothing.
    public func executeView(_ identifier: String,
                            context: EditorCommandContext) -> Bool? {
        guard let command = command(for: identifier),
              let viewExecute = command.viewExecute else { return nil }
        return viewExecute(context)
    }
}
