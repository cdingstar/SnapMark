import AppKit

enum EditorPasteResult {
    case pasted(CGRect)
    case skippedFullImage
    case noImage
    case imageTooLarge
}

enum EditorClipboard {
    @discardableResult
    static func write(_ image: NSImage, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let pngData = image.pngData else { return false }
        pasteboard.clearContents()
        let wroteImage = pasteboard.writeObjects([image])
        let wrotePNG = pasteboard.setData(pngData, forType: .png)
        return wroteImage || wrotePNG
    }

    static func readImage(from pasteboard: NSPasteboard = .general) -> NSImage? {
        if let pngData = pasteboard.data(forType: .png), let image = NSImage(data: pngData) {
            return image
        }
        if let tiffData = pasteboard.data(forType: .tiff), let image = NSImage(data: tiffData) {
            return image
        }
        return NSImage(pasteboard: pasteboard)
    }
}
