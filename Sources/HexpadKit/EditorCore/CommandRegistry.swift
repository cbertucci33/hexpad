import Foundation

public struct CommandRegistry {

    /// The line-editing commands, in menu order.
    ///
    /// Bookmark, Tools, Line Ops and view commands live in their own lists so
    /// existing callers that iterate this list keep seeing exactly the
    /// line-editing menu. Mutable internally so ``updatedLineCommentPrefix(_:)``
    /// can swap one command without rebuilding the whole registry; callers
    /// outside the Kit still see a read-only list.
    public internal(set) var commands: [EditorCommand]

    /// The bookmark navigation commands, in menu order.
    public let bookmarkCommands: [EditorCommand]

    /// The Tools commands (hash digests and date/time insertion), in menu order.
    public let toolCommands: [EditorCommand]

    /// The Edit > Insert > Date Time commands, in menu order.
    ///
    /// Separate from ``toolCommands`` so the legacy Tools date items keep
    /// their identifiers while the N++-shaped Edit submenu gets its own three
    /// commands, including the user-customized format.
    public let dateCommands: [EditorCommand]

    /// The bulk line operations, in menu order.
    public let lineOpCommands: [EditorCommand]

    /// The Edit > Convert Case to commands, in menu order.
    public let caseCommands: [EditorCommand]

    /// The Edit > Indent commands, in menu order.
    public let indentCommands: [EditorCommand]

    /// The view-only commands (folding and word wrap), in menu order.
    public let viewCommands: [EditorCommand]

    /// The Search > token style commands, in menu order.
    public let tokenStyleCommands: [EditorCommand]

    /// The Search > Multi-select commands, in menu order.
    public let multiSelectCommands: [EditorCommand]

    /// The Search > Begin/End Select commands (P17g-2), in menu order.
    ///
    /// These view-only toggles sit next to the Multi-select group in the menu,
    /// but live in their own list because that group's exact shape is pinned by
    /// existing tests. Like Multi-select they are absent from ``allCommands``
    /// and reached through ``command(for:)``.
    public let beginEndSelectCommands: [EditorCommand]

    /// The Edit > Comment/Uncomment commands (block comment). Kept in their own
    /// group so the pinned Text-menu ``commands`` list stays unchanged.
    public let commentCommands: [EditorCommand]

    /// The remaining N++ Blank Operations. They are registered for lookup but
    /// absent from ``allCommands``, just like the Multi-select groups, so the
    /// legacy command groups keep their pinned shape.
    public let blankOpCommands: [EditorCommand]

    /// The remainder of the N++ Line Operations (sort by length, case-insensitive
    /// lex, comma decimals, locale order, randomize, split and join). They are
    /// registered for lookup but kept out of ``allCommands`` and the pinned
    /// ``lineOpCommands`` array exactly like ``blankOpCommands``, so existing
    /// callers keep seeing the original Line Ops menu shape.
    public let lineOpsRemainderCommands: [EditorCommand]

    /// Whole-document bookmark line operations that are not part of the pinned
    /// ``bookmarkCommands`` navigation group (Remove Non-Bookmarked Lines).
    public let bookmarkLineOpCommands: [EditorCommand]

    var lookup: [String: EditorCommand]

    /// All commands offered by this registry, line-editing commands first.
    ///
    /// The newer Search groups (Multi-select and Begin/End Select) are
    /// intentionally not part of this legacy list: callers that enumerate it
    /// expect the original command groups only, and the new commands are
    /// reached through their own lists and ``command(for:)`` instead.
    public var allCommands: [EditorCommand] {
        commands + bookmarkCommands + toolCommands + dateCommands + lineOpCommands
            + caseCommands + indentCommands + viewCommands + tokenStyleCommands
    }

