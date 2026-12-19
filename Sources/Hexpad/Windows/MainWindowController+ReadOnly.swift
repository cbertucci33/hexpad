import AppKit
import Foundation
import HexpadKit

extension MainWindowController {
    func toggleDocumentMap() {
        let visible = !preferences.minimapVisible
        try? PreferencesStore.update { $0.minimapVisible = visible }
    }
    func toggleShowWhitespace() {
        let visible = !preferences.showWhitespace
        try? PreferencesStore.update { $0.showWhitespace = visible }
    }
    func toggleShowEOL() {
        let visible = !preferences.showEOL
        try? PreferencesStore.update { $0.showEOL = visible }
    }
    func toggleShowAllCharacters() {
        let enable = !(preferences.showWhitespace && preferences.showEOL)
        try? PreferencesStore.update {
            $0.showWhitespace = enable
            $0.showEOL = enable
        }
    }
    func toggleShowIndentGuide() {
        let visible = !preferences.showIndentGuide
        try? PreferencesStore.update { $0.showIndentGuide = visible }
    }
    func applyZoomAdjustment(_ adjust: (EditorContainer) -> Void) {
        guard let focused = editorContainer else {
            if synchronizeZoom {
                for pane in allPanes { adjust(pane.editor) }
            }
            return
        }
        adjust(focused)
        guard synchronizeZoom else { return }

        let scale = focused.zoomScale
        for pane in allPanes where pane.editor !== focused {
            pane.editor.setZoomScale(scale)
        }
    }
    func zoomIn() {
        applyZoomAdjustment { $0.adjustZoom(byPoints: 1) }
    }
    func zoomOut() {
        applyZoomAdjustment { $0.adjustZoom(byPoints: -1) }
    }
    func resetZoom() {
        applyZoomAdjustment { $0.resetZoom() }
    }
}
