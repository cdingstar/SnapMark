import AppKit

struct EditorCanvasSnapshot {
    let baseImage: NSImage?
    let imageSize: CGSize
    let annotations: [Annotation]
}
