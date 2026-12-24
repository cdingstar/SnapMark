import AppKit

final class EditorCanvasView: NSView {
    static let minimumZoomScale: CGFloat = 0.03125
    static let maximumZoomScale: CGFloat = 8

    struct AnnotationHitCandidate {
        let index: Int
        let area: CGFloat
        let coveredRatio: CGFloat
    }

    private var baseImage: NSImage?
    var onAnnotationsChanged: (() -> Void)?
    var onResetRequested: (() -> Void)?
    var onPasteRequested: (() -> Void)?
    var onCanvasSizeChanged: (() -> Void)?
    var zoomScale: CGFloat = 1
    var penSize: PenSize = .medium
    var annotationColor: NSColor = .systemRed
    var nextNumberValue: Int = 1
    var shapeMode: ShapeMode = .rectangle
    var arrowMode: ArrowMode = .solid
    var mosaicMode: MosaicMode = .plain
    var handMode: HandMode = .selection {
        didSet {
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    var currentTool: AnnotationTool = .arrow {
        didSet {
            window?.invalidateCursorRects(for: self)
        }
    }

    var annotations: [Annotation] = [] {
        didSet {
            needsDisplay = true
            onAnnotationsChanged?()
        }
    }
    private var undoSnapshots: [EditorCanvasSnapshot] = []
    private var redoSnapshots: [EditorCanvasSnapshot] = []
    private let maximumHistoryDepth = 512

    var dragStart: CGPoint?
    var dragCurrent: CGPoint?
    var dragPoints: [CGPoint] = []
    var selectedAnnotationID: UUID?
    var annotationInteractionMode: AnnotationInteractionMode?
    var interactionStartPoint: CGPoint?
    var interactionOriginalAnnotation: Annotation?
    var viewportSize = CGSize(width: 560, height: 360)
    var panStartInWindow: CGPoint?
    var panStartBoundsOrigin: CGPoint?
    private(set) var imageSize: CGSize
    var activeCanvasResizeHandle: CanvasResizeHandle?
    var canvasResizeStartRect: CGRect?
    var canvasResizePreviewRect: CGRect?
    var isCanvasContentSelected = false
    var canvasContentDragStart: CGPoint?
    var canvasContentDragOffset: CGPoint = .zero
    let contentPadding: CGFloat = 48
    let fitBorderInset: CGFloat = 2
    let checkerTileSize: CGFloat = 16

    init(image: NSImage) {
        baseImage = image
        imageSize = image.snapMarkPixelSize
        super.init(frame: CGRect(origin: .zero, size: imageSize))
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func resignFirstResponder() -> Bool {
        applyActiveAnnotation()
        return super.resignFirstResponder()
    }

    override func resetCursorRects() {
        for handle in CanvasResizeHandle.allCases {
            addCursorRect(resizeHandleHitRect(for: handle), cursor: handle.cursor)
        }
        if isCanvasContentSelected {
            addCursorRect(canvasRect, cursor: canvasContentDragStart == nil ? .openHand : .closedHand)
        } else if currentTool == .hand && handMode == .pan {
            addCursorRect(bounds, cursor: .openHand)
        } else {
            addCursorRect(canvasRect, cursor: .crosshair)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        drawCheckerboard(in: dirtyRect)
        guard let baseImage else { return }

        let rect = canvasRect
        NSColor.black.withAlphaComponent(0.28).setStroke()
        NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5)).stroke()

        NSGraphicsContext.saveGraphicsState()
        if zoomScale >= 1 {
            NSGraphicsContext.current?.imageInterpolation = .none
        } else {
            NSGraphicsContext.current?.imageInterpolation = .high
        }

        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scale(by: zoomScale)
        transform.concat()

        let imageRect = CGRect(origin: .zero, size: imageSize)
        NSBezierPath(rect: imageRect).addClip()
        if canvasContentDragStart != nil {
            NSColor.white.setFill()
            imageRect.fill()
            let contentTransform = NSAffineTransform()
            contentTransform.translateX(by: canvasContentDragOffset.x, yBy: canvasContentDragOffset.y)
            contentTransform.concat()
        }
        baseImage.draw(in: imageRect, from: .zero, operation: .copy, fraction: 1)
        ImageRenderer.draw(annotations: annotations, over: baseImage, canvasRect: imageRect)

        if let preview = previewAnnotation {
            ImageRenderer.draw(annotations: [preview], over: baseImage, canvasRect: imageRect, isPreview: true)
        }

        drawSelectedAnnotationOverlay()
        drawHandSelectionOverlay()

        NSGraphicsContext.restoreGraphicsState()
        drawCanvasContentSelectionOverlay()
        drawCanvasResizeHandles()
    }

    override func mouseDown(with event: NSEvent) {
        if beginCanvasResize(at: convert(event.locationInWindow, from: nil)) {
            return
        }
        if beginCanvasContentDrag(at: convert(event.locationInWindow, from: nil)) {
            return
        }
        if currentTool == .hand {
            if handMode == .pan {
                applyActiveAnnotation()
                beginPan(with: event)
                return
            }

            beginHandSelectionMouseDown(with: event)
            return
        }

        if event.modifierFlags.contains(.option) {
            applyActiveAnnotation()
            beginPan(with: event)
            return
        }

        window?.makeFirstResponder(self)
        guard let point = imagePoint(from: convert(event.locationInWindow, from: nil)) else {
            applyActiveAnnotation()
            return
        }
        if event.clickCount >= 2, editTextAnnotation(at: point) {
            return
        }
        if currentTool != .pen && currentTool != .eraser, beginAnnotationInteraction(at: point) {
            return
        }

        applyActiveAnnotation()
        dragStart = point
        dragCurrent = point
        dragPoints = [point]
    }

    override func mouseDragged(with event: NSEvent) {
        if activeCanvasResizeHandle != nil {
            updateCanvasResize(to: convert(event.locationInWindow, from: nil))
            return
        }
        if canvasContentDragStart != nil {
            updateCanvasContentDrag(to: convert(event.locationInWindow, from: nil))
            return
        }
        if panStartInWindow != nil || (event.modifierFlags.contains(.option) && !(currentTool == .hand && handMode == .selection)) {
            if panStartInWindow == nil {
                beginPan(with: event)
            }
            updatePan(with: event)
            return
        }

        if annotationInteractionMode != nil {
            guard let point = imagePoint(from: convert(event.locationInWindow, from: nil), clampsOutOfBounds: true) else { return }
            updateAnnotationInteraction(to: point)
            return
        }

        guard dragStart != nil, let point = imagePoint(from: convert(event.locationInWindow, from: nil), clampsOutOfBounds: true) else { return }
        dragCurrent = point
        if currentTool == .pen || currentTool == .eraser {
            dragPoints.append(point)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if activeCanvasResizeHandle != nil {
            endCanvasResize(at: convert(event.locationInWindow, from: nil))
            UserActionLogger.shared.log("canvas_resized", category: "editor", result: "completed")
            return
        }
        if canvasContentDragStart != nil {
            endCanvasContentDrag(at: convert(event.locationInWindow, from: nil))
            UserActionLogger.shared.log("canvas_content_moved", category: "editor", result: "completed")
            return
        }
        if panStartInWindow != nil {
            endPan()
            return
        }

        if annotationInteractionMode != nil {
            endAnnotationInteraction()
            UserActionLogger.shared.log("annotation_transformed", category: "editor", result: "completed")
            return
        }

        guard let start = dragStart else { return }

        let end = imagePoint(from: convert(event.locationInWindow, from: nil), clampsOutOfBounds: true) ?? start
        let points = finalizedDragPoints(endingAt: end)
        dragStart = nil
        dragCurrent = nil
        dragPoints.removeAll()

        if currentTool == .hand {
            if handMode == .selection {
                createImagePatchAnnotation(from: CGRect(
                    x: min(start.x, end.x),
                    y: min(start.y, end.y),
                    width: abs(start.x - end.x),
                    height: abs(start.y - end.y)
                ))
            }
            return
        }

        var annotation = Annotation(tool: currentTool, start: start, end: end)
        annotation.color = annotationColor
        applyCurrentAnnotationModes(to: &annotation)
        switch currentTool {
        case .pen:
            annotation.points = points
            annotation.lineWidth = penSize.lineWidth
        case .eraser:
            annotation.points = points
            annotation.lineWidth = penSize.lineWidth
        case .arrow:
            normalizeMinimumArrowLength(&annotation)
        case .rectangle:
            normalizeShapeAnnotation(&annotation)
        case .number:
            normalizeMinimumSize(&annotation)
            annotation.number = nextNumberValue
            nextNumberValue += 1
        case .text, .mosaic, .magnifier:
            normalizeMinimumSize(&annotation)
        case .hand:
            return
        }

        if currentTool == .text {
            guard let options = promptForTextOptions() else {
                needsDisplay = true
                return
            }
            applyTextOptions(options, to: &annotation)
        }

        pushUndoSnapshot()
        annotations.append(annotation)
        UserActionLogger.shared.log(
            "annotation_created",
            category: "editor",
            result: "completed",
            details: ["tool": String(describing: currentTool)]
        )
    }

    override func rightMouseDown(with event: NSEvent) {
        applyActiveAnnotation()
        beginPan(with: event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        updatePan(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        endPan()
    }

    override func otherMouseDown(with event: NSEvent) {
        applyActiveAnnotation()
        beginPan(with: event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        updatePan(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        endPan()
    }

    override func keyDown(with event: NSEvent) {
        if ExitShortcut.matches(event) {
            UserActionLogger.shared.log("editor_exit_shortcut", category: "editor")
            onResetRequested?()
            return
        }

        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z" {
            if event.modifierFlags.contains(.shift) {
                UserActionLogger.shared.log("redo_shortcut", category: "editor")
                redoLastAnnotationChange()
            } else {
                UserActionLogger.shared.log("undo_shortcut", category: "editor")
                undoLastAnnotation()
            }
            return
        }

        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "y" {
            redoLastAnnotationChange()
            return
        }

        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "a" {
            UserActionLogger.shared.log("select_all_canvas", category: "editor")
            selectAllCanvasContent()
            return
        }

        if event.keyCode == 51 || event.keyCode == 117 {
            UserActionLogger.shared.log("delete_selected_annotation", category: "editor")
            deleteSelectedAnnotation()
            return
        }

        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "v" {
            onPasteRequested?()
            return
        }

        super.keyDown(with: event)
    }

    @discardableResult
    func undoLastAnnotation() -> Bool {
        guard let snapshot = undoSnapshots.popLast() else {
            guard !annotations.isEmpty else { return false }
            redoSnapshots.append(canvasSnapshot())
            annotations.removeLast()
            selectedAnnotationID = nil
            return true
        }

        redoSnapshots.append(canvasSnapshot())
        restoreCanvasSnapshot(snapshot)
        selectedAnnotationID = nil
        annotationInteractionMode = nil
        interactionStartPoint = nil
        interactionOriginalAnnotation = nil
        return true
    }

    @discardableResult
    func redoLastAnnotationChange() -> Bool {
        guard let snapshot = redoSnapshots.popLast() else { return false }
        pushUndoSnapshot(clearsRedo: false)
        restoreCanvasSnapshot(snapshot)
        selectedAnnotationID = nil
        annotationInteractionMode = nil
        interactionStartPoint = nil
        interactionOriginalAnnotation = nil
        return true
    }

    func deleteSelectedAnnotation() {
        guard
            let selectedAnnotationID,
            let index = annotations.firstIndex(where: { $0.id == selectedAnnotationID && $0.isDeletableElement })
        else { return }

        pushUndoSnapshot()
        annotations.remove(at: index)
        self.selectedAnnotationID = nil
        annotationInteractionMode = nil
        interactionStartPoint = nil
        interactionOriginalAnnotation = nil
    }

    func applyActiveAnnotation() {
        let hasImagePatches = annotations.contains(where: \.isImagePatch)
        guard selectedAnnotationID != nil || annotationInteractionMode != nil || isCanvasContentSelected || dragStart != nil || hasImagePatches else { return }
        if hasImagePatches {
            mergeImagePatchesIntoBase()
        }
        selectedAnnotationID = nil
        annotationInteractionMode = nil
        interactionStartPoint = nil
        interactionOriginalAnnotation = nil
        dragStart = nil
        dragCurrent = nil
        dragPoints.removeAll(keepingCapacity: false)
        isCanvasContentSelected = false
        canvasContentDragStart = nil
        canvasContentDragOffset = .zero
        needsDisplay = true
    }

    func renderedImage() -> NSImage {
        guard let baseImage else {
            return NSImage(size: imageSize)
        }

        return ImageRenderer.render(baseImage: baseImage, annotations: annotations)
    }

    func renderedImageWithoutAnnotations() -> NSImage {
        baseImage ?? NSImage(size: imageSize)
    }

    func replaceCanvasBaseImage(_ image: NSImage, size: CGSize) {
        baseImage = image
        imageSize = size
    }

    func releaseResources() {
        applyActiveAnnotation()
        onAnnotationsChanged = nil
        onResetRequested = nil
        onPasteRequested = nil
        onCanvasSizeChanged = nil
        annotations.removeAll(keepingCapacity: false)
        dragStart = nil
        dragCurrent = nil
        dragPoints.removeAll(keepingCapacity: false)
        selectedAnnotationID = nil
        annotationInteractionMode = nil
        interactionStartPoint = nil
        interactionOriginalAnnotation = nil
        panStartInWindow = nil
        panStartBoundsOrigin = nil
        isCanvasContentSelected = false
        canvasContentDragStart = nil
        canvasContentDragOffset = .zero
        undoSnapshots.removeAll(keepingCapacity: false)
        redoSnapshots.removeAll(keepingCapacity: false)
        baseImage = nil
        layer?.contents = nil
        needsDisplay = true
    }

    func pushUndoSnapshot(clearsRedo: Bool = true) {
        undoSnapshots.append(canvasSnapshot())
        if undoSnapshots.count > maximumHistoryDepth {
            undoSnapshots.removeFirst(undoSnapshots.count - maximumHistoryDepth)
        }
        if clearsRedo {
            redoSnapshots.removeAll(keepingCapacity: false)
        }
    }

    private func canvasSnapshot() -> EditorCanvasSnapshot { EditorCanvasSnapshot(baseImage: baseImage, imageSize: imageSize, annotations: annotations) }

    private func restoreCanvasSnapshot(_ snapshot: EditorCanvasSnapshot) {
        let sizeChanged = imageSize != snapshot.imageSize
        baseImage = snapshot.baseImage
        imageSize = snapshot.imageSize
        annotations = snapshot.annotations
        if sizeChanged { resizeForCurrentZoom(); onCanvasSizeChanged?() }
        needsDisplay = true
    }
}