    /// Creates a registry containing the default command groups.
    ///
    /// - Parameters:
    ///   - lineCommentPrefix: Prefix used by `toggle-line-comment`.
    ///   - indentSettings: Fallback whitespace policy for the Edit > Indent
    ///     commands when they run without a macro parameter. The app supplies
    ///     its Preferences policy through the parameter instead.
    ///   - now: Clock used by the `insert-date`/`insert-time`/`insert-datetime`
    ///     commands. It is read at execution time, so replay inserts a fresh
    ///     timestamp instead of the one captured while recording. Tests pass a
    ///     fixed closure for deterministic output.
    public init(lineCommentPrefix: String = "//",
                indentSettings: IndentSettings = .default,
                now: @escaping () -> Date = Date.init) {
        self.init(commands: CommandRegistry.defaultCommands(lineCommentPrefix: lineCommentPrefix),
                  bookmarkCommands: CommandRegistry.defaultBookmarkCommands(),
                  toolCommands: CommandRegistry.defaultToolCommands(now: now),
                  dateCommands: CommandRegistry.defaultDateCommands(now: now),
                  lineOpCommands: CommandRegistry.defaultLineOpCommands(),
                  caseCommands: CommandRegistry.defaultCaseCommands(),
                  indentCommands: CommandRegistry.defaultIndentCommands(settings: indentSettings),
                  viewCommands: CommandRegistry.defaultViewCommands(),
                  tokenStyleCommands: CommandRegistry.defaultTokenStyleCommands(),
                  multiSelectCommands: CommandRegistry.defaultMultiSelectCommands(),
                  beginEndSelectCommands: CommandRegistry.defaultBeginEndSelectCommands(),
                  commentCommands: CommandRegistry.defaultCommentCommands(),
                  blankOpCommands: CommandRegistry.defaultBlankOpCommands(),
                  lineOpsRemainderCommands: CommandRegistry.defaultLineOpsRemainderCommands(),
                  bookmarkLineOpCommands: CommandRegistry.defaultBookmarkLineOpCommands())
    }

    /// Creates a registry from explicit command lists. When identifiers
    /// collide the first command wins for lookup; groups are searched in the
    /// order listed by ``allCommands``.
    public init(commands: [EditorCommand],
                bookmarkCommands: [EditorCommand] = [],
                toolCommands: [EditorCommand] = [],
                dateCommands: [EditorCommand] = [],
                lineOpCommands: [EditorCommand] = [],
                caseCommands: [EditorCommand] = [],
                indentCommands: [EditorCommand] = [],
                viewCommands: [EditorCommand] = [],
                tokenStyleCommands: [EditorCommand] = [],
                multiSelectCommands: [EditorCommand] = [],
                beginEndSelectCommands: [EditorCommand] = [],
                commentCommands: [EditorCommand] = [],
                blankOpCommands: [EditorCommand] = [],
                lineOpsRemainderCommands: [EditorCommand] = [],
                bookmarkLineOpCommands: [EditorCommand] = []) {
        self.commands = commands
        self.bookmarkCommands = bookmarkCommands
        self.toolCommands = toolCommands
        self.dateCommands = dateCommands
        self.lineOpCommands = lineOpCommands
        self.caseCommands = caseCommands
        self.indentCommands = indentCommands
        self.viewCommands = viewCommands
        self.tokenStyleCommands = tokenStyleCommands
        self.multiSelectCommands = multiSelectCommands
        self.beginEndSelectCommands = beginEndSelectCommands
        self.commentCommands = commentCommands
        self.blankOpCommands = blankOpCommands
        self.lineOpsRemainderCommands = lineOpsRemainderCommands
        self.bookmarkLineOpCommands = bookmarkLineOpCommands
        var lookup: [String: EditorCommand] = [:]
        for command in commands + bookmarkCommands + toolCommands + dateCommands
            + lineOpCommands + caseCommands + indentCommands + viewCommands
            + tokenStyleCommands + multiSelectCommands + beginEndSelectCommands
            + commentCommands + blankOpCommands + lineOpsRemainderCommands
            + bookmarkLineOpCommands
        where lookup[command.identifier] == nil {
            lookup[command.identifier] = command
        }
        self.lookup = lookup
    }

    /// A registry with the standard commands and the given line comment prefix.
    public init(lineCommentPrefix: String = "//") {
        self.init(
            commands: Self.defaultCommands(lineCommentPrefix: lineCommentPrefix),
            bookmarkCommands: Self.defaultBookmarkCommands(),
            toolCommands: Self.defaultToolCommands(),
            dateCommands: Self.defaultDateCommands(),
            lineOpCommands: Self.defaultLineOpCommands(),
            caseCommands: Self.defaultCaseCommands(),
            indentCommands: Self.defaultIndentCommands(),
            viewCommands: Self.defaultViewCommands(),
            tokenStyleCommands: Self.defaultTokenStyleCommands(),
            multiSelectCommands: Self.defaultMultiSelectCommands(),
            beginEndSelectCommands: Self.defaultBeginEndSelectCommands(),
            commentCommands: Self.defaultCommentCommands(),
            blankOpCommands: Self.defaultBlankOpCommands(),
            lineOpsRemainderCommands: Self.defaultLineOpsRemainderCommands(),
            bookmarkLineOpCommands: Self.defaultBookmarkLineOpCommands()
        )
    }

    /// A registry with the standard commands and the default `//` comment prefix.
    public static let `default` = CommandRegistry()

