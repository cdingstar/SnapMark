import AppKit

@MainActor
enum EditorCopyPasteSmokeTestRunner {
    static func run() -> Int32 {
        let baseImage = makeTestImage(size: CGSize(width: 120, height: 80))
        let canvas = EditorCanvasView(image: baseImage)

        let wholeResult = canvas.renderedImageForCopy()
        guard
            !wholeResult.copiedSelection,
            wholeResult.image.snapMarkPixelSize == CGSize(width: 120, height: 80)
        else {
            return fail("whole-image-copy")
        }

        let pasteboard = NSPasteboard.withUniqueName()
        guard
            EditorClipboard.write(wholeResult.image, to: pasteboard),
            pasteboard.data(forType: .png) != nil
        else {
            return fail("clipboard-png-write")
        }

        var pasteResult: EditorPasteResult?
        canvas.onPasteRequested = {
            pasteResult = canvas.pasteImage(from: pasteboard)
        }
        guard let pasteEvent = makePasteEvent() else {
            return fail("paste-key-event")
        }
        let wholeRenderBeforePaste = canvas.renderedImage().pngData
        canvas.keyDown(with: pasteEvent)
        guard
            case .some(.skippedFullImage) = pasteResult,
            canvas.annotations.isEmpty,
            canvas.renderedImage().pngData == wholeRenderBeforePaste
        else {
            return fail("full-image-paste-covered-canvas")
        }

        let selectionRect = CGRect(x: 18, y: 14, width: 42, height: 26)
        var selection = Annotation(
            tool: .hand,
            start: selectionRect.origin,
            end: CGPoint(x: selectionRect.maxX, y: selectionRect.maxY)
        )
        selection.imagePatch = makeTestImage(size: selectionRect.size)
        canvas.currentTool = .hand
        canvas.handMode = .selection
        canvas.annotations = [selection]
        canvas.selectedAnnotationID = selection.id

        let selectionResult = canvas.renderedImageForCopy()
        guard
            selectionResult.copiedSelection,
            selectionResult.image.snapMarkPixelSize == selectionRect.size
        else {
            return fail("hand-selection-copy")
        }

        guard EditorClipboard.write(selectionResult.image, to: pasteboard) else {
            return fail("selection-clipboard-write")
        }
        let annotationCountBeforePaste = canvas.annotations.count
        canvas.keyDown(with: pasteEvent)
        guard case let .some(.pasted(pastedRect)) = pasteResult else {
            return fail("selection-paste-result")
        }
        guard
            canvas.annotations.count == annotationCountBeforePaste + 1,
            pastedRect.origin == CGPoint(x: 0, y: canvas.imageSize.height - selectionRect.height),
            pastedRect.size == selectionRect.size,
            canvas.annotations.last?.isImagePatch == true,
            canvas.annotations.last?.rect == pastedRect
        else {
            return fail("selection-paste-not-top-left")
        }

        print("editor-copy-paste-smoke-ok whole-paste=skipped selection=42x26 top-left=0,54")
        return 0
    }

    private static func makePasteEvent() -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "v",
            charactersIgnoringModifiers: "v",
            isARepeat: false,
            keyCode: 9
        )
    }

    private static func makeTestImage(size: CGSize) -> NSImage {
        let pixelWidth = max(1, Int(size.width.rounded()))
        let pixelHeight = max(1, Int(size.height.rounded()))
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelWidth,
                pixelsHigh: pixelHeight,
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
        NSColor(calibratedRed: 0.18, green: 0.42, blue: 0.76, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("editor-copy-paste-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
