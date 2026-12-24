import AppKit

enum CanvasResizeHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    var changesLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
    var changesRight: Bool { self == .topRight || self == .right || self == .bottomRight }
    var changesTop: Bool { self == .topLeft || self == .top || self == .topRight }
    var changesBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }

    var cursor: NSCursor {
        if self == .left || self == .right { return .resizeLeftRight }
        if self == .top || self == .bottom { return .resizeUpDown }
        switch self {
        case .topLeft, .bottomRight:
            return Self.diagonalCursor(symbolName: "arrow.up.left.and.arrow.down.right")
        case .topRight, .bottomLeft:
            return Self.diagonalCursor(symbolName: "arrow.up.right.and.arrow.down.left")
        default:
            return .crosshair
        }
    }

    var isCorner: Bool {
        self == .topLeft || self == .topRight || self == .bottomRight || self == .bottomLeft
    }

    private static func diagonalCursor(symbolName: String) -> NSCursor {
        let size = CGSize(width: 24, height: 24)
        let configuration = NSImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return .crosshair }
        let image = NSImage(size: size)
        image.lockFocus()
        symbol.draw(in: CGRect(origin: .zero, size: size))
        image.unlockFocus()
        return NSCursor(image: image, hotSpot: CGPoint(x: size.width / 2, y: size.height / 2))
    }
}

extension EditorCanvasView {
    static let minimumCanvasDimension: CGFloat = 16
    static let canvasResizeHandleDiameter: CGFloat = 10
    static let canvasCornerResizeHandleDiameter: CGFloat = 14
    static let canvasResizeHitSize: CGFloat = 22
    static let canvasCornerResizeHitSize: CGFloat = 34

    func resizeHandlePoint(for handle: CanvasResizeHandle, in rect: CGRect? = nil) -> CGPoint {
        let rect = rect ?? canvasRect
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .top: return CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    func resizeHandleHitRect(for handle: CanvasResizeHandle) -> CGRect {
        let point = resizeHandlePoint(for: handle, in: canvasResizePreviewRect ?? canvasRect)
        let side = handle.isCorner ? Self.canvasCornerResizeHitSize : Self.canvasResizeHitSize
        return CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
    }

    func drawCanvasResizeHandles() {
        let displayRect = canvasResizePreviewRect ?? canvasRect
        if canvasResizePreviewRect != nil {
            NSColor.controlAccentColor.withAlphaComponent(0.75).setStroke()
            let previewPath = NSBezierPath(rect: displayRect)
            previewPath.lineWidth = 1.5
            previewPath.setLineDash([5, 4], count: 2, phase: 0)
            previewPath.stroke()
        }

        for handle in CanvasResizeHandle.allCases {
            let point = resizeHandlePoint(for: handle, in: displayRect)
            let side = handle.isCorner ? Self.canvasCornerResizeHandleDiameter : Self.canvasResizeHandleDiameter
            let rect = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
            NSColor.white.setFill()
            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(ovalIn: rect)
            path.lineWidth = 2
            path.fill()
            path.stroke()
        }
    }

    func beginCanvasResize(at viewPoint: CGPoint) -> Bool {
        guard let handle = CanvasResizeHandle.allCases.reversed().first(where: { resizeHandleHitRect(for: $0).contains(viewPoint) }) else {
            return false
        }
        applyActiveAnnotation()
        window?.makeFirstResponder(self)
        activeCanvasResizeHandle = handle
        canvasResizeStartRect = canvasRect
        canvasResizePreviewRect = canvasRect
        needsDisplay = true
        return true
    }

    func updateCanvasResize(to viewPoint: CGPoint) {
        guard let handle = activeCanvasResizeHandle, let start = canvasResizeStartRect else { return }
        var rect = start
        if handle.changesLeft { rect.origin.x = min(viewPoint.x, start.maxX - Self.minimumCanvasDimension * zoomScale); rect.size.width = start.maxX - rect.minX }
        if handle.changesRight { rect.size.width = max(Self.minimumCanvasDimension * zoomScale, viewPoint.x - start.minX) }
        if handle.changesBottom { rect.origin.y = min(viewPoint.y, start.maxY - Self.minimumCanvasDimension * zoomScale); rect.size.height = start.maxY - rect.minY }
        if handle.changesTop { rect.size.height = max(Self.minimumCanvasDimension * zoomScale, viewPoint.y - start.minY) }
        canvasResizePreviewRect = rect
        needsDisplay = true
    }

    func endCanvasResize(at viewPoint: CGPoint) {
        updateCanvasResize(to: viewPoint)
        guard let start = canvasResizeStartRect, let preview = canvasResizePreviewRect else {
            cancelCanvasResize()
            return
        }
        let cropRect = CGRect(
            x: (preview.minX - start.minX) / zoomScale,
            y: (preview.minY - start.minY) / zoomScale,
            width: preview.width / zoomScale,
            height: preview.height / zoomScale
        )
        cancelCanvasResize()
        applyCanvasResize(cropRect: cropRect)
    }

    func cancelCanvasResize() {
        activeCanvasResizeHandle = nil
        canvasResizeStartRect = nil
        canvasResizePreviewRect = nil
        needsDisplay = true
    }

    func applyCanvasResize(cropRect proposedRect: CGRect) {
        let sourceImage = renderedImageWithoutAnnotations()
        let cropRect = CGRect(
            x: proposedRect.minX.rounded(),
            y: proposedRect.minY.rounded(),
            width: max(Self.minimumCanvasDimension, proposedRect.width.rounded()),
            height: max(Self.minimumCanvasDimension, proposedRect.height.rounded())
        )
        let outputSize = cropRect.size
        guard outputSize != imageSize else { return }
        let output = ImageRenderer.resizeCanvas(baseImage: sourceImage, cropRect: cropRect, fillColor: .white)
        let offset = CGPoint(x: -cropRect.minX, y: -cropRect.minY)
        pushUndoSnapshot()
        annotations = annotations.map { annotation in
            var shifted = annotation
            shifted.start.x += offset.x
            shifted.start.y += offset.y
            shifted.end.x += offset.x
            shifted.end.y += offset.y
            shifted.points = shifted.points.map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
            return shifted
        }
        replaceCanvasBaseImage(output, size: outputSize)
        selectedAnnotationID = nil
        resizeForCurrentZoom()
        window?.invalidateCursorRects(for: self)
        onCanvasSizeChanged?()
        onAnnotationsChanged?()
        needsDisplay = true
    }
}
