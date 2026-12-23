import AppKit
import Foundation
import HexpadKit

// MARK: - NSMenuItemValidation
extension MainWindowController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if let result = validateEditingActions(menuItem) { return result }
        if let result = validateTabActions(menuItem) { return result }
        if let result = validateViewActions(menuItem) { return result }
        if let result = validateDocumentActions(menuItem) { return result }
        return true
    }

    func validateEditingActions(_ menuItem: NSMenuItem) -> Bool? {
        if let result = validateCommandIdentifierActions(menuItem) { return result }
        if let result = validateEncodingActions(menuItem) { return result }
        switch menuItem.action {
        case NSSelectorFromString("insertHashDigest:"), NSSelectorFromString("insertDateTime:"):
            return canInsertToolOutput()
        case NSSelectorFromString("goToMatchingBrace:"), NSSelectorFromString("selectAllInBetweenBraces:"):
            return editorContainer != nil && (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
        case NSSelectorFromString("setSpellCheckMode:"):
            menuItem.state = ((menuItem.representedObject as? String) == preferences.spellCheckMode) ? .on : .off
            return true
        default:
            return nil
        }
    }

    private func validateCommandIdentifierActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("performCommandWithIdentifier:"),
             NSSelectorFromString("performCommentCommand:"),
             NSSelectorFromString("performBookmarkCommandWithIdentifier:"),
             NSSelectorFromString("performTokenStyleCommandWithIdentifier:"),
             NSSelectorFromString("performMultiSelectCommandWithIdentifier:"):
            guard let identifier = menuItem.representedObject as? String else { return false }
            return canPerformCommand(identifier: identifier)
        case NSSelectorFromString("beginEndSelect:"):
            return canPerformBeginEndSelectCommand("begin-end-select")
        case NSSelectorFromString("beginEndSelectColumn:"):
            return canPerformBeginEndSelectCommand("begin-end-select-column")
        case NSSelectorFromString("showColumnEditor:"):
            return canShowColumnEditor()
        default:
            return nil
        }
    }

    private func validateEncodingActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("encodeIn:"):
            guard let encoding = menuItem.representedObject as? String else { return false }
            menuItem.state = (tabStore.selectedDocument?.encoding == encoding) ? .on : .off
            return canEncodeIn(encoding)
        case NSSelectorFromString("convertToEncoding:"):
            guard let encoding = menuItem.representedObject as? String else { return false }
            menuItem.state = (tabStore.selectedDocument?.saveEncoding == encoding) ? .on : .off
            return canConvertTo(encoding)
        default:
            return nil
        }
    }

    func validateTabActions(_ menuItem: NSMenuItem) -> Bool? {
        if menuItem.action == NSSelectorFromString("selectNextTab:")
            || menuItem.action == NSSelectorFromString("selectPreviousTab:") {
            return tabStore.count > 1
        }
        if menuItem.action == NSSelectorFromString("selectTabByNumber:") {
            return menuItem.tag >= 1 && menuItem.tag <= tabStore.count
        }
        if menuItem.action == NSSelectorFromString("selectNthTabFromMenu:") {
            return menuItem.tag >= 1 && menuItem.tag <= tabStore.count
        }
        if menuItem.action == NSSelectorFromString("selectFirstTab:")
            || menuItem.action == NSSelectorFromString("selectLastTab:") {
            return tabStore.count > 1
        }
        if menuItem.action == NSSelectorFromString("moveTabToStart:")
            || menuItem.action == NSSelectorFromString("moveTabToEnd:") {
            return tabStore.count > 1 && !preferences.lockTabBar
        }
        if menuItem.action == NSSelectorFromString("sortDocumentsBy:") {
            return tabStore.count > 1
        }
        if menuItem.action == NSSelectorFromString("applyTabColor:") {
            guard menuItem.tag >= 1, menuItem.tag <= TabColorPalette.colorCount else { return false }
            menuItem.state = tabStore.selectedDocument?.tabColorIndex == menuItem.tag ? .on : .off
            return canApplyTabColor()
        }
        if menuItem.action == NSSelectorFromString("removeTabColor:") {
            return canRemoveTabColor()
        }
        return nil
    }

    func validateViewActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("toggleFunctionList:"):
            menuItem.state = isFunctionListSidebarVisible ? .on : .off
            return canShowFunctionList()
        case NSSelectorFromString("toggleFloatingFunctionList:"):
            menuItem.state = isFloatingFunctionListVisible ? .on : .off
            return canShowFunctionList()
        case NSSelectorFromString("toggleDocumentList:"):
            menuItem.state = isDocumentListVisible ? .on : .off
            return true
        case NSSelectorFromString("toggleMarkdownPreview:"):
            menuItem.state = isMarkdownPreviewVisible ? .on : .off
            return canPreviewMarkdown()
        case NSSelectorFromString("toggleWorkspacePanel:"):
            menuItem.state = isWorkspacePanelVisible() ? .on : .off
            return true
        case NSSelectorFromString("toggleAlwaysOnTop:"):
            menuItem.state = isAlwaysOnTop ? .on : .off
            return windowForModes != nil
        case NSSelectorFromString("togglePostIt:"):
            menuItem.state = chromeMode == .postIt ? .on : .off
            return windowForModes != nil
        case NSSelectorFromString("toggleDistractionFreeMode:"):
            menuItem.state = chromeMode == .distractionFree ? .on : .off
            return windowForModes != nil
        default:
            return validateSplitAndSearchViewActions(menuItem)
        }
    }

    private func validateSplitAndSearchViewActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("toggleSplitView:"):
            menuItem.state = isSplitViewOpen ? .on : .off
            return view.window != nil && (isSplitViewOpen || primaryPane.tabStore.selectedDocument != nil)
        case NSSelectorFromString("toggleSynchronizeScrolling:"):
            menuItem.state = synchronizeScrolling ? .on : .off
            return canSynchronizeScrolling()
        case NSSelectorFromString("toggleZoomSynchronize:"):
            menuItem.state = synchronizeZoom ? .on : .off
            return canSynchronizeScrolling()
        case NSSelectorFromString("toggleIncrementalSearch:"):
            return tabStore.selectedDocument != nil
        default:
            return nil
        }
    }

    func validateDocumentActions(_ menuItem: NSMenuItem) -> Bool? {
        if menuItem.action == NSSelectorFromString("showLineFilter:") {
            return canShowLineFilter()
        }
        if menuItem.action == NSSelectorFromString("toggleJSONTree:") {
            menuItem.state = isJSONTreeVisible ? .on : .off
            return canShowJSONTree()
        }
        if menuItem.action == NSSelectorFromString("toggleCSVTable:") {
            menuItem.state = isCSVTableVisible ? .on : .off
            return canShowCSVTable()
        }
        if menuItem.action == NSSelectorFromString("showSnippetManager:") {
            return canShowSnippetManager()
        }
        if menuItem.action == NSSelectorFromString("compareWithFile:") {
            return canCompareDocument()
        }
        if menuItem.action == NSSelectorFromString("showRegexTester:") {
            return canShowRegexTester()
        }
        if let result = validateMacroAndSearchActions(menuItem) { return result }
        if let result = validateFoldAndFileActions(menuItem) { return result }
        return nil
    }

    func validateMacroAndSearchActions(_ menuItem: NSMenuItem) -> Bool? {
        if let result = validateSearchActions(menuItem) { return result }
        return validateMacroActions(menuItem)
    }

    private func validateSearchActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("nextSearchResult:"), NSSelectorFromString("previousSearchResult:"):
            return searchResultsController?.window?.isVisible == true
        case NSSelectorFromString("findAllInCurrentDocument:"):
            return canFindAllInCurrentDocument()
        case NSSelectorFromString("findAllInAllOpenedDocuments:"):
            return canFindAllInAllOpenedDocuments()
        default:
            return nil
        }
    }

    private func validateMacroActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("toggleMacroRecording:"):
            menuItem.state = isRecordingMacro ? .on : .off
            return true
        case NSSelectorFromString("stopRecordingMacro:"):
            return isRecordingMacro
        case NSSelectorFromString("playLastMacro:"):
            return canPlayLastMacro()
        case NSSelectorFromString("showRunMacroMultipleTimesDialog:"):
            return canRunMacroMultipleTimes()
        case NSSelectorFromString("saveRecordingAs:"):
            return canSaveMacroRecording()
        case NSSelectorFromString("showRunCommandDialog:"):
            return canRunCommand()
        default:
            return validateNamedMacroActions(menuItem)
        }
    }

    private func validateNamedMacroActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("playSavedMacro:"):
            guard let name = menuItem.representedObject as? String else { return false }
            return canPlaySavedMacro(named: name)
        case NSSelectorFromString("deleteMacro:"):
            guard let name = menuItem.representedObject as? String else { return false }
            return canDeleteMacro(named: name)
        default:
            return nil
        }
    }

    func validateFoldAndFileActions(_ menuItem: NSMenuItem) -> Bool? {
        if let result = validateFoldActions(menuItem) { return result }
        return validateFileAndDocumentActions(menuItem)
    }

    private func validateFoldActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("foldAll:"):
            return canFoldAll()
        case NSSelectorFromString("unfoldAll:"):
            return canUnfoldAll()
        case NSSelectorFromString("foldCurrentLevel:"):
            return canFoldCurrentLevel()
        case NSSelectorFromString("unfoldCurrentLevel:"):
            return canUnfoldCurrentLevel()
        case NSSelectorFromString("foldLevel:"):
            return canFoldLevel(menuItem.tag)
        case NSSelectorFromString("unfoldLevel:"):
            return canUnfoldLevel(menuItem.tag)
        case NSSelectorFromString("hideLines:"):
            return canHideLines()
        case NSSelectorFromString("unhideLines:"):
            return canUnhideLines()
        default:
            return nil
        }
    }

    private func validateFileAndDocumentActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("toggleFileMonitoring:"):
            menuItem.state = (tabStore.selectedDocument.map(isFileMonitoring) ?? false) ? .on : .off
            return tabStore.selectedDocument?.filePath != nil
        case NSSelectorFromString("showSummary:"):
            return tabStore.selectedDocument != nil
        case NSSelectorFromString("moveToOtherView:"):
            return canMoveToOtherView()
        case NSSelectorFromString("showDocumentSwitcher:"):
            return canShowDocumentSwitcher()
        case NSSelectorFromString("reloadActiveDocument:"):
            return tabStore.selectedDocument?.filePath != nil
        case NSSelectorFromString("printDocument:"), NSSelectorFromString("printDocumentNow:"):
            return canPrintDocument()
        case NSSelectorFromString("revertToHistoryEntry:"):
            return tabStore.selectedDocument?.isReadOnly != true
        default:
            return nil
        }
    }
}
