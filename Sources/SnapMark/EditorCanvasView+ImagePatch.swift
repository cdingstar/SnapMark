import AppKit

extension EditorCanvasView {
    func beginHandSelectionMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let point = imagePoint(from: convert(event.locationInWindow, from: nil)) else {
            applyActiveAnnotation()
            return
        }

        if beginImagePatchInteraction(at: point, copiesPatch: event.modifierFlags.contains(.option)) {
            return
        }

        if beginAnnotationInteraction(at: point) {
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
        let rect = proposedRect.intersection(imageBounds)
        guard rect.width >= 2, rect.height >= 2, let imagePatch = imagePatch(from: rect) else {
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

        let rect = CGRect(
            x: 0,
            y: imageSize.height - pastedSize.height,
            width: pastedSize.width,
            height: pastedSize.height
        )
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
        let rect = proposedRect.intersection(imageBounds)
        guard rect.width >= 1, rect.height >= 1 else { return nil }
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
