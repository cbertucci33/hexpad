import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func applySyntaxHighlighting(
        to editor: EditorContainer,
        for doc: DocumentModel,
        editedRange: NSRange? = nil,
        forceReset: Bool = false
    ) {
        guard let textStorage = editor.textView.textStorage, textStorage === doc.textStorage else { return }

        let theme = theme(for: editor)
        editor.apply(theme: theme)
        applyTokenStylesIfNeeded(for: doc, editor: editor, theme: theme, forceReset: forceReset)

        let cached = syntaxHighlightCache.entry(for: doc)
        let context = HighlightContext(textStorage: textStorage,
                                       doc: doc,
                                       editor: editor,
                                       syntaxStore: cached.entry.store,
                                       theme: theme,
                                       textLength: (doc.text as NSString).length)
        let lastHighlightedRange = cached.isNew ? NSRange(location: 0, length: 0) : cached.entry.lastHighlightedRange
        let didReset = resetHighlightingStorageIfNeeded(context,
                                                        forceReset: forceReset,
                                                        docChanged: cached.isNew)
        let currentRange = didReset ? NSRange(location: 0, length: 0) : lastHighlightedRange

        guard doc.language != Language.plain.rawValue else {
            applyPlainLanguageHighlighting(context, lastHighlightedRange: currentRange)
            return
        }

        updateSyntaxStore(context.syntaxStore,
                          text: doc.text,
                          languageName: doc.language,
                          editedRange: editedRange,
                          textLength: context.textLength)
        let target = context.syntaxStore.ensureTokens(for: doc.text, range: editor.visibleCharacterRange())
        paintSyntaxTokens(context, previousRange: currentRange, target: target)
    }

    private struct HighlightContext {
        let textStorage: NSTextStorage
        let doc: DocumentModel
        let editor: EditorContainer
        let syntaxStore: TokenStore
        let theme: Theme
        let textLength: Int
    }

    private func applyTokenStylesIfNeeded(for doc: DocumentModel,
                                          editor: EditorContainer,
                                          theme: Theme,
                                          forceReset: Bool) {
        // Temporary-attribute backgrounds are independent of the text-storage
        // attribute rewrite below, but they must be re-applied when the theme
        // (and therefore the palette) can have changed, on a forced reset, or
        // when this view is showing a different state.
        let tokenStylesNeedApply = forceReset
            || docThemeNames[doc.id] != theme.name
            || editor.textView.tokenStyleState != doc.editorState.tokenStyleState
        guard tokenStylesNeedApply else { return }
        editor.textView.applyTokenStyles(doc.editorState.tokenStyleState, theme: theme)
    }

    private func resetHighlightingStorageIfNeeded(_ context: HighlightContext,
                                                  forceReset: Bool,
                                                  docChanged: Bool) -> Bool {
        let languageChanged = context.syntaxStore.languageName != context.doc.language
        let themeChanged = docThemeNames[context.doc.id] != context.theme.name
        guard docChanged || forceReset || languageChanged || themeChanged else { return false }
        context.syntaxStore.reset(languageName: context.doc.language)
        context.textStorage.beginEditing()
        context.textStorage.setAttributes([.font: context.editor.bodyFont, .foregroundColor: context.theme.foreground],
                                          range: NSRange(location: 0, length: context.textLength))
        context.textStorage.endEditing()
        docThemeNames[context.doc.id] = context.theme.name
        syntaxHighlightCache.setLastHighlightedRange(NSRange(location: 0, length: 0), for: context.doc)
        return true
    }

    private func applyPlainLanguageHighlighting(_ context: HighlightContext,
                                                lastHighlightedRange: NSRange) {
        // Plain Text = no token colors, but keep the editor's monospaced font.
        clearHighlighting(in: context.textStorage,
                          range: lastHighlightedRange,
                          theme: context.theme,
                          font: context.editor.bodyFont,
                          textLength: context.textLength)
        syntaxHighlightCache.setLastHighlightedRange(NSRange(location: 0, length: 0), for: context.doc)
        context.syntaxStore.reset(languageName: Language.plain.rawValue)
    }

    private func updateSyntaxStore(_ syntaxStore: TokenStore,
                                   text: String,
                                   languageName: String,
                                   editedRange: NSRange?,
                                   textLength: Int) {
        if let editedRange {
            syntaxStore.update(text: text, languageName: languageName, editedRange: editedRange)
        } else if syntaxStore.textLength != textLength {
            syntaxStore.reset(languageName: languageName)
        }
    }

    private func paintSyntaxTokens(_ context: HighlightContext,
                                   previousRange: NSRange,
                                   target: NSRange) {
        context.textStorage.beginEditing()
        resetPreviousHighlightRange(previousRange, context: context)
        paintTargetHighlightRange(target, context: context)
        context.textStorage.endEditing()
        syntaxHighlightCache.setLastHighlightedRange(target, for: context.doc)
    }

    private func resetPreviousHighlightRange(_ range: NSRange, context: HighlightContext) {
        guard range.length > 0 else { return }
        let previous = clipped(range, to: context.textLength)
        guard previous.length > 0 else { return }
        context.textStorage.setAttributes([.font: context.editor.bodyFont,
                                           .foregroundColor: context.theme.foreground],
                                          range: previous)
    }

    private func paintTargetHighlightRange(_ target: NSRange, context: HighlightContext) {
        guard target.length > 0 else { return }
        let safeTarget = clipped(target, to: context.textLength)
        context.textStorage.setAttributes([.font: context.editor.bodyFont,
                                           .foregroundColor: context.theme.foreground],
                                          range: safeTarget)
        for token in context.syntaxStore.tokens(in: safeTarget) {
            guard token.type != .whitespace, token.type != .plain else { continue }
            let tokenRange = clipped(token.range, to: context.textLength)
            guard tokenRange.length > 0 else { continue }
            context.textStorage.addAttribute(.foregroundColor,
                                             value: SyntaxTokenizer.color(for: token.type, theme: context.theme),
                                             range: tokenRange)
        }
    }
    func pane(for group: TabGroup) -> TabGroupPane? {
        group == .primary ? primaryPane : secondaryPane
    }
    func handleViewportChange(in group: TabGroup) {
        refreshVisibleHighlighting(in: group)
        synchronizeScroll(from: group)
    }
    func synchronizeScroll(from group: TabGroup) {
        guard isSplitViewOpen,
              synchronizeScrolling,
              !isPropagatingScroll,
              let source = pane(for: group),
              let target = pane(for: group == .primary ? .secondary : .primary),
              source.tabStore.selectedDocument != nil,
              target.tabStore.selectedDocument != nil,
              let fraction = verticalScrollFraction(in: source.editor) else { return }

        let clip = target.editor.scrollView.contentView
        let documentHeight = target.editor.scrollView.documentView?.bounds.height ?? 0
        let maxY = max(0, documentHeight - clip.bounds.height)
        let targetY = fraction * maxY

        isPropagatingScroll = true
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: targetY))
        target.editor.scrollView.reflectScrolledClipView(clip)
        // The follower's viewport notification is coalesced on the next main
        // queue turn; clearing after that turn keeps it from echoing back.
        DispatchQueue.main.async { [weak self] in
            self?.isPropagatingScroll = false
        }
    }
    func verticalScrollFraction(in editor: EditorContainer) -> CGFloat? {
        let clip = editor.scrollView.contentView
        let documentHeight = editor.scrollView.documentView?.bounds.height ?? 0
        let maxY = documentHeight - clip.bounds.height
        guard maxY > 0.5 else { return nil }
        return min(max(clip.bounds.origin.y / maxY, 0), 1)
    }
    func refreshVisibleHighlighting(in group: TabGroup) {
        guard let pane = pane(for: group),
              let doc = pane.tabStore.selectedDocument else { return }
        let editor = pane.editor
        // The pane must already show this document's buffer; a focus/selection
        // ordering hole must never paint this document's offsets onto another
        // storage (applySyntaxHighlighting refuses that too).
        guard editor.textView.textStorage === doc.textStorage else { return }

        let textLength = doc.textStorage.length
        let visible = clipped(editor.visibleCharacterRange(), to: textLength)
        if let cached = syntaxHighlightCache.existingEntry(for: doc),
           cached.lastHighlightedRange.length > 0,
           visible.location >= cached.lastHighlightedRange.location,
           NSMaxRange(visible) <= NSMaxRange(cached.lastHighlightedRange) {
            return
        }
        applySyntaxHighlighting(to: editor, for: doc)
    }
    func theme(for editor: EditorContainer) -> Theme {
        ThemeStore.resolvedTheme(preference: preferences.theme,
                                 appearance: editor.effectiveAppearance)
    }
    func handleAppearanceChange() {
        for pane in panesFocusedLast {
            guard let doc = pane.tabStore.selectedDocument else { continue }
            rehighlightAll(in: pane.editor, document: doc)
        }
    }
    func rehighlightAll(in editor: EditorContainer, document: DocumentModel) {
        docThemeNames.removeAll()
        applySyntaxHighlighting(to: editor, for: document, forceReset: true)
    }
    func clearHighlighting(
        in textStorage: NSTextStorage,
        range: NSRange,
        theme: Theme,
        font: NSFont,
        textLength: Int
    ) {
        let safe = clipped(range, to: textLength)
        guard safe.length > 0 else { return }
        textStorage.beginEditing()
        textStorage.setAttributes([.font: font, .foregroundColor: theme.foreground], range: safe)
        textStorage.endEditing()
    }
    func clipped(_ range: NSRange, to length: Int) -> NSRange {
        let location = min(max(0, range.location), length)
        let available = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), available))
    }
    func updateStatusBar() {
        guard let status = statusBar, let editor = editorContainer else { return }
        let doc = tabStore.selectedDocument
        status.update(with: doc, textView: editor.textView)
        status.diagnosticsCount = documentDiagnostics.count
    }
}
