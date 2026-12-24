import AppKit

final class DragExportButton: NSButton, NSDraggingSource {
    var imageProvider: (() -> NSImage?)?

    override func mouseDragged(with event: NSEvent) {
        UserActionLogger.shared.log("image_drag_export_started", category: "file")
        guard
            let image = imageProvider?(),
            let url = AutoSaveStore.writeTemporaryImage(image)
        else {
            NSSound.beep()
            return
        }

        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }
}
