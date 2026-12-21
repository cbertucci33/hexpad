import Foundation

/// The state a document-aware command can read and mutate.
///
/// This is the text-plus-selection pair every command already receives, plus
/// the document's ``BookmarkState``. Commands that do not care about bookmarks
/// leave it untouched, so the same value can be threaded through line edits and
/// bookmark navigation alike.
public struct DocumentState: Equatable {

    /// The document text.
    public var text: String

    /// The UTF-16 selection in `text`.
    public var selection: NSRange

    /// The document's bookmarks.
    public var bookmarkState: BookmarkState

    /// The document's five token styles.
    public var tokenStyleState: TokenStyleState

    public init(text: String,
                selection: NSRange,
                bookmarkState: BookmarkState = BookmarkState(),
                tokenStyleState: TokenStyleState = TokenStyleState()) {
        self.text = text
        self.selection = selection
        self.bookmarkState = bookmarkState
        self.tokenStyleState = tokenStyleState
    }
}

/// Live-editor hooks for commands whose effect is not document text.
///
/// Almost every command is a pure transformation of ``DocumentState``. Folding
/// and soft-wrap toggling are the exceptions: their result lives in the editor
/// view and the document's fold projection, neither of which belongs in the
/// Kit. `EditorCommandContext` is the smallest bridge that lets those commands
/// stay registry commands (so they record and can take keybinding overrides)
/// without moving any `NSTextView`/`NSView` code into the Kit.
///
/// Every hook is optional and returns whether it changed something. A context
/// with no hooks — a headless test, or a pure macro replay — makes view
/// commands no-ops. The app installs hooks that call its live `EditorContainer`.
public struct EditorCommandContext {

    /// Collapse every foldable range. Returns `true` when folds changed.
    public var foldAll: (() -> Bool)?

    /// Expand every collapsed range. Returns `true` when folds changed.
    public var unfoldAll: (() -> Bool)?

    /// Collapse the innermost fold containing the caret line. Returns `true`
    /// when a fold changed.
    public var foldCurrentLevel: (() -> Bool)?

    /// Expand the innermost fold containing the caret line. Returns `true`
    /// when a fold changed.
    public var unfoldCurrentLevel: (() -> Bool)?

    /// Collapse every fold at the given 1-based nesting depth. Returns `true`
    /// when folds changed.
    public var foldLevel: ((Int) -> Bool)?

    /// Expand every fold at the given 1-based nesting depth. Returns `true`
    /// when folds changed.
    public var unfoldLevel: ((Int) -> Bool)?

    /// Toggle soft wrapping. Returns `true` when the wrap mode changed.
    public var toggleWordWrap: (() -> Bool)?

    /// Runs a Search > Multi-select command against the live editor.
    ///
    /// The caret set and the find query are both app-owned, so these commands
    /// cannot be pure `DocumentState` transforms. Like folding and wrapping,
    /// they stay registry commands through this hook; the app resolves the
    /// current query and options when the hook runs. Returns whether the caret
    /// set changed.
    public var multiSelect: ((MultiSelectOperation) -> Bool)?

    /// Runs a Search > Begin/End Select toggle against the live editor.
    ///
    /// The anchor is per-editor UI state, just like the caret set, so this pair
    /// also stays a registry command through a view hook. Returns whether the
    /// press changed the editor: anchoring and completing both report `true`,
    /// while a completing press with no pending anchor is a no-op.
    public var beginEndSelect: ((BeginEndSelectOperation) -> Bool)?

    public init(foldAll: (() -> Bool)? = nil,
                unfoldAll: (() -> Bool)? = nil,
                toggleWordWrap: (() -> Bool)? = nil,
                foldCurrentLevel: (() -> Bool)? = nil,
                unfoldCurrentLevel: (() -> Bool)? = nil,
                foldLevel: ((Int) -> Bool)? = nil,
                unfoldLevel: ((Int) -> Bool)? = nil,
                multiSelect: ((MultiSelectOperation) -> Bool)? = nil,
                beginEndSelect: ((BeginEndSelectOperation) -> Bool)? = nil) {
        self.foldAll = foldAll
        self.unfoldAll = unfoldAll
        self.toggleWordWrap = toggleWordWrap
        self.foldCurrentLevel = foldCurrentLevel
        self.unfoldCurrentLevel = unfoldCurrentLevel
        self.foldLevel = foldLevel
        self.unfoldLevel = unfoldLevel
        self.multiSelect = multiSelect
        self.beginEndSelect = beginEndSelect
    }

