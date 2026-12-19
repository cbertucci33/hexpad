import AppKit
import HexpadKit
import UniformTypeIdentifiers

extension Notification.Name {
    /// Posted after a user-defined language is saved, renamed, removed, or
    /// imported, so the Language menu can rebuild its UDL entries.
    static let hexpadUDLListDidChange = Notification.Name("HexpadUDLListDidChange")
}

/// Notepad++-style "Define Your Language" dialog.
///
/// The left list shows every UDL the app can see; the tabbed editor on the
/// right edits one definition at a time. Saving goes through
/// ``UserDefineLangStore``, so the dialog never touches the XML file directly.
/// The window is retained by the app delegate and reloads when reopened.
final class UDLDefinitionWindowController: NSWindowController {

    // MARK: - State

    var languages: [UserDefineLang] = []
    /// Name the currently loaded definition had on disk. Nil while editing a
    /// new language; a changed name on Save acts as a rename.
    var editingOriginalName: String?
    /// Fields the dialog does not edit are carried across a save so editing a
    /// language never drops them.
    var preservedEscape: String?
    var preservedFolderRules = UserDefineLang.FolderRules()
    var delimiterPairs: [UserDefineLang.DelimiterPair] = []

    // MARK: - Views

    let listTableView = NSTableView()
    let tabView = NSTabView()

    // General
    let nameField = NSTextField()
    let extensionsField = NSTextField()
    let caseInsensitiveCheckbox = NSButton(
        checkboxWithTitle: "Match keywords case-insensitively", target: nil, action: nil)

    // Comments
    let lineCommentsField = NSTextField()
    let blockStartField = NSTextField()
    let blockEndField = NSTextField()

    // Numbers
    let numberPrefixesField = NSTextField()
    let numberSuffixesField = NSTextField()
    let numberExtrasField = NSTextField()
    let numberRangeField = NSTextField()

    // Operators & delimiters
    let operators1Field = NSTextField()
    let operators2Field = NSTextField()
    let delimiterTableView = NSTableView()

    // Keywords 1...8
    var keywordFields: [NSTextField] = []
    var keywordPrefixCheckboxes: [NSButton] = []

    // MARK: - Lifecycle

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.title = "Define Your Language"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)
        buildUI()
        reload()
        window.center()
    }

    /// Re-reads every language from disk and keeps the selection when it still
    /// exists. Called when the dialog is reopened and after every mutation.
    func reload(selecting name: String? = nil) {
        languages = UserDefineLangStore.loadAll()
        listTableView.reloadData()

        let target = name ?? editingOriginalName
        if let target, let index = languages.firstIndex(where: { $0.name == target }) {
            listTableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            listTableView.scrollRowToVisible(index)
            load(languages[index])
        } else if let first = languages.first {
            listTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            listTableView.scrollRowToVisible(0)
            load(first)
        } else {
            listTableView.deselectAll(nil)
            clearForm()
        }
    }

}
