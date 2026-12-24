import AppKit

extension EditorCanvasView {
    /// Converts a document-space rectangle into the canonical pixel rectangle used by a hand patch.
    ///
    /// Mouse locations are first converted from view points into screenshot/document points. Those
    /// points may be fractional when the canvas is zoomed, but the screenshot itself is pixel based.
    /// A patch therefore owns the smallest integer-pixel rectangle that covers the requested area.
    /// The same rectangle must be used for the annotation frame and for bitmap sampling so that
    /// re-rendering or merging a patch cannot move its content by a pixel.
    func pixelAlignedImagePatchRect(for proposedRect: CGRect) -> CGRect? {
        let clippedRect = proposedRect.intersection(imageBounds)
        guard !clippedRect.isNull, clippedRect.width > 0, clippedRect.height > 0 else { return nil }

        let minX = max(0, floor(clippedRect.minX))
        let minY = max(0, floor(clippedRect.minY))
        let maxX = min(imageSize.width, ceil(clippedRect.maxX))
        let maxY = min(imageSize.height, ceil(clippedRect.maxY))
        guard maxX > minX, maxY > minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Quantizes an already-created patch after a resize. Moving uses a rounded delta instead,
    /// which preserves the original integer width and height while still keeping the patch on the
    /// document pixel grid.
    func pixelAlignedImagePatch(_ annotation: Annotation) -> Annotation {
        guard annotation.isImagePatch, let rect = pixelAlignedImagePatchRectByRounding(annotation.rect) else {
            return annotation
        }

        var aligned = annotation
        aligned.start = rect.origin
        aligned.end = CGPoint(x: rect.maxX, y: rect.maxY)
        return aligned
    }

    private func pixelAlignedImagePatchRectByRounding(_ proposedRect: CGRect) -> CGRect? {
        let clippedRect = proposedRect.intersection(imageBounds)
        guard !clippedRect.isNull, clippedRect.width > 0, clippedRect.height > 0 else { return nil }

        let minX = max(0, min(imageSize.width, clippedRect.minX.rounded()))
        let minY = max(0, min(imageSize.height, clippedRect.minY.rounded()))
        let maxX = max(0, min(imageSize.width, clippedRect.maxX.rounded()))
        let maxY = max(0, min(imageSize.height, clippedRect.maxY.rounded()))
        guard maxX > minX, maxY > minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func mergeImagePatchesIntoBase() {
        let imagePatches = annotations.filter(\.isImagePatch)
        guard !imagePatches.isEmpty else { return }

        let mergedImage = ImageRenderer.render(
            baseImage: renderedImageWithoutAnnotations(),
            annotations: imagePatches
        )
        replaceCanvasBaseImage(mergedImage, size: imageSize)
        annotations.removeAll { $0.isImagePatch }
    }

    func beginHandSelectionMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let point = imagePoint(from: convert(event.locationInWindow, from: nil)) else {
            applyActiveAnnotation()
            return
        }

        if beginImagePatchInteraction(at: point, copiesPatch: event.modifierFlags.contains(.option)) {
            return
        }

        if beginAnnotationInteraction(at: point, includingImagePatches: false) {
            return
        }

        applyActiveAnnotation()
        dragStart = point
        dragCurrent = point
        dragPoints = [point]
    }

    func beginImagePatchInteraction(at point: CGPoint, copiesPatch: Bool) -> Bool {
        let tolerance = annotationHitTolerance
        if
            !copiesPatch,
            let selectedIndex = selectedAnnotationIndex(),
            annotations[selectedIndex].isImagePatch,
            let handle = annotations[selectedIndex].resizeHandle(at: point, tolerance: tolerance)
        {
            annotationInteractionMode = .resize(handle)
            interactionStartPoint = point
            interactionOriginalAnnotation = annotations[selectedIndex]
            return true
        }

        guard let index = imagePatchIndex(at: point) else { return false }
        pushUndoSnapshot()
        if copiesPatch {
            var duplicate = annotations[index]
            duplicate.id = UUID()
            annotations.append(duplicate)
            guard let duplicateIndex = annotations.indices.last else { return true }
            selectedAnnotationID = annotations[duplicateIndex].id
            interactionOriginalAnnotation = annotations[duplicateIndex]
        } else {
            selectedAnnotationID = annotations[index].id
            interactionOriginalAnnotation = annotations[index]
        }

        interactionStartPoint = point
        annotationInteractionMode = .move
        needsDisplay = true
        return true
    }

    func imagePatchIndex(at point: CGPoint) -> Int? {
        let tolerance = annotationHitTolerance
        return annotations.indices.reversed().first { index in
            annotations[index].isImagePatch && annotations[index].contains(point: point, tolerance: tolerance)
        }
    }

    func createImagePatchAnnotation(from proposedRect: CGRect) {
        guard let rect = pixelAlignedImagePatchRect(for: proposedRect),
              rect.width >= 2,
              rect.height >= 2,
              let imagePatch = imagePatch(from: rect)
        else {
            needsDisplay = true
            return
        }

        var annotation = Annotation(
            tool: .hand,
            start: rect.origin,
            end: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        annotation.imagePatch = imagePatch
        pushUndoSnapshot()
        annotations.append(annotation)
        selectedAnnotationID = annotations.last?.id
    }

    func imagePatch(from rect: CGRect) -> NSImage? {
        croppedImage(from: renderedImage(), rect: rect)
    }

    func renderedImageForCopy() -> (image: NSImage, copiedSelection: Bool) {
        let fullImage = renderedImage()
        guard
            currentTool == .hand,
            handMode == .selection,
            let selectedIndex = selectedAnnotationIndex(),
            annotations[selectedIndex].isImagePatch,
            let selectionImage = croppedImage(from: fullImage, rect: annotations[selectedIndex].rect)
        else {
            return (fullImage, false)
        }
        return (selectionImage, true)
    }

    func pasteImage(from pasteboard: NSPasteboard = .general) -> EditorPasteResult {
        guard let image = EditorClipboard.readImage(from: pasteboard) else {
            return .noImage
        }

        let pastedSize = image.snapMarkPixelSize
        let isFullImage = abs(pastedSize.width - imageSize.width) <= 0.5
            && abs(pastedSize.height - imageSize.height) <= 0.5
        if isFullImage {
            return .skippedFullImage
        }

        guard
            pastedSize.width > 0,
            pastedSize.height > 0,
            pastedSize.width <= imageSize.width,
            pastedSize.height <= imageSize.height
        else {
            return .imageTooLarge
        }

        let proposedRect = CGRect(
            x: 0,
            y: imageSize.height - pastedSize.height,
            width: pastedSize.width,
            height: pastedSize.height
        )
        guard let rect = pixelAlignedImagePatchRect(for: proposedRect) else {
            return .imageTooLarge
        }
        var annotation = Annotation(
            tool: .hand,
            start: rect.origin,
            end: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        annotation.imagePatch = image
        pushUndoSnapshot()
        annotations.append(annotation)
        selectedAnnotationID = annotation.id
        currentTool = .hand
        handMode = .selection
        return .pasted(rect)
    }

    private func croppedImage(from sourceImage: NSImage, rect proposedRect: CGRect) -> NSImage? {
        guard let rect = pixelAlignedImagePatchRect(for: proposedRect) else { return nil }
        let pixelWidth = max(1, Int(rect.width.rounded()))
        let pixelHeight = max(1, Int(rect.height.rounded()))
        let patchSize = CGSize(width: pixelWidth, height: pixelHeight)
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
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .none
        sourceImage.draw(
            in: CGRect(origin: .zero, size: patchSize),
            from: rect,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()

        let patch = NSImage(size: patchSize)
        patch.addRepresentation(bitmap)
        return patch
    }
}