    /// Whether this context provides any view hook at all.
    public var isEmpty: Bool {
        foldAll == nil && unfoldAll == nil && toggleWordWrap == nil
            && foldCurrentLevel == nil && unfoldCurrentLevel == nil
            && foldLevel == nil && unfoldLevel == nil && multiSelect == nil
            && beginEndSelect == nil
    }
}

/// The two Search > Begin/End Select toggle commands.
///
/// Both share the same anchor/complete cycle; only the representation of the
/// completed selection differs. Keeping them as separate enum cases lets the
/// view hook receive the pinned semantics without a free-form string.
public enum BeginEndSelectOperation: Equatable {

    /// Begin/End Select: completion is a normal contiguous range selection.
    case standard

    /// Begin/End Select in Column Mode: completion is a column selection.
    case column
}

/// The four Search > Multi-select semantics, with the three match-mode
/// variants of "Multi-select Next" encoded as separate cases so each can carry
/// its own pinned ``SearchOptions`` mapping.
public enum MultiSelectOperation: Equatable {

    /// Every match of the current query becomes a caret.
    case selectAllOccurrences

    /// Add the next match with case ignored (case-insensitive, no whole word).
    case nextIgnoreCase

    /// Add the next match with case significant.
    case nextMatchCase

    /// Add the next match as a whole word (case-insensitive + whole word).
    case nextWholeWord

    /// Drop the current caret, exclude its occurrence, add the following match.
    case skipCurrentAndGoToNext

    /// Remove the most recently added caret.
    case undoLatest
}

/// A single editor command.
///
/// Commands are pure transformations: they receive the current document text
/// and UTF-16 selection, and return the mutated text plus the selection to
/// restore. Callers apply the result as one text replacement so the whole
/// command is a single undoable edit.
///
/// Commands that need state beyond text and selection (the bookmark commands)
/// also provide a ``documentExecute`` action. Clipboard-bearing bookmark
/// commands additionally provide a ``clipboardExecute`` action because the
/// pasteboard is not part of ``DocumentState``. Text-only commands keep working
/// through their original ``execute`` action. View-only commands (folding and
/// word wrap) provide a ``viewExecute`` action instead and are run by the app's
/// live ``EditorCommandContext``.
public struct EditorCommand {

    /// Transforms a document and selection into a new document and selection.
    public typealias Action = (_ text: String, _ selection: NSRange) -> (text: String, selection: NSRange)

    /// Transforms a full ``DocumentState``, including bookmarks.
    public typealias DocumentAction = (_ state: DocumentState) -> DocumentState

    /// Transforms a document together with the clipboard snapshot.
    ///
    /// The return value carries the new state and an optional pasteboard
    /// payload to write. Clipboard commands need this because their effect is
    /// split between the buffer and the pasteboard, which is not part of
    /// ``DocumentState``.
    public typealias ClipboardAction = (_ state: DocumentState, _ clipboard: String?)
        -> (state: DocumentState, clipboard: String?)

    /// Builds an ``Action`` for a command-specific parameter.
    ///
    /// Commands that accept a parameter (for example the comment prefix of
    /// `toggle-line-comment`) use this to support macro replay, where every
    /// recorded step carries the parameter it was recorded with.
    public typealias ParameterizedAction = (_ parameter: String) -> Action

    /// Runs a view-only command through the ``EditorCommandContext`` hooks.
    ///
    /// Returns whether the live editor changed. A command whose context has no
    /// matching hook is a no-op.
    public typealias ViewAction = (_ context: EditorCommandContext) -> Bool

    /// Cheap applicability check: whether the command would change the state.
    ///
    /// Menu validation uses this instead of executing the whole transformation
    /// over the document, which is what made validation proportional to the
    /// buffer size for every menu item. `nil` means no cheap check is
    /// registered and callers fall back to running the command.
    public typealias Applicability = (_ state: DocumentState) -> Bool

    /// Stable, machine-readable identifier (for example `"duplicate-line"`).
    public let identifier: String

    /// Human-readable title suitable for a menu item.
    public let title: String

