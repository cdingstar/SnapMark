import AppKit

extension EditorCanvasView {
    func selectAllCanvasContent() {
        applyActiveAnnotation()
        selectedAnnotationID = nil
        annotationInteractionMode = nil
        interactionStartPoint = nil
        interactionOriginalAnnotation = nil
        isCanvasContentSelected = true
        canvasContentDragStart = nil
        canvasContentDragOffset = .zero
        window?.makeFirstResponder(self)
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func beginCanvasContentDrag(at viewPoint: CGPoint) -> Bool {
        guard isCanvasContentSelected, canvasRect.contains(viewPoint) else { return false }
        canvasContentDragStart = viewPoint
        canvasContentDragOffset = .zero
        window?.invalidateCursorRects(for: self)
        return true
    }

    func updateCanvasContentDrag(to viewPoint: CGPoint) {
        guard let start = canvasContentDragStart else { return }
        canvasContentDragOffset = CGPoint(
            x: (viewPoint.x - start.x) / zoomScale,
            y: (viewPoint.y - start.y) / zoomScale
        )
        needsDisplay = true
    }

    func endCanvasContentDrag(at viewPoint: CGPoint) {
        updateCanvasContentDrag(to: viewPoint)
        let offset = CGPoint(x: canvasContentDragOffset.x.rounded(), y: canvasContentDragOffset.y.rounded())
        canvasContentDragStart = nil
        canvasContentDragOffset = .zero
        window?.invalidateCursorRects(for: self)
        guard offset != .zero else {
            needsDisplay = true
            return
        }

        let cropRect = CGRect(
            x: -offset.x,
            y: -offset.y,
            width: imageSize.width,
            height: imageSize.height
        )
        let output = ImageRenderer.resizeCanvas(
            baseImage: renderedImageWithoutAnnotations(),
            cropRect: cropRect,
            fillColor: .white
        )
        pushUndoSnapshot()
        replaceCanvasBaseImage(output, size: imageSize)
        annotations = annotations.map { annotation in
            var shifted = annotation
            shifted.start.x += offset.x
            shifted.start.y += offset.y
            shifted.end.x += offset.x
            shifted.end.y += offset.y
            shifted.points = shifted.points.map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
            return shifted
        }
        onAnnotationsChanged?()
        needsDisplay = true
    }

    func drawCanvasContentSelectionOverlay() {
        guard isCanvasContentSelected else { return }
        let rect = canvasRect.offsetBy(
            dx: canvasContentDragOffset.x * zoomScale,
            dy: canvasContentDragOffset.y * zoomScale
        )
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        let path = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.setLineDash([7, 4], count: 2, phase: 0)
        path.stroke()
    }
}
