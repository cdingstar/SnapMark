import AppKit

@MainActor
enum EditorHandSelectionSmokeTestRunner {
    static func run() -> Int32 {
        let canvas = EditorCanvasView(image: makeTestImage(size: CGSize(width: 120, height: 80)))
        canvas.currentTool = .hand
        canvas.handMode = .selection

        let firstRect = CGRect(x: 12.25, y: 10.25, width: 31.25, height: 23.25)
        canvas.createImagePatchAnnotation(from: firstRect)
        guard
            let firstID = canvas.selectedAnnotationID,
            canvas.annotations.first(where: { $0.id == firstID })?.isImagePatch == true,
            canvas.annotations.first(where: { $0.id == firstID })?.rect == CGRect(x: 12, y: 10, width: 32, height: 24),
            canvas.annotations.first(where: { $0.id == firstID })?.imagePatch?.snapMarkPixelSize == CGSize(width: 32, height: 24)
        else {
            return fail("first-selection-pixel-alignment")
        }

        guard canvas.beginImagePatchInteraction(at: CGPoint(x: 20.25, y: 18.25), copiesPatch: false) else {
            return fail("active-selection-interaction")
        }
        canvas.updateAnnotationInteraction(to: CGPoint(x: 70.25, y: 50.25))
        canvas.endAnnotationInteraction()
        guard
            canvas.annotations.first(where: { $0.id == firstID })?.rect == CGRect(x: 62, y: 42, width: 32, height: 24)
        else {
            return fail("moved-selection-pixel-alignment")
        }
        canvas.resignFirstResponder()
        guard
            canvas.annotations.isEmpty,
            canvas.selectedAnnotationID == nil,
            canvas.annotationInteractionMode == nil,
            canvas.dragStart == nil,
            canvas.dragCurrent == nil,
            canvas.dragPoints.isEmpty,
            !canvas.beginImagePatchInteraction(at: CGPoint(x: 20, y: 18), copiesPatch: false),
            !canvas.beginAnnotationInteraction(at: CGPoint(x: 20, y: 18), includingImagePatches: false)
        else {
            return fail("stale-selection-after-focus-loss")
        }

        guard canvas.undoLastAnnotation(), canvas.annotations.count == 1 else {
            return fail("command-z-restore")
        }
        guard canvas.redoLastAnnotationChange(), canvas.annotations.isEmpty else {
            return fail("command-shift-z-reapply")
        }

        let secondRect = CGRect(x: 62.25, y: 36.25, width: 29.25, height: 21.25)
        canvas.createImagePatchAnnotation(from: secondRect)
        guard
            canvas.annotations.count == 1,
            canvas.selectedAnnotationID == canvas.annotations.last?.id,
            canvas.annotations.last?.rect == CGRect(x: 62, y: 36, width: 30, height: 22)
        else {
            return fail("second-selection")
        }

        let copied = canvas.renderedImageForCopy()
        guard copied.copiedSelection, copied.image.snapMarkPixelSize == CGSize(width: 30, height: 22) else {
            return fail("second-selection-copy")
        }

        canvas.selectAllCanvasContent()
        guard canvas.isCanvasContentSelected, canvas.selectedAnnotationID == nil else {
            return fail("whole-canvas-selection")
        }
        canvas.applyActiveAnnotation()
        guard !canvas.isCanvasContentSelected, canvas.selectedAnnotationID == nil else {
            return fail("whole-canvas-apply")
        }

        print("editor-hand-selection-smoke-ok pixel-alignment=stable focus-merge=applied command-z=restored command-shift-z=reapplied second=30x22 whole-canvas=applied")
        return 0
    }

    private static func makeTestImage(size: CGSize) -> NSImage {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else {
            return NSImage(size: size)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.systemBlue.setFill()
        CGRect(origin: .zero, size: size).fill()
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("editor-hand-selection-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