    /// The pure transformation performed by the command.
    ///
    /// Commands that need bookmark state provide a ``documentExecute`` action
    /// instead; this action is their text-only fallback. For the bookmark
    /// commands it is an identity transformation, because the old execution
    /// path carries no bookmark state to change.
    public let execute: Action

    /// Builds the transformation for a parameter, or `nil` when the command
    /// does not accept one. Callers that pass a parameter use this instead of
    /// ``execute``; commands without parameter support ignore it.
    public let parameterizedExecute: ParameterizedAction?

    /// The state-aware transformation, or `nil` for text-only commands.
    ///
    /// ``CommandRegistry/execute(_:on:)`` uses this when present and otherwise
    /// derives a ``DocumentState`` result from ``execute``, preserving the
    /// caller's bookmarks.
    public let documentExecute: DocumentAction?

    /// The live-editor action for view-only commands, or `nil` for commands
    /// whose effect is fully described by text, selection and bookmarks.
    ///
    /// These commands still provide an identity ``execute`` so the pure
    /// text-and-selection path keeps working; their real effect runs through
    /// ``CommandRegistry/executeView(_:context:)`` when the app supplies an
    /// ``EditorCommandContext``.
    public let viewExecute: ViewAction?

    /// The clipboard-aware action, or `nil` for commands that never read or
    /// write the pasteboard.
    ///
    /// Cut/Copy/Paste bookmarked lines use this because the pasteboard is not
    /// part of ``DocumentState``. The app supplies the current payload and
    /// writes the returned one; headless callers can pass `nil`.
    public let clipboardExecute: ClipboardAction?

    /// Cheap applicability check, or `nil` to fall back to execution.
    public let applicability: Applicability?

    public init(identifier: String,
                title: String,
                execute: @escaping Action,
                applicability: Applicability? = nil) {
        self.identifier = identifier
        self.title = title
        self.execute = execute
        self.parameterizedExecute = nil
        self.documentExecute = nil
        self.viewExecute = nil
        self.clipboardExecute = nil
        self.applicability = applicability
    }

    /// Creates a command that also supports a recorded parameter.
    public init(identifier: String,
                title: String,
                execute: @escaping Action,
                parameterizedExecute: @escaping ParameterizedAction,
                applicability: Applicability? = nil) {
        self.identifier = identifier
        self.title = title
        self.execute = execute
        self.parameterizedExecute = parameterizedExecute
        self.documentExecute = nil
        self.viewExecute = nil
        self.clipboardExecute = nil
        self.applicability = applicability
    }

    /// Creates a command that reads and writes the full document state.
    ///
    /// `execute` remains the text-only entry point, so callers on the legacy
    /// path never have to know about bookmarks.
    public init(identifier: String,
                title: String,
                execute: @escaping Action,
                documentExecute: @escaping DocumentAction,
                clipboardExecute: ClipboardAction? = nil,
                applicability: Applicability? = nil) {
        self.identifier = identifier
        self.title = title
        self.execute = execute
        self.parameterizedExecute = nil
        self.documentExecute = documentExecute
        self.viewExecute = nil
        self.clipboardExecute = clipboardExecute
        self.applicability = applicability
    }

    /// Creates a view-only command that runs through ``EditorCommandContext``.
    ///
    /// The text action is the identity: folding and wrapping never touch the
    /// document text, so replay sees no text change and reports the step as
    /// skipped. Recording and keybinding overrides still work normally.
    public init(identifier: String,
                title: String,
                viewExecute: @escaping ViewAction) {
        self.identifier = identifier
        self.title = title
        self.execute = { text, selection in (text, selection) }
        self.parameterizedExecute = nil
        self.documentExecute = nil
        self.viewExecute = viewExecute
        self.clipboardExecute = nil
        self.applicability = nil
    }
}

/// An ordered collection of editor commands with identifier lookup.
///
/// The default registry contains the line-editing commands from `LineOps` in
/// ``commands``, the bookmark commands in ``bookmarkCommands``, the
/// Tools/Line Ops commands in ``toolCommands`` and ``lineOpCommands``, the
/// Edit > Convert Case to commands in ``caseCommands``, the Edit > Indent
/// commands in ``indentCommands``, and the view-only fold/wrap commands in
/// ``viewCommands``. All groups share identifier lookup
/// and the ``execute(_:on:)`` state-aware path. Menu and keybinding wiring is
/// intentionally left to a later layer: this type only describes and runs the
/// commands.
