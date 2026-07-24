import AppKit

extension ScreenSelectionView {
    func releaseResources() {
        onRegionComplete = nil
        onWindowComplete = nil
        onFullScreenComplete = nil
        onCancel = nil
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        trackingArea = nil
        hoveredWindow = nil
        pressedWindow = nil
        startPoint = nil
        currentPoint = nil
        isDraggingSelection = false
        windowTargets.removeAll(keepingCapacity: false)
        magnifier.screenSnapshot = nil
    }
}
