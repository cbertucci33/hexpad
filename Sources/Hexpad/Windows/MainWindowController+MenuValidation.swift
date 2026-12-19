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
        if menuItem.action == NSSelectorFromString("performCommandWithIdentifier:")
            || menuItem.action == NSSelectorFromString("performCommentCommand:")
            || menuItem.action == NSSelectorFromString("performBookmarkCommandWithIdentifier:")
            || menuItem.action == NSSelectorFromString("performTokenStyleCommandWithIdentifier:")
            || menuItem.action == NSSelectorFromString("performMultiSelectCommandWithIdentifier:") {
            guard let identifier = menuItem.representedObject as? String else { return false }
            return canPerformCommand(identifier: identifier)
        }
        if menuItem.action == NSSelectorFromString("beginEndSelect:") {
            return canPerformBeginEndSelectCommand("begin-end-select")
        }
        if menuItem.action == NSSelectorFromString("beginEndSelectColumn:") {
            return canPerformBeginEndSelectCommand("begin-end-select-column")
        }
        if menuItem.action == NSSelectorFromString("showColumnEditor:") {
            return canShowColumnEditor()
        }
        if menuItem.action == NSSelectorFromString("encodeIn:") {
            guard let encoding = menuItem.representedObject as? String else { return false }
            menuItem.state = (tabStore.selectedDocument?.encoding == encoding) ? .on : .off
            return canEncodeIn(encoding)
        }
        if menuItem.action == NSSelectorFromString("convertToEncoding:") {
            guard let encoding = menuItem.representedObject as? String else { return false }
            menuItem.state = (tabStore.selectedDocument?.saveEncoding == encoding) ? .on : .off
            return canConvertTo(encoding)
        }
        if menuItem.action == NSSelectorFromString("insertHashDigest:")
            || menuItem.action == NSSelectorFromString("insertDateTime:") {
            return canInsertToolOutput()
        }
        if menuItem.action == NSSelectorFromString("goToMatchingBrace:")
            || menuItem.action == NSSelectorFromString("selectAllInBetweenBraces:") {
            return editorContainer != nil && (tabStore.selectedDocument?.textStorage.length ?? 0) > 0
        }
        return nil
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
        if menuItem.action == NSSelectorFromString("toggleFunctionList:") {
            menuItem.state = isFunctionListSidebarVisible ? .on : .off
            return canShowFunctionList()
        }
        if menuItem.action == NSSelectorFromString("toggleFloatingFunctionList:") {
            menuItem.state = isFloatingFunctionListVisible ? .on : .off
            return canShowFunctionList()
        }
        if menuItem.action == NSSelectorFromString("toggleDocumentList:") {
            menuItem.state = isDocumentListVisible ? .on : .off
            return true
        }
        if menuItem.action == NSSelectorFromString("toggleWorkspacePanel:") {
            menuItem.state = isWorkspacePanelVisible() ? .on : .off
            return true
        }
        if menuItem.action == NSSelectorFromString("toggleAlwaysOnTop:") {
            menuItem.state = isAlwaysOnTop ? .on : .off
            return windowForModes != nil
        }
        if menuItem.action == NSSelectorFromString("togglePostIt:") {
            menuItem.state = chromeMode == .postIt ? .on : .off
            return windowForModes != nil
        }
        if menuItem.action == NSSelectorFromString("toggleDistractionFreeMode:") {
            menuItem.state = chromeMode == .distractionFree ? .on : .off
            return windowForModes != nil
        }
        if menuItem.action == NSSelectorFromString("toggleSplitView:") {
            menuItem.state = isSplitViewOpen ? .on : .off
            return view.window != nil && (isSplitViewOpen || primaryPane.tabStore.selectedDocument != nil)
        }
        if menuItem.action == NSSelectorFromString("toggleSynchronizeScrolling:") {
            menuItem.state = synchronizeScrolling ? .on : .off
            return canSynchronizeScrolling()
        }
        if menuItem.action == NSSelectorFromString("toggleZoomSynchronize:") {
            menuItem.state = synchronizeZoom ? .on : .off
            return canSynchronizeScrolling()
        }
        if menuItem.action == NSSelectorFromString("toggleIncrementalSearch:") {
            return tabStore.selectedDocument != nil
        }
        return nil
    }

    func validateDocumentActions(_ menuItem: NSMenuItem) -> Bool? {
        if let result = validateMacroAndSearchActions(menuItem) { return result }
        if let result = validateFoldAndFileActions(menuItem) { return result }
        return nil
    }

    func validateMacroAndSearchActions(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case NSSelectorFromString("nextSearchResult:"),
             NSSelectorFromString("previousSearchResult:"):
            return searchResultsController?.window?.isVisible == true
        case NSSelectorFromString("findAllInCurrentDocument:"):
            return canFindAllInCurrentDocument()
        case NSSelectorFromString("findAllInAllOpenedDocuments:"):
            return canFindAllInAllOpenedDocuments()
        case NSSelectorFromString("toggleMacroRecording:"):
            menuItem.state = isRecordingMacro ? .on : .off
            return true
        case NSSelectorFromString("stopRecordingMacro:"):
            return isRecordingMacro
        case NSSelectorFromString("playLastMacro:"):
            return canPlayLastMacro()
        case NSSelectorFromString("showRunMacroMultipleTimesDialog:"):
            return canRunMacroMultipleTimes()
        case NSSelectorFromString("playSavedMacro:"):
            guard let name = menuItem.representedObject as? String else { return false }
            return canPlaySavedMacro(named: name)
        case NSSelectorFromString("saveRecordingAs:"):
            return canSaveMacroRecording()
        case NSSelectorFromString("deleteMacro:"):
            guard let name = menuItem.representedObject as? String else { return false }
            return canDeleteMacro(named: name)
        case NSSelectorFromString("showRunCommandDialog:"):
            return canRunCommand()
        default:
            return nil
        }
    }

    func validateFoldAndFileActions(_ menuItem: NSMenuItem) -> Bool? {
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
        case NSSelectorFromString("printDocument:"),
             NSSelectorFromString("printDocumentNow:"):
            return canPrintDocument()
        case NSSelectorFromString("revertToHistoryEntry:"):
            return tabStore.selectedDocument?.isReadOnly != true
        default:
            return nil
        }
    }
}
