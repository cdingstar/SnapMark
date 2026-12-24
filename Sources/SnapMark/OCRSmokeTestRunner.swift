import AppKit

@MainActor
enum OCRSmokeTestRunner {
    static func run() -> Int32 {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapMark-ocr-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return fail("temporary-directory")
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let image = makeTextImage()
        let controller = EditorWindowController(image: image, originalSaveURL: directory.appendingPathComponent("capture.png"))
        controller.showWindow(nil)
        defer { controller.closeForExit() }

        guard
            let actions = controller.window?.toolbar?.items.first(where: { $0.itemIdentifier == .actions }),
            let button = findButton(in: actions.view, identifier: ToolbarActionButtonRole.ocr.viewIdentifier)
        else { return fail("ocr-button") }

        let started = Date()
        var mainQueueDelay: TimeInterval?
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            mainQueueDelay = Date().timeIntervalSince(started)
        }
        button.performClick(nil)
        guard controller.isOCRRunning else { return fail("ocr-not-running") }
        button.performClick(nil)
        let deadline = Date().addingTimeInterval(60)
        while controller.ocrResultAlert == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        while mainQueueDelay == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        guard
            let alert = controller.ocrResultAlert,
            alert.window.sheetParent === controller.window,
            let scrollView = alert.accessoryView as? NSScrollView,
            let textView = scrollView.documentView as? NSTextView
        else { return fail("ocr-result-sheet") }

        guard textView.string.contains("Hello SnapMark 123"), textView.string.contains("\u{4E2D}\u{6587}\u{6D4B}\u{8BD5}") else {
            return fail("ocr-recognized-text: \(textView.string)")
        }
        guard let mainQueueDelay, mainQueueDelay < 2 else {
            return fail("main-queue-blocked: \(mainQueueDelay ?? -1)")
        }
        controller.dismissOCRResultAlert()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        let blank = NSImage(size: CGSize(width: 128, height: 84))
        blank.lockFocus()
        NSColor.white.setFill()
        CGRect(origin: .zero, size: blank.size).fill()
        blank.unlockFocus()
        do {
            guard try OCRService.recognizeText(in: blank).isEmpty else { return fail("blank-image") }
        } catch {
            return fail("blank-image-error")
        }
        controller.presentOCRResult("")
        guard controller.ocrResultBaseMessage == L10n.text(.ocrEmptyMessage) else { return fail("blank-result-message") }
        controller.dismissOCRResultAlert()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        let error = NSError(domain: "SnapMarkOCRSmoke", code: 1, userInfo: [NSLocalizedDescriptionKey: "OCR test failure"])
        controller.presentOCRFailure(error)
        guard let sheet = controller.window?.attachedSheet else { return fail("ocr-failure-sheet") }
        let failureText = textValues(in: sheet.contentView)
        guard failureText.contains(L10n.text(.ocrFailureTitle)),
              failureText.contains(where: { $0.contains("OCR test failure") })
        else { return fail("ocr-failure-message") }
        controller.window?.endSheet(sheet)
        print("ocr-smoke-ok toolbar,rendered-image,chinese,english,blank,failure,main-queue")
        return 0
    }

    private static func makeTextImage() -> NSImage {
        let size = CGSize(width: 900, height: 280)
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        CGRect(origin: .zero, size: size).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 52),
            .foregroundColor: NSColor.black
        ]
        ("Hello SnapMark 123" as NSString).draw(at: CGPoint(x: 40, y: 155), withAttributes: attributes)
        ("\u{4E2D}\u{6587}\u{6D4B}\u{8BD5} \u{4F60}\u{597D}\u{4E16}\u{754C}" as NSString)
            .draw(at: CGPoint(x: 40, y: 70), withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
        return NSImage(cgImage: bitmap.cgImage!, size: CGSize(width: size.width / 2, height: size.height / 2))
    }

    private static func findButton(in view: NSView?, identifier: NSUserInterfaceItemIdentifier) -> NSButton? {
        guard let view else { return nil }
        if view.identifier == identifier { return view as? NSButton }
        return view.subviews.lazy.compactMap { findButton(in: $0, identifier: identifier) }.first
    }

    private static func textValues(in view: NSView?) -> [String] {
        guard let view else { return [] }
        let value = (view as? NSTextField).map { [$0.stringValue] } ?? []
        return value + view.subviews.flatMap { textValues(in: $0) }
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("ocr-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