    /// Builds the `toggle-line-comment` command for `prefix`.
    ///
    /// Shared by ``defaultCommands(lineCommentPrefix:)`` and by
    /// ``updatedLineCommentPrefix(_:)``, so rebuilding the command for a new
    /// document language produces exactly the command construction would have.
    static func toggleLineCommentCommand(prefix: String) -> EditorCommand {
        EditorCommand(
            identifier: "toggle-line-comment",
            title: "Toggle Line Comment",
            execute: { text, selection in
                LineOps.toggleLineComment(text, selection: selection, prefix: prefix)
            },
            parameterizedExecute: { parameter in
                { text, selection in
                    LineOps.toggleLineComment(text, selection: selection, prefix: parameter)
                }
            },
            applicability: { state in
                CommandApplicability.toggleLineCommentChanges(state, prefix: prefix)
            }
        )
    }

    /// The default line-editing commands, in menu order.
    public static func defaultCommands(lineCommentPrefix: String = "//") -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "duplicate-line",
                title: "Duplicate Line",
                execute: LineOps.duplicateLine,
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "delete-line",
                title: "Delete Line",
                execute: LineOps.deleteLine,
                applicability: { !$0.text.isEmpty }
            ),
            EditorCommand(
                identifier: "move-line-up",
                title: "Move Line Up",
                execute: LineOps.moveLineUp,
                applicability: CommandApplicability.moveLineUpChanges
            ),
            EditorCommand(
                identifier: "move-line-down",
                title: "Move Line Down",
                execute: LineOps.moveLineDown,
                applicability: CommandApplicability.moveLineDownChanges
            ),
            CommandRegistry.toggleLineCommentCommand(prefix: lineCommentPrefix),
            EditorCommand(
                identifier: "uppercase",
                title: "Uppercase",
                execute: LineOps.uppercase,
                applicability: CommandApplicability.lineSelectionUppercaseChanges
            ),
            EditorCommand(
                identifier: "lowercase",
                title: "Lowercase",
                execute: LineOps.lowercase,
                applicability: CommandApplicability.lineSelectionLowercaseChanges
            )
        ]
    }

    /// The bookmark navigation commands, in menu order.
    ///
    /// Each command has an identity `execute` action for the legacy
    /// text-and-selection path (which has no bookmark state) and a
    /// ``EditorCommand/documentExecute`` action for ``execute(_:on:)``.
    public static func defaultBookmarkCommands() -> [EditorCommand] {
        bookmarkNavigationCommands() + bookmarkLineOperationCommands()
    }

    private static func bookmarkNavigationCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "bookmark-toggle",
                title: "Toggle Bookmark",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.toggle,
                applicability: { _ in true }
            ),
            EditorCommand(
                identifier: "bookmark-next",
                title: "Next Bookmark",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.next,
                applicability: CommandApplicability.hasBookmarks
            ),
            EditorCommand(
                identifier: "bookmark-prev",
                title: "Previous Bookmark",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.previous,
                applicability: CommandApplicability.hasBookmarks
            ),
            EditorCommand(
                identifier: "bookmark-clear-all",
                title: "Clear All Bookmarks",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.clearAll,
                applicability: CommandApplicability.hasBookmarks
            )
        ]
    }

    private static func bookmarkLineOperationCommands() -> [EditorCommand] {
        [
            EditorCommand(
                identifier: "bookmark-cut-lines",
                title: "Cut Bookmarked Lines",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.cutLines,
                clipboardExecute: BookmarkCommandOps.cutLinesWithClipboard
            ),
            EditorCommand(
                identifier: "bookmark-copy-lines",
                title: "Copy Bookmarked Lines",
                execute: { text, selection in (text, selection) },
                documentExecute: { $0 },
                clipboardExecute: BookmarkCommandOps.copyLinesWithClipboard
            ),
            EditorCommand(
                identifier: "bookmark-paste-replace-lines",
                title: "Paste to (Replace) Bookmarked Lines",
                execute: { text, selection in (text, selection) },
                documentExecute: { $0 },
                clipboardExecute: BookmarkCommandOps.pasteReplacingLines
            ),
            EditorCommand(
                identifier: "bookmark-remove-lines",
                title: "Remove Bookmarked Lines",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.removeLines
            ),
            EditorCommand(
                identifier: "bookmark-inverse",
                title: "Inverse Bookmarks",
                execute: { text, selection in (text, selection) },
                documentExecute: BookmarkCommandOps.inverse
            )
        ]
    }

    /// The Tools commands: hash digests and date/time insertion.
    ///
    /// All of them are document commands. The hash commands digest the
    /// selection when there is one and the whole buffer otherwise, then insert
    /// the digest at the caret. The date/time commands read `now` when they
    /// execute, so a replayed macro inserts a fresh timestamp.
    ///
    /// - Parameter now: Clock read by the date/time commands at execution time.
}
