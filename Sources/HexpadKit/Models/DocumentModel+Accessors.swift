import AppKit

extension DocumentModel {

    /// Convenience view of the shared buffer. Assigning routes through
    /// `textStorage` and registers undo like any other edit.
    public var text: String {
        get { textStorage.string }
        set { replaceAllText(with: newValue) }
    }

    /// Flips the explicit read-only flag and publishes the change so menus can
    /// refresh their checkmarks. The editor veto reads `isReadOnly`, so no
    /// rebind is needed here.
    public func setReadOnly(_ readOnly: Bool) {
        isReadOnly = readOnly
        NotificationCenter.default.post(name: Self.readOnlyDidChangeNotification, object: self)
    }

    public var caretRange: NSRange {
        get { editorState.caretRange }
        set { editorState.caretRange = newValue }
    }

    public var scrollOffset: CGPoint {
        get { editorState.scrollOffset }
        set { editorState.scrollOffset = newValue }
    }

    public var wordWrapEnabled: Bool {
        get { editorState.wordWrapEnabled }
        set { editorState.wordWrapEnabled = newValue }
    }

    public var zoomScale: CGFloat {
        get { editorState.zoomScale }
        set { editorState.zoomScale = newValue }
    }
}
