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
        let textStorage = editor.textView.textStorage
        guard let textStorage else { return }
        // The editor must already be showing this document's buffer. Every
        // caller either binds first or works on the focused pane; a mismatch
        // here would paint offsets from `doc` onto a different (possibly
        // shorter) storage and raise NSRangeException, so refuse instead.
        guard textStorage === doc.textStorage else { return }

        let text = doc.text
        let textLength = (text as NSString).length
        let theme = theme(for: editor)
        editor.apply(theme: theme)
        // Temporary-attribute backgrounds are independent of the text-storage
        // attribute rewrite below, but they must be re-applied when the theme
        // (and therefore the palette) can have changed, on a forced reset, or
        // when this view is showing a different state. The storage observer
        // (`handleTokenStyleEdit`) has already remapped this edit's state by the
        // time typing reaches here, and may have queued its repaint for the next
        // turn; comparing catches that queued work here instead of repeating a
        // whole-buffer temporary-attribute rewrite once per keystroke.
        let tokenStylesNeedApply = forceReset
            || docThemeNames[doc.id] != theme.name
            || editor.textView.tokenStyleState != doc.editorState.tokenStyleState
        if tokenStylesNeedApply {
            editor.textView.applyTokenStyles(doc.editorState.tokenStyleState, theme: theme)
        }

        // Per-document state: alternating split panes (or tabs) each keep their
        // own token store and painted band. A document entering the cache for
        // the first time is the equivalent of the old "document changed" path.
        let cached = syntaxHighlightCache.entry(for: doc)
        let syntaxStore = cached.entry.store
        let docChanged = cached.isNew
        var lastHighlightedRange = cached.entry.lastHighlightedRange
        if docChanged {
            lastHighlightedRange = NSRange(location: 0, length: 0)
        }

        let languageName = doc.language
        let isPlainLanguage = languageName == Language.plain.rawValue
        // The store's own language is part of the staleness check: a cache
        // tokenized for another grammar can hold colours outside the band this
        // pass will paint, even when the external theme tag still matches.
        let languageChanged = syntaxStore.languageName != languageName

        // A cold document, a forced reset, a language change, or an appearance
        // change cannot know which characters still carry old colours, so reset
        // the whole storage once. Switching to an already-themed tab and the
        // per-keystroke path never do this.
        if docChanged || forceReset || languageChanged || docThemeNames[doc.id] != theme.name {
            // Set the store's language first: the pass below tokenizes for it,
            // and the condition above already captured the previous value.
            syntaxStore.reset(languageName: languageName)
            textStorage.beginEditing()
            textStorage.setAttributes([
                .font: editor.bodyFont,
                .foregroundColor: theme.foreground
            ], range: NSRange(location: 0, length: textLength))
            textStorage.endEditing()
            docThemeNames[doc.id] = theme.name
            lastHighlightedRange = NSRange(location: 0, length: 0)
            syntaxHighlightCache.setLastHighlightedRange(lastHighlightedRange, for: doc)
        }

        // Plain Text = no token colors, but keep the editor's monospaced font:
        // an unattributed shared storage would render as Helvetica.
        guard !isPlainLanguage else {
            clearHighlighting(in: textStorage, range: lastHighlightedRange,
                              theme: theme, font: editor.bodyFont, textLength: textLength)
            lastHighlightedRange = NSRange(location: 0, length: 0)
            syntaxHighlightCache.setLastHighlightedRange(lastHighlightedRange, for: doc)
            syntaxStore.reset(languageName: Language.plain.rawValue)
            return
        }

        if let editedRange {
            syntaxStore.update(text: text, languageName: languageName, editedRange: editedRange)
        } else if syntaxStore.textLength != textLength {
            syntaxStore.reset(languageName: languageName)
        }

        let visibleRange = editor.visibleCharacterRange()
        let target = syntaxStore.ensureTokens(for: text, range: visibleRange)

        textStorage.beginEditing()
        // Reset the previous viewport before painting the new one so stale
        // colours cannot survive outside the current band.
        if lastHighlightedRange.length > 0 {
            let previous = clipped(lastHighlightedRange, to: textLength)
            if previous.length > 0 {
                textStorage.setAttributes([
                    .font: editor.bodyFont,
                    .foregroundColor: theme.foreground
                ], range: previous)
            }
        }
        if target.length > 0 {
            let safeTarget = clipped(target, to: textLength)
            textStorage.setAttributes([
                .font: editor.bodyFont,
                .foregroundColor: theme.foreground
            ], range: safeTarget)

            for token in syntaxStore.tokens(in: safeTarget) {
                guard token.type != .whitespace, token.type != .plain else { continue }
                let tokenRange = clipped(token.range, to: textLength)
                guard tokenRange.length > 0 else { continue }
                textStorage.addAttribute(.foregroundColor,
                                         value: SyntaxTokenizer.color(for: token.type, theme: theme),
                                         range: tokenRange)
            }
        }
        textStorage.endEditing()
        lastHighlightedRange = target
        syntaxHighlightCache.setLastHighlightedRange(target, for: doc)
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
    }
}
