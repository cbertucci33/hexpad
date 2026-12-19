import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

/// Guards the editor's most destructive rendering failure: a minimap repaint
/// that reaches outside the minimap's own frame erases the gutter and the text
/// view, leaving a correct buffer with no visible glyphs.
final class MinimapDrawingTests: XCTestCase {

    /// AppKit forwards a full-window invalidation to every subview without
    /// intersecting it with that subview's frame, so `draw(_:)` can be handed a
    /// dirty rect that starts left of the view and covers the whole container.
    /// The minimap paints its dirty band opaquely, so it must never paint
    /// outside its own bounds.
    private func makeBitmapRep(width: Int, height: Int) throws -> NSBitmapImageRep {
        try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil,
                                       pixelsWide: width,
                                       pixelsHigh: height,
                                       bitsPerSample: 8,
                                       samplesPerPixel: 4,
                                       hasAlpha: true,
                                       isPlanar: false,
                                       colorSpaceName: .deviceRGB,
                                       bytesPerRow: width * 4,
                                       bitsPerPixel: 32))
    }

    private func countNonSentinelPixels(in rep: NSBitmapImageRep, leftEdge: Int, height: Int) -> Int {
        var paintedOutside = 0
        for yPosition in stride(from: 2, to: height, by: 7) {
            for xPosition in stride(from: 2, to: leftEdge, by: 7) {
                guard let color = rep.colorAt(x: xPosition, y: yPosition)?.usingColorSpace(.deviceRGB) else {
                    paintedOutside += 1
                    continue
                }
                let isSentinel = color.redComponent > 0.9 && color.greenComponent < 0.2 && color.blueComponent > 0.9
                if !isSentinel { paintedOutside += 1 }
            }
        }
        return paintedOutside
    }

    func testMinimapDrawNeverPaintsLeftOfItsOwnFrame() throws {
        let editor = EditorContainer()
        editor.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        editor.setMinimapVisible(true)
        editor.bind(to: DocumentModel(text: "let a = 1\nlet b = 2\nlet c = 3"))
        editor.layout()

        let minimap = editor.minimap
        XCTAssertFalse(minimap.isHidden)
        XCTAssertGreaterThan(minimap.frame.minX, 0)

        // The same shape AppKit supplies for a whole-window invalidation: it
        // starts at the container's leading edge, far left of the minimap.
        let oversized = NSRect(x: -minimap.frame.minX, y: -32,
                               width: editor.bounds.width, height: editor.bounds.height + 32)
        let width = Int(editor.bounds.width)
        let height = Int(editor.bounds.height)
        let rep = try makeBitmapRep(width: width, height: height)
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.magenta.setFill() // Sentinel: non-magenta means the minimap painted outside.
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        context.cgContext.saveGState()
        context.cgContext.translateBy(x: minimap.frame.minX, y: minimap.frame.minY)
        minimap.draw(oversized)
        context.cgContext.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        let paintedOutside = countNonSentinelPixels(in: rep, leftEdge: Int(minimap.frame.minX), height: height)
        XCTAssertEqual(paintedOutside, 0, "a minimap repaint must not paint over the editor to its left")
    }
}
